import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/board_alert_runner.dart';
import 'package:lookout/data/repositories/board_check_runner.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/domain/models/board.dart';
import 'package:lookout/domain/models/board_check.dart';
import 'package:lookout/domain/models/board_target.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/member.dart';
import 'package:lookout/domain/notice_text.dart';

BoardTarget _target(String id, String board) => BoardTarget(
  id: id,
  boardId: board,
  title: 'Show $id, Ctr',
  type: WatchType.tickets,
  sourceUrl: 'https://t.example/$id',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: const Condition(kind: ConditionKind.onSale),
  createdAt: DateTime.utc(2026, 11, 1),
);

Member _member(String uid, {MemberRole role = MemberRole.member}) => Member(
  uid: uid,
  name: uid,
  role: role,
  code: 'K7P-29Q',
  joinedAt: DateTime.utc(2026, 11, 1),
);

Board _board(String id, String owner) => Board(
  id: id,
  name: 'Board $id',
  ownerId: owner,
  joinCode: 'K7P-29Q',
  createdAt: DateTime.utc(2026, 11, 1),
);

/// The targets query of [badBoard] fails, as a Firestore query does with
/// permission-denied right after the member left or was removed.
class _OneBadBoard extends FakeBoardRepository {
  _OneBadBoard({
    required super.uid,
    required super.data,
    required super.clock,
    required this.badBoard,
  });

  final String badBoard;

  @override
  Stream<List<BoardTarget>> targets(String boardId) => boardId == badBoard
      ? Stream.error(StateError('permission-denied'))
      : super.targets(boardId);
}

void main() {
  final now = DateTime.utc(2026, 11, 29, 15);

  // BUG: B40 - BoardCheckRunner loads every board's targets inside one
  // try/catch before checking anything; one board whose targets query fails
  // (left/removed mid-run, or a 15 s timeout) returns an empty report and no
  // target of any other board is checked.
  test('B40 one board with a failing targets query does not stop the other '
      'boards', () async {
    final data = FakeBoardData(
      boards: [_board('good', 'me'), _board('bad', 'x')],
      members: {
        'good': [_member('me', role: MemberRole.owner)],
        'bad': [_member('x', role: MemberRole.owner), _member('me')],
      },
      targets: [_target('t1', 'good'), _target('t2', 'bad')],
    );
    final repo = _OneBadBoard(
      uid: 'me',
      data: data,
      clock: () => now,
      badBoard: 'bad',
    );
    final report = await BoardCheckRunner(
      boards: repo,
      source: FakeSourceRepository(),
      uid: 'me',
      clock: () => now,
    ).runDaily(now);
    expect(report.saved, 1);
    expect(data.checks.where((c) => c.targetId == 't1'), hasLength(1));
  });

  // BUG: B41 - BoardAlertRunner.evaluateBoard reads the dedupe key, then
  // AlertCenter.deliver shows the notice and only afterwards marks the key.
  // Two evaluations that overlap (Board details opening while the daily run
  // evaluates the same board) both pass the check and show the same
  // target-day alert twice.
  test(
    'B41 overlapping evaluations of one board alert a target-day once',
    () async {
      final data = FakeBoardData(
        boards: [_board('b1', 'me')],
        members: {
          'b1': [
            _member('me', role: MemberRole.owner),
            _member('a'),
            _member('b'),
          ],
        },
        targets: [_target('t1', 'b1')],
        checks: [
          for (final u in ['a', 'b'])
            BoardCheck(
              id: BoardCheck.idFor(u, DateTime.utc(2026, 11, 29, 9)),
              targetId: 't1',
              uid: u,
              checkedAt: DateTime.utc(2026, 11, 29, 9),
              value: 60,
              inStock: true,
            ),
        ],
      );
      final repo = FakeBoardRepository(uid: 'me', data: data, clock: () => now);
      final notifications = FakeNotificationRepository();
      final center = AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: FakeSettingsRepository(
          settings: const AlertSettings(quietStartMinute: 0, quietEndMinute: 0),
        ),
        notifications: notifications,
        clock: () => now,
      );
      final runner = BoardAlertRunner(
        boards: repo,
        alerts: center,
        clock: () => now,
      );
      await Future.wait([
        runner.evaluateBoard('b1'),
        runner.evaluateBoard('b1'),
      ]);
      expect(notifications.shown, hasLength(1));
    },
  );

  // BUG: B42 - NoticeText.clean says line breaks become single spaces, but
  // U+2028 LINE SEPARATOR and U+2029 PARAGRAPH SEPARATOR pass through, so a
  // target or board name from Firestore can break a notification title onto
  // a second line.
  test('B42 Unicode line and paragraph separators become spaces', () {
    expect(NoticeText.clean('Jazz night Ctr'), 'Jazz night Ctr');
  });

  // BUG: B43 - boardDailyRunProvider calls BoardAlertRunner.runAll() without
  // `started`, so the new alert-runner start cutoff never applies in the
  // daily run: board alerts are still evaluated after the 7.5-minute cutoff.
  test(
    'B43 the daily run evaluates no board alerts after the start cutoff',
    () async {
      final data = FakeBoardData(
        boards: [_board('b1', 'me')],
        members: {
          'b1': [
            _member('me', role: MemberRole.owner),
            _member('a'),
            _member('b'),
          ],
        },
        targets: [_target('t1', 'b1')],
        checks: [
          for (final u in ['a', 'b'])
            BoardCheck(
              id: BoardCheck.idFor(u, DateTime.utc(2026, 11, 29, 9)),
              targetId: 't1',
              uid: u,
              checkedAt: DateTime.utc(2026, 11, 29, 9),
              value: 60,
              inStock: true,
            ),
        ],
      );
      final notifications = FakeNotificationRepository();
      final container = ProviderContainer(
        overrides: [
          currentUidProvider.overrideWithValue('me'),
          clockProvider.overrideWithValue(() => now),
          boardRepositoryProvider.overrideWithValue(
            FakeBoardRepository(uid: 'me', data: data, clock: () => now),
          ),
          runnerSourceProvider.overrideWithValue(FakeSourceRepository()),
          alertCenterProvider.overrideWithValue(
            AlertCenter(
              ownerUid: 'u1',
              currentUid: () => 'u1',
              settings: FakeSettingsRepository(
                settings: const AlertSettings(
                  quietStartMinute: 0,
                  quietEndMinute: 0,
                ),
              ),
              notifications: notifications,
              clock: () => now,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(boardDailyRunProvider)(
        now.subtract(const Duration(minutes: 9)),
      );
      expect(notifications.shown, isEmpty);
      expect(notifications.scheduled, isEmpty);
    },
  );
}
