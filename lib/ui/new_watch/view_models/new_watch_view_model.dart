import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/ai_providers.dart';
import '../../../data/repositories/ai_repository.dart';
import '../../../domain/intent_parser.dart';
import '../../../domain/link_rules.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/watch_card.dart';
import '../../../domain/models/watch_draft.dart';
import '../../../domain/watch_draft_validator.dart';
import '../../core/pending_draft.dart';

/// What New watch shows.
enum NewWatchPhase { idle, working, card, failed }

/// The route's query: `?board=` and `?link=`.
typedef NewWatchArgs = ({String? boardId, String? link});

class NewWatchState {
  const NewWatchState({
    this.request = '',
    this.link = '',
    this.phase = NewWatchPhase.idle,
    this.card = const WatchCard(),
    this.editing = false,
    this.errors = const {},
    this.quickRulesOnly = false,
    this.revision = 0,
    this.linkRevision = 0,
    this.boardId,
  });

  /// The request text lives only here, in memory: it is never put on the
  /// card, the draft or a repository (ADR-0003).
  final String request;
  final String link;
  final NewWatchPhase phase;
  final WatchCard card;
  final bool editing;

  /// One error per blank or wrong card field.
  final Map<CardField, CardError> errors;
  final bool quickRulesOnly;

  /// Bumped when the card is replaced as a whole (Create, Edit), so the
  /// screen can rebuild its text fields from the new card.
  final int revision;

  /// Bumped when the top Link field changes the shown card's link (B73), so
  /// only the card's own link field is rebuilt; the other card fields keep
  /// what the user is typing.
  final int linkRevision;
  final String? boardId;

  bool get isBoard => boardId != null;
  bool get working => phase == NewWatchPhase.working;

  /// The card is shown after Create, or while editing.
  bool get cardVisible =>
      phase == NewWatchPhase.card || phase == NewWatchPhase.failed || editing;

  bool get canCreate =>
      !working && (request.trim().isNotEmpty || link.trim().isNotEmpty);

  /// Next is enabled only for a valid card (SPEC 4.7).
  bool get canNext => cardVisible && !working && errors.isEmpty;

  /// Types the card may have here.
  List<WatchType> get allowedTypes =>
      isBoard ? WatchDraftValidator.boardTypes : WatchType.values;

  NewWatchState copyWith({
    String? request,
    String? link,
    NewWatchPhase? phase,
    WatchCard? card,
    bool? editing,
    Map<CardField, CardError>? errors,
    bool? quickRulesOnly,
    int? revision,
    int? linkRevision,
  }) => NewWatchState(
    request: request ?? this.request,
    link: link ?? this.link,
    phase: phase ?? this.phase,
    card: card ?? this.card,
    editing: editing ?? this.editing,
    errors: errors ?? this.errors,
    quickRulesOnly: quickRulesOnly ?? this.quickRulesOnly,
    revision: revision ?? this.revision,
    linkRevision: linkRevision ?? this.linkRevision,
    boardId: boardId,
  );
}

/// New watch view model (SPEC screen 3): the request, the link, the
/// on-device cascade, and the editable watch card.
class NewWatchViewModel extends Notifier<NewWatchState> {
  NewWatchViewModel(this.args);

  final NewWatchArgs args;
  int _generation = 0;

  @override
  NewWatchState build() =>
      NewWatchState(link: _clampLink(args.link ?? ''), boardId: args.boardId);

  // A link from outside the app only pre-fills the field; cap its size.
  static String _clampLink(String link) {
    if (link.length <= LinkRules.maxLength) return link;
    var end = LinkRules.maxLength;
    final last = link.codeUnitAt(end - 1);
    // Do not leave a lone high surrogate when the cut splits a pair.
    if (last >= 0xD800 && last <= 0xDBFF) end--;
    return link.substring(0, end);
  }

  /// The request box. At most 300 characters (SPEC 4.7).
  void setRequest(String text) {
    final clamped = text.runes.length > IntentParser.maxLength
        ? String.fromCharCodes(text.runes.take(IntentParser.maxLength))
        : text;
    state = state.copyWith(request: clamped);
  }

  /// The Link field. Once the card is shown, the field and the card's link
  /// are one value, so what Next saves is what the field shows (B73).
  void setLink(String text) {
    final link = _clampLink(text);
    if (!state.cardVisible) {
      state = state.copyWith(link: link);
      return;
    }
    // Rebuild only the card's own link field, not the other card fields.
    state = state.copyWith(link: link, linkRevision: state.linkRevision + 1);
    _update(state.card.copyWith(link: () => LinkRules.withScheme(link)));
  }

  /// Create watch with on-device AI: runs the cascade and fills the card.
  Future<void> create() async {
    if (!state.canCreate) return;
    final id = ++_generation;
    state = state.copyWith(phase: NewWatchPhase.working, editing: false);
    final link = state.link.trim();
    DraftResult result;
    try {
      result = await ref
          .read(aiRepositoryProvider)
          .draftWatch(state.request, link: link.isEmpty ? null : link);
    } on Object {
      result = DraftFailed(WatchCard(link: link.isEmpty ? null : link));
    }
    if (!ref.mounted || id != _generation) return;
    var card = result.card;
    // The user kept typing in the Link field during create(): the newest
    // typed link wins over the older one the card was drafted from.
    final typed = state.link;
    final newerLink = typed.trim() != link;
    if (newerLink) card = card.copyWith(link: () => typed.trim());
    // A board target is never a page watch (SPEC 3): leave it blank.
    if (state.isBoard && !WatchDraftValidator.boardTypes.contains(card.type)) {
      card = card.copyWith(type: () => null, conditionKind: () => null);
    }
    final failed = result is DraftFailed;
    state = state.copyWith(
      phase: failed ? NewWatchPhase.failed : NewWatchPhase.card,
      card: card,
      link: newerLink ? typed : (card.link ?? typed),
      editing: failed,
      errors: WatchDraftValidator.errorsOf(card, board: state.isBoard),
      quickRulesOnly: result is DraftFilled && result.quickRulesOnly,
      revision: state.revision + 1,
    );
  }

  /// Edit: makes the card editable in place, or read-only again.
  void edit() {
    final show = state.phase == NewWatchPhase.idle;
    state = state.copyWith(
      phase: show ? NewWatchPhase.card : null,
      editing: !state.editing,
      revision: state.revision + 1,
      errors: WatchDraftValidator.errorsOf(state.card, board: state.isBoard),
    );
  }

  void setType(WatchType type) {
    final allowed = type.allowedConditions;
    var kind = state.card.conditionKind;
    if (kind == null || !allowed.contains(kind)) {
      kind = allowed.length == 1 ? allowed.first : null;
    }
    _update(
      state.card.copyWith(
        type: () => type,
        conditionKind: () => kind,
        threshold: () =>
            kind == ConditionKind.belowTarget ? state.card.threshold : null,
      ),
    );
  }

  void setTitle(String text) => _update(state.card.copyWith(title: () => text));

  void setCardLink(String text) {
    final link = _clampLink(text);
    state = state.copyWith(link: link);
    _update(state.card.copyWith(link: () => LinkRules.withScheme(link)));
  }

  void setConditionKind(ConditionKind kind) => _update(
    state.card.copyWith(
      conditionKind: () => kind,
      threshold: () =>
          kind == ConditionKind.belowTarget ? state.card.threshold : null,
    ),
  );

  void setThreshold(double? value) =>
      _update(state.card.copyWith(threshold: () => value));

  void _update(WatchCard card) {
    state = state.copyWith(
      card: card,
      errors: WatchDraftValidator.errorsOf(card, board: state.isBoard),
    );
  }

  /// Next: hands the valid card to Confirm value. Null (nothing happens)
  /// while the card is invalid.
  WatchDraft? next() {
    if (!state.canNext) return null;
    final check = WatchDraftValidator.validate(
      state.card,
      board: state.isBoard,
    );
    if (check is! CardValid) return null;
    ref.read(pendingDraftProvider.notifier).set(check.draft);
    return check.draft;
  }
}

final newWatchViewModelProvider = NotifierProvider.autoDispose
    .family<NewWatchViewModel, NewWatchState, NewWatchArgs>(
      NewWatchViewModel.new,
    );
