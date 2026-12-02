import '../../domain/alert_policy.dart';
import '../../domain/models/board.dart';
import '../../domain/models/board_check.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/source_read.dart';
import 'board_repository.dart';
import 'first_value.dart';
import 'source_repository.dart';

/// What the board part of a daily run did.
class BoardCheckReport {
  const BoardCheckReport({
    this.saved = 0,
    this.lost = 0,
    this.failed = 0,
    this.skipped = 0,
    this.stoppedEarly = false,
  });

  final int saved;

  /// The value could not be read: no check saved.
  final int lost;
  final int failed;

  /// Already checked today by this member.
  final int skipped;
  final bool stoppedEarly;
}

/// The member's own daily check of every board target (SPEC 4.4): reads each
/// target with this phone and saves one check per target per UTC day. It runs
/// after the watches and shares their start cutoff. One failing target never
/// stops the others. Page text never reaches this class.
class BoardCheckRunner {
  BoardCheckRunner({
    required this.boards,
    required this.source,
    required this.uid,
    required this.clock,
    this.startCutoff = const Duration(minutes: 7, seconds: 30),
    this.readTimeout = const Duration(seconds: 25),
    this.targetTimeout = const Duration(seconds: 60),
  });

  final BoardRepository boards;
  final SourceRepository source;

  /// The signed-in member whose checks are looked for.
  final String uid;
  final DateTime Function() clock;
  final Duration startCutoff;
  final Duration readTimeout;
  final Duration targetTimeout;

  /// [started] is when the daily run began (the watches' clock reading):
  /// no new check starts once [startCutoff] has passed since then.
  Future<BoardCheckReport> runDaily(DateTime started) async {
    var saved = 0, lost = 0, failed = 0, skipped = 0;
    var stopped = false;
    final pairs = <(String, BoardTarget)>[];
    bool pastCutoff() => clock().difference(started) >= startCutoff;
    // No board read starts once the shared cutoff has passed (B80).
    if (pastCutoff()) return const BoardCheckReport(stoppedEarly: true);
    final List<Board> list;
    try {
      list = await firstValue(boards.myBoards(), within: firstValueTimeout);
    } on Object {
      return const BoardCheckReport();
    }
    for (final b in list) {
      if (pastCutoff()) {
        stopped = true;
        break;
      }
      // One board that cannot be read (left or removed mid-run, a timeout)
      // does not stop the others.
      try {
        final targets = await firstValue(
          boards.targets(b.id),
          within: firstValueTimeout,
        );
        for (final t in targets) {
          pairs.add((b.id, t));
        }
      } on Object {
        continue;
      }
    }
    for (final (boardId, target) in pairs) {
      if (clock().difference(started) >= startCutoff) {
        stopped = true;
        break;
      }
      switch (await _guarded(boardId, target)) {
        case _Result.saved:
          saved++;
        case _Result.lost:
          lost++;
        case _Result.failed:
          failed++;
        case _Result.skipped:
          skipped++;
      }
    }
    return BoardCheckReport(
      saved: saved,
      lost: lost,
      failed: failed,
      skipped: skipped,
      stoppedEarly: stopped,
    );
  }

  Future<_Result> _guarded(String boardId, BoardTarget target) async {
    try {
      return await _check(boardId, target).timeout(targetTimeout);
    } on Object {
      return _Result.failed;
    }
  }

  Future<_Result> _check(String boardId, BoardTarget target) async {
    final today = BoardCheck.dayOf(clock());
    final mine = await firstValue(
      boards.checks(boardId, target.id, since: today),
      within: firstValueTimeout,
    );
    if (mine.any(
      (c) => c.uid == uid && BoardCheck.dayOf(c.checkedAt) == today,
    )) {
      return _Result.skipped;
    }
    final SourceRead read;
    try {
      read = await source.read(target.asWatch()).timeout(readTimeout);
    } on Object {
      return _Result.failed;
    }
    switch (read) {
      case ValueLost(:final reason):
        return reason.isTransient ? _Result.failed : _Result.lost;
      case ValueRead(:final value, :final inStock):
        // D9: no value is only allowed when out of stock.
        if (value == null && inStock == true) return _Result.lost;
        try {
          await boards.addMyCheck(
            boardId,
            target.id,
            value: value,
            inStock: inStock ?? value != null,
          );
        } on BoardRepositoryException catch (e) {
          // Another run saved it first.
          if (e.error == BoardError.alreadyCheckedToday) return _Result.skipped;
          rethrow;
        }
        return _Result.saved;
    }
  }
}

enum _Result { saved, lost, failed, skipped }
