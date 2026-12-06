import '../../domain/alert_policy.dart';
import '../../domain/board_alert_policy.dart';
import '../../domain/models/board_check.dart';
import 'alert_center.dart';
import 'board_repository.dart';
import 'first_value.dart';

/// Re-evaluates board alerts from every member's checks (SPEC 4.6) and hands
/// new ones to [AlertCenter], which applies the once-per-target-day key,
/// Repeat alert after and quiet hours. Runs after the member's own checks in
/// the daily run and whenever Board details opens.
class BoardAlertRunner {
  BoardAlertRunner({
    required this.boards,
    required this.alerts,
    required this.clock,
    this.window = const Duration(days: 60),
    this.startCutoff = const Duration(minutes: 7, seconds: 30),
    this.readTimeout = const Duration(seconds: 15),
  });

  final BoardRepository boards;
  final AlertCenter alerts;
  final DateTime Function() clock;

  /// No new board starts this long after the daily run began.
  final Duration startCutoff;

  /// Safety net around each repository read.
  final Duration readTimeout;

  Future<T> _first<T>(Stream<T> s) => firstValue(s, within: readTimeout);

  /// How far back checks are loaded (the deal history window, SPEC 4.3).
  final Duration window;

  /// Every board the member is on. Returns the number of notices raised
  /// (shown or held). One failing board never stops the others.
  ///
  /// [started] is when the daily run began: no new board starts once
  /// [startCutoff] has passed since then.
  Future<int> runAll({DateTime? started}) async {
    bool pastCutoff() =>
        started != null && clock().difference(started) >= startCutoff;
    if (pastCutoff()) return 0;
    final List<String> ids;
    try {
      ids = [for (final b in await _first(boards.myBoards())) b.id];
    } on Object {
      return 0;
    }
    var raised = 0;
    for (final id in ids) {
      if (pastCutoff()) break;
      raised += await evaluateBoard(id, started: started);
    }
    return raised;
  }

  /// One board. Never throws. With [started] (the daily run), no read begins
  /// once [startCutoff] has passed since then: the evaluation ends, and the
  /// targets not reached are neither alerted nor marked alerted (B80). Without
  /// it (Board details) there is no cutoff.
  Future<int> evaluateBoard(String boardId, {DateTime? started}) async {
    bool pastCutoff() =>
        started != null && clock().difference(started) >= startCutoff;
    var raised = 0;
    try {
      final board = await _first(boards.board(boardId));
      if (board == null) return 0;
      final now = clock();
      final today = BoardCheck.dayOf(now);
      if (pastCutoff()) return 0;
      final targets = await _first(boards.targets(boardId));
      for (final t in targets) {
        if (pastCutoff()) break;
        final checks = await _first(
          boards.checks(boardId, t.id, since: now.subtract(window)),
        );
        final done = <String>{};
        for (var back = 0; back <= 1; back++) {
          final key =
              'board:$boardId:${t.id}:'
              '${BoardCheck.dayKey(today.subtract(Duration(days: back)))}';
          if (await alerts.alreadyAlerted(key)) done.add(key);
        }
        for (final alert in BoardAlertPolicy.evaluateRecent(
          boardId,
          t,
          checks,
          now,
          alerted: done,
        )) {
          try {
            final result = await alerts.deliver(
              AlertPolicy.boardAlert(alert, board.name),
            );
            if (result is! Suppressed) raised++;
          } on Object {
            // A failed notice changes nothing; the next run tries again.
          }
        }
      }
    } on Object {
      // Repository trouble: this board is skipped.
    }
    return raised;
  }
}
