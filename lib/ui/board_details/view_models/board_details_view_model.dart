import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/board_alert_runner.dart';
import '../../../data/repositories/board_providers.dart';
import '../../../data/repositories/board_repository.dart';
import '../../../data/repositories/check_runner_providers.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../domain/models/board.dart';
import '../../../domain/models/board_check.dart';
import '../../../domain/models/board_target.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/member.dart';
import '../../../domain/price_stats.dart';
import '../../boards/board_copy.dart';
import '../../core/common_copy.dart';
import '../../core/watch_presentation.dart';
import '../../watch_details/view_models/watch_details_view_model.dart';

/// Checks older than this are not loaded (the deal history window, SPEC 4.3).
const boardChecksWindow = Duration(days: 60);

/// What Board details shows.
enum BoardDetailsPhase { loading, error, notMember, ready }

/// Re-evaluates and delivers board alerts (SPEC 4.6). Tests replace it.
final boardAlertRunnerProvider = Provider<BoardAlertRunner>(
  (ref) => BoardAlertRunner(
    boards: ref.watch(boardRepositoryProvider),
    alerts: ref.watch(alertCenterProvider),
    clock: ref.watch(clockProvider),
  ),
);

typedef BoardTargetKey = ({String boardId, String targetId});

final boardByIdProvider = StreamProvider.autoDispose.family<Board?, String>(
  (ref, id) => ref.watch(boardRepositoryProvider).board(id),
);

final boardMembersProvider = StreamProvider.autoDispose
    .family<List<Member>, String>(
      (ref, id) => ref.watch(boardRepositoryProvider).members(id),
    );

final boardTargetsProvider = StreamProvider.autoDispose
    .family<List<BoardTarget>, String>(
      (ref, id) => ref.watch(boardRepositoryProvider).targets(id),
    );

final boardChecksProvider = StreamProvider.autoDispose
    .family<List<BoardCheck>, BoardTargetKey>((ref, key) {
      final now = ref.read(clockProvider)();
      return ref
          .watch(boardRepositoryProvider)
          .checks(
            key.boardId,
            key.targetId,
            since: now.subtract(boardChecksWindow),
          );
    });

/// True while "Add my check" runs for one target (the button is disabled).
class CheckInProgress extends Notifier<bool> {
  CheckInProgress(this.key);

  final BoardTargetKey key;

  @override
  bool build() => false;

  void set(bool running) => state = running;
}

final boardCheckInProgressProvider = NotifierProvider.autoDispose
    .family<CheckInProgress, bool, BoardTargetKey>(CheckInProgress.new);

/// The chart of daily values (median of the members' values per day). Only
/// the screen-reader summary differs from the watch chart.
class SharedChartData extends ChartData {
  const SharedChartData({
    required super.points,
    required super.median,
    required super.latestTone,
    required this.seenToday,
  }) : super(target: null);

  final int seenToday;

  @override
  String get summary =>
      'Shared history, ${points.length} days. '
      'Latest ${formatShortPrice(points.last.value)}, '
      'seen by ${BoardCopy.members(seenToday)} today.';
}

/// One line of the checks list.
class CheckRow {
  const CheckRow({required this.check, required this.name});

  final BoardCheck check;

  /// The member's board name, or "Former member".
  final String name;

  /// "$79" or "not on sale".
  String get valueText => check.value == null
      ? BoardCopy.notOnSaleCheck
      : formatShortPrice(check.value!);
}

/// One target card and its shared history sheet.
class TargetSummary {
  const TargetSummary({
    required this.target,
    required this.line,
    required this.tone,
    required this.seenToday,
    required this.checkedToday,
    required this.rows,
    required this.checks,
    this.chart,
  });

  final BoardTarget target;

  /// "From $79 · seen by 3 today".
  final String line;
  final StatusTone tone;

  /// Distinct members with a check today (UTC).
  final int seenToday;

  /// The signed-in user already has today's check.
  final bool checkedToday;

  /// Newest first.
  final List<CheckRow> rows;

  /// Oldest first, for the alert policy.
  final List<BoardCheck> checks;

  /// Null before the second day with a value.
  final ChartData? chart;

  String get semanticsLabel =>
      '${target.title}, ${line.replaceAll(' · ', ', ')}. '
      'Opens shared history.';
}

/// State of Board details (SPEC screen 8).
class BoardDetailsState {
  const BoardDetailsState({
    required this.phase,
    this.board,
    this.isOwner = false,
    this.targets = const [],
    this.members = const [],
  });

  final BoardDetailsPhase phase;
  final Board? board;
  final bool isOwner;
  final List<TargetSummary> targets;
  final List<Member> members;

  TargetSummary? target(String id) {
    for (final t in targets) {
      if (t.target.id == id) return t;
    }
    return null;
  }
}

/// Board details view model (SPEC screen 8). Owner-only commands are refused
/// for members here and again by the repository (and the rules, T13). Each
/// command returns the text to show when it fails, or null.
class BoardDetailsViewModel extends Notifier<BoardDetailsState> {
  BoardDetailsViewModel(this.boardId);

  final String boardId;

  @override
  BoardDetailsState build() {
    final uid = ref.watch(currentUidProvider);
    final board = ref.watch(boardByIdProvider(boardId));
    final members = ref.watch(boardMembersProvider(boardId));
    final targets = ref.watch(boardTargetsProvider(boardId));
    final checks = <String, AsyncValue<List<BoardCheck>>>{
      for (final t in targets.value ?? const <BoardTarget>[])
        t.id: ref.watch(
          boardChecksProvider((boardId: boardId, targetId: t.id)),
        ),
    };
    if (board.hasError ||
        members.hasError ||
        targets.hasError ||
        checks.values.any((c) => c.hasError)) {
      return const BoardDetailsState(phase: BoardDetailsPhase.error);
    }
    if (!board.hasValue || !members.hasValue || !targets.hasValue) {
      return const BoardDetailsState(phase: BoardDetailsPhase.loading);
    }
    final b = board.value;
    final memberList = members.value!;
    if (b == null || !memberList.any((m) => m.uid == uid)) {
      return const BoardDetailsState(phase: BoardDetailsPhase.notMember);
    }
    if (checks.values.any((c) => !c.hasValue)) {
      return const BoardDetailsState(phase: BoardDetailsPhase.loading);
    }
    final now = ref.watch(clockProvider)();
    // "Today" and "seen by k today" are relative to the UTC day: rebuild just
    // after the next UTC midnight so they roll over with the board open.
    final nextDay = BoardCheck.dayOf(now).add(const Duration(days: 1));
    final rollover = Timer(
      nextDay.difference(now) + const Duration(seconds: 1),
      ref.invalidateSelf,
    );
    ref.onDispose(rollover.cancel);
    _evaluateOnce();
    final names = {for (final m in memberList) m.uid: m.name};
    final summaries = [
      for (final t in targets.value!)
        _summary(t, checks[t.id]!.value!, names, uid, now),
    ];
    return BoardDetailsState(
      phase: BoardDetailsPhase.ready,
      board: b,
      isOwner: b.ownerId == uid,
      targets: summaries,
      members: memberList,
    );
  }

  bool _evaluated = false;

  /// Board alerts are re-evaluated once each time the board opens (SPEC 4.6);
  /// later rebuilds do not run it again. The runner applies the dedupe key,
  /// Repeat alert after and quiet hours, and shows the notice.
  void _evaluateOnce() {
    if (_evaluated) return;
    _evaluated = true;
    Future.microtask(() {
      if (ref.mounted) unawaited(evaluateAlerts());
    });
  }

  /// Runs the board alert evaluation now. Returns the notices raised.
  Future<int> evaluateAlerts() =>
      ref.read(boardAlertRunnerProvider).evaluateBoard(boardId);

  static TargetSummary _summary(
    BoardTarget t,
    List<BoardCheck> all,
    Map<String, String> names,
    String? uid,
    DateTime now,
  ) {
    final today = BoardCheck.dayOf(now);
    final todays = [
      for (final c in all)
        if (BoardCheck.dayOf(c.checkedAt) == today) c,
    ];
    final seen = {for (final c in todays) c.uid}.length;
    final values = [
      for (final c in todays)
        if (c.value != null) c.value!,
    ];
    final lowest = values.isEmpty
        ? null
        : values.reduce((a, b) => a < b ? a : b);

    String? head;
    var tone = StatusTone.neutral;
    if (seen > 0) {
      if (lowest != null) {
        head = t.type == WatchType.tickets
            ? 'From ${formatShortPrice(lowest)}'
            : formatShortPrice(lowest);
        tone = t.type == WatchType.tickets ? StatusTone.info : StatusTone.plain;
      } else {
        head = switch (t.type) {
          WatchType.tickets => BoardCopy.notOnSale,
          WatchType.stock => WatchCopy.outOfStock,
          _ => BoardCopy.noValueToday,
        };
      }
      if (t.type == WatchType.stock && todays.any((c) => c.inStock == true)) {
        head = WatchCopy.inStock;
        tone = StatusTone.good;
      }
    }
    // SPEC 6 / wireframe 8: "Not on sale yet · seen by 2" has no "today".
    final line = head == null
        ? BoardCopy.noChecksToday
        : head == BoardCopy.notOnSale
        ? '$head · seen by $seen'
        : '$head · seen by $seen today';

    // Daily series: the median of each day's member values.
    final byDay = <DateTime, List<double>>{};
    for (final c in all) {
      if (c.value != null) {
        byDay
            .putIfAbsent(BoardCheck.dayOf(c.checkedAt), () => [])
            .add(c.value!);
      }
    }
    final days = byDay.keys.toList()..sort();
    ChartData? chart;
    if (days.length >= 2) {
      final series = [for (final d in days) medianOf(byDay[d]!)!];
      chart = SharedChartData(
        points: [
          for (var i = 0; i < days.length; i++)
            (
              day: days[i].difference(days.first).inDays.toDouble(),
              value: series[i],
            ),
        ],
        median: medianOf(series)!,
        latestTone: tone,
        seenToday: seen,
      );
    }

    final newestFirst = [...all]
      ..sort((a, b) => b.checkedAt.compareTo(a.checkedAt));
    return TargetSummary(
      target: t,
      line: line,
      tone: tone,
      seenToday: seen,
      checkedToday: todays.any((c) => c.uid == uid),
      rows: [
        for (final c in newestFirst)
          CheckRow(check: c, name: names[c.uid] ?? BoardCopy.formerMember),
      ],
      checks: List.unmodifiable(all),
      chart: chart,
    );
  }

  Future<String?> _run(Future<void> Function() op) async {
    try {
      await op();
      return null;
    } on BoardRepositoryException catch (e) {
      return switch (e.error) {
        BoardError.notOwner => BoardCopy.notAllowed,
        BoardError.ownerCannotLeave => BoardCopy.ownerCannotLeave,
        BoardError.alreadyCheckedToday => BoardCopy.checkedToday,
        BoardError.targetNotFound => BoardCopy.targetRemoved,
        _ => CommonCopy.noConnection,
      };
    } on BoardValueLost {
      return BoardCopy.couldNotRead;
    } catch (_) {
      // A value reader that throws, a rejected value: nothing was saved.
      return CommonCopy.noConnection;
    }
  }

  BoardRepository get _repo => ref.read(boardRepositoryProvider);

  /// Owner: remove a member (past checks stay).
  Future<String?> removeMember(String uid) async {
    if (!state.isOwner) return BoardCopy.notAllowed;
    return _run(() => _repo.removeMember(boardId, uid));
  }

  /// Member: leave. The owner cannot.
  Future<String?> leave() async {
    if (state.isOwner) return BoardCopy.ownerCannotLeave;
    return _run(() => _repo.leave(boardId));
  }

  /// Owner: remove a target and its checks.
  Future<String?> removeTarget(String targetId) async {
    if (!state.isOwner) return BoardCopy.notAllowed;
    return _run(() => _repo.removeTarget(boardId, targetId));
  }

  /// Owner: delete one bad check.
  Future<String?> deleteCheck(String targetId, String checkId) async {
    if (!state.isOwner) return BoardCopy.notAllowed;
    return _run(() => _repo.deleteCheck(boardId, targetId, checkId));
  }

  final _running = <String>{};

  /// My check for today: once per UTC day (id `<uid>_<yyyy-MM-dd>`). The day
  /// comes from the clock now, not from the last rebuild; the repository has
  /// the final say on duplicates. A second call for the same target while one
  /// runs does nothing.
  Future<String?> addMyCheck(String targetId) async {
    final summary = state.target(targetId);
    if (summary == null) return CommonCopy.noConnection;
    if (!_running.add(targetId)) return null;
    final progress = boardCheckInProgressProvider((
      boardId: boardId,
      targetId: targetId,
    ));
    ref.read(progress.notifier).set(true);
    try {
      final uid = ref.read(currentUidProvider);
      final today = BoardCheck.dayOf(ref.read(clockProvider)());
      final done = summary.checks.any(
        (c) => c.uid == uid && BoardCheck.dayOf(c.checkedAt) == today,
      );
      if (done) return BoardCopy.checkedToday;
      return await _run(() async {
        final reading = await ref.read(boardValueReaderProvider)(
          summary.target,
          summary.checks,
        );
        await _repo.addMyCheck(
          boardId,
          targetId,
          value: reading.value,
          inStock: reading.inStock,
        );
      });
    } finally {
      _running.remove(targetId);
      if (ref.mounted) ref.read(progress.notifier).set(false);
    }
  }

  /// Retry after a load error: reload every provider this board reads (they
  /// keep their error, so invalidating only this view model is not enough).
  void retry() {
    final targets = ref.read(boardTargetsProvider(boardId)).value;
    ref.invalidate(boardByIdProvider(boardId));
    ref.invalidate(boardMembersProvider(boardId));
    ref.invalidate(boardTargetsProvider(boardId));
    for (final t in targets ?? const <BoardTarget>[]) {
      ref.invalidate(boardChecksProvider((boardId: boardId, targetId: t.id)));
    }
    ref.invalidateSelf();
  }

  /// Share the join text. True when it went to the clipboard.
  Future<bool> share() {
    final board = state.board;
    if (board == null) return Future.value(false);
    return ref
        .read(shareServiceProvider)
        .share(BoardCopy.shareText(board.name, board.joinCode));
  }
}

final boardDetailsViewModelProvider = NotifierProvider.autoDispose
    .family<BoardDetailsViewModel, BoardDetailsState, String>(
      BoardDetailsViewModel.new,
    );
