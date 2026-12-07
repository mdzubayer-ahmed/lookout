import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/ai_providers.dart';
import '../../../data/repositories/board_providers.dart';
import '../../../data/repositories/board_repository.dart';
import '../../../data/repositories/check_runner_providers.dart';
import '../../../data/repositories/first_value.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../data/repositories/source_providers.dart';
import '../../../data/repositories/source_repository.dart';
import '../../../data/repositories/watch_repository.dart';
import '../../../domain/models/candidate.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/source_read.dart';
import '../../../domain/models/watch.dart';
import '../../boards/board_copy.dart';
import '../../core/common_copy.dart';
import '../../core/pending_draft.dart';
import '../../core/watch_presentation.dart';
import '../confirm_copy.dart';

/// What Confirm value shows.
enum ConfirmPhase { loading, ready, noCandidates, failed, saving, saved }

/// Which button the screen has (SPEC 2.4 Modes).
enum ConfirmMode { newWatch, again, board }

/// The route's query: `?watch=` and `?board=`.
typedef ConfirmArgs = ({String? watchId, String? boardId});

/// The sheet and the highlight never list more than this many values.
const maxShownCandidates = 8;

class ConfirmValueState {
  const ConfirmValueState({
    this.phase = ConfirmPhase.loading,
    this.mode = ConfirmMode.newWatch,
    this.type = WatchType.price,
    this.title = '',
    this.candidates = const [],
    this.selected = 0,
    this.errorText,
    this.savedWatchId,
    this.canRetry = true,
  });

  final ConfirmPhase phase;
  final ConfirmMode mode;
  final WatchType type;

  /// The watch card's title (not page text).
  final String title;

  /// Verified candidates only, best first, at most [maxShownCandidates].
  final List<Candidate> candidates;

  /// Index of the highlighted candidate.
  final int selected;

  /// The reason line under the page error, or the save error.
  final String? errorText;
  final String? savedWatchId;

  /// False when Try again could never succeed (board mode, no draft).
  final bool canRetry;

  /// The candidate shown highlighted, or null when there is none.
  Candidate? get highlighted => selected >= 0 && selected < candidates.length
      ? candidates[selected]
      : null;

  ConfirmValueState copyWith({
    ConfirmPhase? phase,
    List<Candidate>? candidates,
    int? selected,
    String? Function()? errorText,
    String? savedWatchId,
  }) => ConfirmValueState(
    phase: phase ?? this.phase,
    mode: mode,
    type: type,
    title: title,
    candidates: candidates ?? this.candidates,
    selected: selected ?? this.selected,
    errorText: errorText == null ? this.errorText : errorText(),
    savedWatchId: savedWatchId ?? this.savedWatchId,
    canRetry: canRetry,
  );

  ConfirmValueState _with({
    required ConfirmPhase phase,
    ConfirmMode? mode,
    WatchType? type,
    String? title,
    String? errorText,
    bool retry = true,
    List<Candidate> candidates = const [],
    int selected = 0,
  }) => ConfirmValueState(
    phase: phase,
    mode: mode ?? this.mode,
    type: type ?? this.type,
    title: title ?? this.title,
    candidates: candidates,
    selected: selected,
    errorText: errorText,
    canRetry: retry,
  );
}

/// Confirm value view model (SPEC screen 4): opens the page, lists verified
/// candidates, moves the highlight, and saves.
class ConfirmValueViewModel extends Notifier<ConfirmValueState> {
  ConfirmValueViewModel(this.args);

  final ConfirmArgs args;
  int _loadId = 0;

  @override
  ConfirmValueState build() => ConfirmValueState(
    mode: args.watchId != null
        ? ConfirmMode.again
        : args.boardId != null
        ? ConfirmMode.board
        : ConfirmMode.newWatch,
  );

  /// Opens the page and fills the candidates. Safe to call again (Try again).
  Future<void> load() async {
    final id = ++_loadId;
    try {
      await _load(id);
    } on Object {
      // Any error from the source or the repository: show Try again.
      if (!ref.mounted || id != _loadId) return;
      state = state._with(
        phase: ConfirmPhase.failed,
        errorText: CommonCopy.noConnection,
      );
    }
  }

  Future<void> _load(int id) async {
    state = state._with(phase: ConfirmPhase.loading);
    final String url;
    final WatchType type;
    final String title;
    Watch? again;
    if (args.watchId != null) {
      final watch = await _watchOnce(args.watchId!);
      if (!ref.mounted || id != _loadId) return;
      if (watch == null) {
        // The repository says the watch is gone: nothing to retry.
        state = state._with(
          phase: ConfirmPhase.failed,
          errorText: WatchCopy.notFound,
          retry: false,
        );
        return;
      }
      (url, type, title) = (watch.sourceUrl, watch.type, watch.title);
      again = watch;
    } else {
      final boardId = args.boardId;
      if (boardId != null) {
        final owner = await _isOwner(boardId);
        if (!ref.mounted || id != _loadId) return;
        if (owner == null) {
          // The board could not be read: a temporary problem, Try again.
          state = state._with(
            phase: ConfirmPhase.failed,
            errorText: CommonCopy.noConnection,
          );
          return;
        }
        if (!owner) {
          // Only the owner adds targets: a member who reaches this route by
          // a link gets no way to save one.
          state = state._with(
            phase: ConfirmPhase.failed,
            errorText: BoardCopy.notAllowed,
            retry: false,
          );
          return;
        }
      }
      if (!ref.mounted || id != _loadId) return;
      final draft = ref.read(pendingDraftProvider);
      if (draft == null) {
        state = state._with(
          phase: ConfirmPhase.failed,
          errorText: ConfirmCopy.nothingToConfirm,
          retry: false,
        );
        return;
      }
      (url, type, title) = (draft.sourceUrl, draft.type, draft.title);
    }
    final result = await ref
        .read(sourceRepositoryProvider)
        .candidates(url, type);
    if (!ref.mounted || id != _loadId) return;
    switch (result) {
      case CandidatesFound(:final candidates):
        // A value not written in the page is never offered, let alone
        // highlighted (SPEC 2.4), unless it is the shop's own product data
        // (SourceKind.isStructured).
        final shown = [
          for (final c in candidates)
            if (c.inPage || c.sourceKind.isStructured) c,
        ].take(maxShownCandidates).toList();
        final selected = shown.isEmpty
            ? 0
            : again != null
            ? await _refind(again, shown)
            : await _firstPick(title, type, shown);
        if (!ref.mounted || id != _loadId) return;
        state = shown.isEmpty
            ? state._with(
                phase: ConfirmPhase.noCandidates,
                type: type,
                title: title,
              )
            : state._with(
                phase: ConfirmPhase.ready,
                type: type,
                title: title,
                candidates: shown,
                selected: selected,
              );
      case CandidatesFailed(:final reason):
        state = reason == SourceFailure.noCandidates
            ? state._with(
                phase: ConfirmPhase.noCandidates,
                type: type,
                title: title,
              )
            : state._with(
                phase: ConfirmPhase.failed,
                type: type,
                title: title,
                errorText: ConfirmCopy.reason(reason),
              );
    }
  }

  /// Again mode (D30, D32): the candidate the on-device model says is the
  /// watched value now. With no model or no answer it is the top one.
  /// The first highlight of a new watch. The shop's product data is the
  /// most reliable reading, so it stays first. A page with only text prices
  /// is the ambiguous case (savings, accessories, other products): there the
  /// on-device model picks which numbered candidate is the item's price
  /// (ADR-0001: it can only point at one). No model, no answer or a bad
  /// answer keeps the first candidate.
  Future<int> _firstPick(
    String title,
    WatchType type,
    List<Candidate> shown,
  ) async {
    if (shown.length < 2 ||
        type == WatchType.page ||
        type == WatchType.stock ||
        shown.first.sourceKind.isStructured ||
        shown.first.sourceKind == SourceKind.ticketmaster) {
      return 0;
    }
    try {
      final i = await ref
          .read(aiRepositoryProvider)
          .refind(shown, oldTitle: title);
      return i != null && i >= 0 && i < shown.length ? i : 0;
    } on Object {
      return 0;
    }
  }

  Future<int> _refind(Watch watch, List<Candidate> shown) async {
    try {
      final i = await ref
          .read(aiRepositoryProvider)
          .refind(
            shown,
            oldTitle: watch.title,
            oldValue: watch.lastValue,
            oldCurrency: watch.condition.currency,
          );
      return i != null && i >= 0 && i < shown.length ? i : 0;
    } on Object {
      return 0;
    }
  }

  /// True when the signed-in user owns board [boardId], false when they do
  /// not (or the board is gone), null when it could not be read.
  Future<bool?> _isOwner(String boardId) async {
    try {
      final board = await firstValue(
        ref.read(boardRepositoryProvider).board(boardId),
        within: firstValueTimeout,
      );
      return board != null && board.ownerId == ref.read(currentUidProvider);
    } on Object {
      return null;
    }
  }

  /// The watch's current value; null only when the repository says it does
  /// not exist. A stream error, a closed stream or a timeout throws, so the
  /// caller shows "No connection" instead of "not found". Listens and
  /// cancels without awaiting the cancel, so it never waits on the
  /// repository's stream teardown.
  Future<Watch?> _watchOnce(String id) => firstValue(
    ref.read(watchRepositoryProvider).watchOne(id),
    within: firstValueTimeout,
  );

  /// Moves the highlight to candidate [index] (Pick another value).
  void pick(int index) {
    if (state.phase != ConfirmPhase.ready) return;
    if (index < 0 || index >= state.candidates.length) return;
    state = state.copyWith(selected: index, errorText: () => null);
  }

  /// "Yes, ...": saves the highlighted candidate for the current mode.
  Future<void> save() async {
    final c = state.highlighted;
    if (state.phase != ConfirmPhase.ready || c == null) return;
    state = state.copyWith(phase: ConfirmPhase.saving, errorText: () => null);
    final repo = ref.read(watchRepositoryProvider);
    // Read before any await: the screen may close while saving.
    final draftNotifier = ref.read(pendingDraftProvider.notifier);
    final notifications = ref.read(notificationRepositoryProvider);
    final boards = ref.read(boardRepositoryProvider);
    try {
      final String savedId;
      if (args.watchId != null) {
        await repo.updateLocator(
          args.watchId!,
          c.sourceKind,
          c.locator,
          value: c.value,
          inStock: c.inStock,
          hash: c.sectionHash,
        );
        savedId = args.watchId!;
      } else {
        final draft = ref.read(pendingDraftProvider);
        if (draft == null) {
          state = state.copyWith(
            phase: ConfirmPhase.ready,
            errorText: () => ConfirmCopy.nothingToConfirm,
          );
          return;
        }
        final boardId = args.boardId;
        savedId = boardId == null
            ? await repo.create(draft, c)
            : await boards.addTarget(boardId, draft, c);
        // The watch or target exists now: never let a second Save create it
        // again.
        draftNotifier.set(null);
      }
      // The first saved watch asks Android for notification permission,
      // once ever (SPEC 2.4). Not awaited: the user sees "Watch saved" at
      // once and the system dialog opens over Watches.
      if (args.watchId == null && args.boardId == null) {
        unawaited(
          notifications.requestPermissionOnce().then((_) {}, onError: (_) {}),
        );
      }
      if (!ref.mounted) return;
      state = state.copyWith(phase: ConfirmPhase.saved, savedWatchId: savedId);
    } on BoardRepositoryException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: ConfirmPhase.ready,
        errorText: () => e.error == BoardError.notOwner
            ? BoardCopy.notAllowed
            : CommonCopy.noConnection,
      );
    } on WatchNotFoundException {
      // Again mode: the watch was deleted while the screen was open.
      if (!ref.mounted) return;
      state = state._with(
        phase: ConfirmPhase.failed,
        errorText: WatchCopy.notFound,
        retry: false,
      );
    } on Object {
      if (!ref.mounted) return;
      state = state.copyWith(
        phase: ConfirmPhase.ready,
        errorText: () => CommonCopy.noConnection,
      );
    }
  }
}

final confirmValueViewModelProvider = NotifierProvider.autoDispose
    .family<ConfirmValueViewModel, ConfirmValueState, ConfirmArgs>(
      ConfirmValueViewModel.new,
    );
