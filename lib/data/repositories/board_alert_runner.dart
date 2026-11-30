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
  });

  final BoardRepository boards;
  final AlertCenter alerts;
  final DateTime Function() clock;

  /// How far back checks are loaded (the deal history window, SPEC 4.3).
  final Duration window;

  /// Every board the member is on. Returns the number of notices raised
  /// (shown or held). One failing board never stops the others.
  Future<int> runAll() async {
    final List<String> ids;
    try {
      ids = [for (final b in await firstValue(boards.myBoards())) b.id];
    } on Object {
      return 0;
    }
    var raised = 0;
    for (final id in ids) {
      raised += await evaluateBoard(id);
    }
    return raised;
  }

  /// One board. Never throws.
  Future<int> evaluateBoard(String boardId) async {
    var raised = 0;
    try {
      final board = await firstValue(boards.board(boardId));
      if (board == null) return 0;
      final now = clock();
      final today = BoardCheck.dayOf(now);
      final targets = await firstValue(boards.targets(boardId));
      for (final t in targets) {
        final checks = await firstValue(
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
