// BUG: B80. When the watches use up the daily budget, boardDailyRunProvider
// still calls BoardCheckRunner.runDaily and BoardAlertRunner.runAll. Both read
// before they look at the shared cutoff: myBoards() and then targets() for
// every board, each read allowed up to 15 s (firstValueTimeout). A run that
// is already past the 7.5 min cutoff (watches can end at about 8.5 min) can
// spend 15 s x (2 + boards) on reads whose result is thrown away, which
// pushes it past WorkManager's 10 minute limit.
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/board_alert_runner.dart';
import 'package:lookout/data/repositories/board_check_runner.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/domain/models/board.dart';
import 'package:lookout/domain/models/board_check.dart';
import 'package:lookout/domain/models/board_target.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/member.dart';

class _CountingBoards extends FakeBoardRepository {
  _CountingBoards(DateTime now)
    : super(uid: 'u1', data: FakeBoardData.seeded('u1', now), clock: () => now);
  int myBoardsReads = 0;
  int targetReads = 0;

  @override
  Stream<List<Board>> myBoards() {
    myBoardsReads++;
    return super.myBoards();
  }

  @override
  Stream<List<BoardTarget>> targets(String boardId) {
    targetReads++;
    return super.targets(boardId);
  }
}

class _JumpingBoardsOn extends FakeBoardRepository {
  _JumpingBoardsOn(FakeBoardData data, DateTime Function() clock, this.onRead)
    : super(uid: 'me', data: data, clock: clock);
  final void Function() onRead;
  int checkReads = 0;

  @override
  Stream<List<BoardCheck>> checks(
    String boardId,
    String targetId, {
    required DateTime since,
  }) {
    if (++checkReads == 1) onRead();
    return super.checks(boardId, targetId, since: since);
  }
}

/// Counts reads and moves a shared clock forward after the first one.
class _JumpingBoards extends _CountingBoards {
  _JumpingBoards(super.now, this.onFirstRead);
  final void Function() onFirstRead;

  @override
  Stream<List<Board>> myBoards() {
    final s = super.myBoards();
    if (myBoardsReads == 1) onFirstRead();
    return s;
  }
}

BoardTarget _target(String id) => BoardTarget(
  id: id,
  boardId: 'b1',
  title: 'Show $id, Ctr',
  type: WatchType.tickets,
  sourceUrl: 'https://t.example/$id',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: const Condition(kind: ConditionKind.onSale),
  createdAt: DateTime.utc(2026, 11, 1),
);

FakeBoardData _data(int targets, {DateTime? checkedAt}) => FakeBoardData(
  boards: [
    Board(
      id: 'b1',
      name: 'Board b1',
      ownerId: 'me',
      joinCode: 'K7P-29Q',
      createdAt: DateTime.utc(2026, 11, 1),
    ),
  ],
  members: {
    'b1': [
      Member(
        uid: 'me',
        name: 'me',
        role: MemberRole.owner,
        code: 'K7P-29Q',
        joinedAt: DateTime.utc(2026, 11, 1),
      ),
      for (final u in ['a', 'b'])
        Member(
          uid: u,
          name: u,
          role: MemberRole.member,
          code: 'K7P-29Q',
          joinedAt: DateTime.utc(2026, 11, 1),
        ),
    ],
  },
  targets: [for (var i = 0; i < targets; i++) _target('t$i')],
  checks: [
    if (checkedAt != null)
      for (var i = 0; i < targets; i++)
        for (final u in ['a', 'b'])
          BoardCheck(
            id: BoardCheck.idFor(u, checkedAt),
            targetId: 't$i',
            uid: u,
            checkedAt: checkedAt,
            value: 60,
            inStock: true,
          ),
  ],
);

AlertCenter _center(
  DateTime now, [
  FakeNotificationRepository? notifications,
]) => AlertCenter(
  ownerUid: 'me',
  currentUid: () => 'me',
  settings: FakeSettingsRepository(
    settings: const AlertSettings(quietStartMinute: 0, quietEndMinute: 0),
  ),
  notifications: notifications ?? FakeNotificationRepository(),
  clock: () => now,
);

void main() {
  test('B80 a board run started past the cutoff reads no boards', () async {
    final now = DateTime.utc(2030, 1, 1, 15);
    final boards = _CountingBoards(now);
    // The watches ended 8 minutes into the run.
    final started = now.subtract(const Duration(minutes: 8));
    final report = await BoardCheckRunner(
      boards: boards,
      source: FakeSourceRepository(),
      uid: 'u1',
      clock: () => now,
    ).runDaily(started);
    expect(report.stoppedEarly, isTrue);
    expect(boards.myBoardsReads, 0);
    expect(boards.targetReads, 0);
  });

  test('B80 runAll started past the cutoff reads no boards', () async {
    final now = DateTime.utc(2030, 1, 1, 15);
    final boards = _CountingBoards(now);
    final raised = await BoardAlertRunner(
      boards: boards,
      alerts: _center(now),
      clock: () => now,
    ).runAll(started: now.subtract(const Duration(minutes: 8)));
    expect(raised, 0);
    expect(boards.myBoardsReads, 0);
  });

  test('B80 BoardCheckRunner stops before targets() when the clock passes '
      'the cutoff during the myBoards() read', () async {
    final start = DateTime.utc(2030, 1, 1, 15);
    var now = start;
    final boards = _JumpingBoards(
      start,
      () => now = start.add(const Duration(minutes: 8)),
    );
    final report = await BoardCheckRunner(
      boards: boards,
      source: FakeSourceRepository(),
      uid: 'u1',
      clock: () => now,
    ).runDaily(start);
    expect(boards.myBoardsReads, 1);
    expect(boards.targetReads, 0);
    expect(report.stoppedEarly, isTrue);
  });

  test('B80 a started board evaluation stops reading targets past the '
      'cutoff and alerts nothing for the rest', () async {
    final start = DateTime.utc(2030, 1, 1, 15);
    var now = start;
    final base = _data(20, checkedAt: start.subtract(const Duration(hours: 6)));
    final repo = _JumpingBoardsOn(base, () => now, () {
      now = start.add(const Duration(minutes: 8));
    });
    final notifications = FakeNotificationRepository();
    final center = _center(start, notifications);
    await BoardAlertRunner(
      boards: repo,
      alerts: center,
      clock: () => now,
    ).runAll(started: start);
    expect(repo.checkReads, 1);
    // The first target was already being evaluated, so it alerts; none of the
    // others do, and none is marked alerted.
    expect(notifications.shown, hasLength(1));
    final day = BoardCheck.dayKey(BoardCheck.dayOf(start));
    expect(await center.alreadyAlerted('board:b1:t0:$day'), isTrue);
    for (var i = 1; i < 20; i++) {
      expect(await center.alreadyAlerted('board:b1:t$i:$day'), isFalse);
    }
  });
}
