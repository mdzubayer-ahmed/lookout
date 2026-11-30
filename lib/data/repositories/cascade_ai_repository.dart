import 'dart:async';

import '../../domain/intent_parser.dart';
import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';
import '../../domain/watch_draft_validator.dart';
import '../services/llm_service.dart';
import 'ai_repository.dart';

/// The real [AiRepository]: Tier 0 parser, then the model for the fields
/// Tier 0 could not fill (ADR-0001). Nothing here touches the network.
class CascadeAiRepository implements AiRepository {
  CascadeAiRepository(this._llm);

  final LlmService _llm;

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
  Future<DraftResult> draftWatch(String request, {String? link}) async {
    final parse = IntentParser.parse(request, link: link);
    try {
      final ask = parse.unresolved.intersection(_askable);
      final ready = (await modelStatus()).isReady;
      if (!ready) {
        return DraftFilled(parse.card, quickRulesOnly: true);
      }
      if (ask.isEmpty) return DraftFilled(parse.card);
      return await _askModel(
        IntentParser.normalize(request),
        parse.card,
        ask,
        parse.currencyNamed,
      );
    } on Object {
      return DraftFailed(parse.card);
    }
  }

  Future<DraftResult> _askModel(
    String request,
    WatchCard base,
    Set<CardField> ask,
    bool currencyNamed,
  ) async {
    var card = base;
    var remaining = ask;
    String? previousError;
    for (var attempt = 0; attempt < 2; attempt++) {
      Map<String, Object?>? answer;
      try {
        answer = await _llm.fillWatchCard(
          request: request,
          link: base.link,
          ask: remaining,
          previousError: previousError,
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
      card = screened.kept;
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
    return card.type == null
        ? DraftFailed(card)
        : DraftFilled(card, usedModel: true);
  }
}
