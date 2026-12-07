import 'dart:async';

import '../../domain/intent_parser.dart';
import '../../domain/model_card_merge.dart';
import '../../domain/models/candidate.dart';
import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';
import '../../domain/watch_draft_validator.dart';
import '../services/llm_service.dart';
import 'ai_repository.dart';

/// The real [AiRepository]: Tier 0 parser, then the on-device model
/// (ADR-0001). The model classifies every request (watch type and condition
/// kind) and fills the other fields Tier 0 left blank; [ModelCardMerge]
/// joins the two (owner go on #67, option (c)). Nothing here touches the
/// network.
class CascadeAiRepository implements AiRepository {
  CascadeAiRepository(
    this._llm, {
    this.fillBudget = const Duration(seconds: 20),
    this.refindBudget = const Duration(seconds: 10),
  });

  final LlmService _llm;

  /// After this the New watch screen gets the Tier 0 card (slow emulator).
  final Duration fillBudget;

  /// After this Confirm value keeps the top candidate (D30).
  final Duration refindBudget;

  static const maxRefind = 8;

  /// What the model decides for every request (option (c)).
  static const _classify = {CardField.type, CardField.conditionKind};

  /// Fields the model may be asked for. The link is the user's own.
  static const _askable = {
    CardField.type,
    CardField.title,
    CardField.conditionKind,
    CardField.threshold,
  };

  @override
  Future<ModelStatus> modelStatus() async {
    try {
      return await _llm.status();
    } on Object {
      return const ModelStatus(ModelState.error);
    }
  }

  @override
  Stream<ModelStatus> modelStatusChanges() {
    Stream<ModelStatus> source;
    try {
      source = _llm.statusChanges();
    } on Object {
      source = Stream.error(StateError('status'));
    }
    // An error becomes one error status and ends the stream.
    return source.transform(
      StreamTransformer.fromHandlers(
        handleError: (_, _, sink) {
          sink
            ..add(const ModelStatus(ModelState.error))
            ..close();
        },
      ),
    );
  }

  @override
  Future<ModelStatus> downloadModel({required bool wifiOnly}) async {
    try {
      return await _llm.download(wifiOnly: wifiOnly);
    } on Object {
      return const ModelStatus(ModelState.error);
    }
  }

  @override
  Future<int?> refind(
    List<Candidate> candidates, {
    required String oldTitle,
    double? oldValue,
    String oldCurrency = 'CAD',
  }) async {
    try {
      if (candidates.isEmpty) return null;
      if (!(await modelStatus()).isReady) return null;
      final shown = candidates.take(maxRefind).toList();
      final options = <CandidateOption>[
        for (var i = 0; i < shown.length; i++)
          (
            number: i + 1,
            value: shown[i].value,
            currency: shown[i].currency,
            inStock: shown[i].inStock,
            context: shown[i].context,
          ),
      ];
      final n = await _llm
          .pickCandidate(
            options: options,
            oldTitle: oldTitle,
            oldValue: oldValue,
            oldCurrency: oldCurrency,
          )
          .timeout(refindBudget, onTimeout: () => null);
      if (n == null || n < 1 || n > shown.length) return null;
      return n - 1;
    } on Object {
      return null;
    }
  }

  @override
  Future<DraftResult> draftWatch(String request, {String? link}) async {
    final parse = IntentParser.parse(request, link: link);
    try {
      final ready = (await modelStatus()).isReady;
      if (!ready) {
        return DraftFilled(
          IntentParser.productFallback(parse.card),
          quickRulesOnly: true,
        );
      }
      // The model always classifies; it also fills what Tier 0 left blank.
      final ask = {...parse.unresolved.intersection(_askable), ..._classify};
      return await _askModel(
        IntentParser.normalize(request),
        parse.card,
        ask,
        parse.currencyNamed,
        parse.kindByKeyword,
      ).timeout(
        fillBudget,
        // Out of time: the Tier 0 card; with no type it is the error text.
        onTimeout: () {
          final card = IntentParser.productFallback(parse.card);
          return card.type == null ? DraftFailed(card) : DraftFilled(card);
        },
      );
    } on Object {
      return DraftFailed(parse.card);
    }
  }

  Future<DraftResult> _askModel(
    String request,
    WatchCard tier0,
    Set<CardField> ask,
    bool currencyNamed,
    bool kindByKeyword,
  ) async {
    // The model answers the type and kind on its own: it does not see
    // Tier 0's guess for them. Tier 0's keywords are applied after.
    final base = tier0.copyWith(type: () => null, conditionKind: () => null);
    var card = base;
    var remaining = ask;
    String? previousError;
    // Attempt 1 is Tier 1. The one retry goes to Tier 2 when this phone has
    // it (arm64), else to Tier 1 again (x86_64 never asks Tier 2).
    final retryTier = _llm.tiers.contains(ModelTier.tier2)
        ? ModelTier.tier2
        : ModelTier.tier1;
    for (var attempt = 0; attempt < 2; attempt++) {
      Map<String, Object?>? answer;
      try {
        answer = await _llm.fillWatchCard(
          request: request,
          link: base.link,
          ask: remaining,
          previousError: previousError,
          known: card,
          tier: attempt == 0 ? ModelTier.tier1 : retryTier,
        );
      } on Object {
        answer = null;
      }
      if (answer == null) {
        previousError = 'no answer';
        continue;
      }
      final screened = WatchDraftValidator.screenModelOutput(
        answer,
        userLink: base.link,
        base: card,
        ask: remaining,
        currencyNamed: currencyNamed,
      );
      // A retry is screened against what attempt 1 kept and asks only for
      // the fields that are still blank.
      // FunctionGemma often names only the kind: derive the type from it.
      card = ModelCardMerge.withDerivedType(screened.kept, hint: tier0.type);
      remaining = {
        for (final f in remaining)
          if (card.isBlank(f)) f,
      };
      if (screened.errors.isEmpty || remaining.isEmpty) break;
      previousError = [
        for (final e in screened.errors.entries)
          '${e.key.name}: ${e.value.name}',
      ].join(', ');
    }
    // A retry that failed keeps whatever passed; the rest stays blank.
    final merged = ModelCardMerge.merge(
      tier0,
      card,
      kindByKeyword: kindByKeyword,
    );
    final out = merged.card;
    return out.type == null
        ? DraftFailed(out)
        : DraftFilled(out, usedModel: true, modelDecided: merged.modelDecided);
  }
}
