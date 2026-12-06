import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/board_alert_runner.dart';
import 'package:lookout/data/repositories/board_check_runner.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/domain/models/board.dart';
import 'package:lookout/domain/models/board_check.dart';
import 'package:lookout/domain/models/board_target.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/member.dart';
import 'package:lookout/domain/models/source_read.dart';

BoardTarget target(String id, {String board = 'b1', String? title}) =>
    BoardTarget(
      id: id,
      boardId: board,
      title: title ?? 'Show $id, Ctr',
      type: WatchType.tickets,
      sourceUrl: 'https://t.example/$id',
      sourceKind: SourceKind.jsonld,
      locator: const Locator(path: 'x'),
      condition: const Condition(kind: ConditionKind.onSale),
      createdAt: DateTime.utc(2026, 11, 1),
    );

/// A board repository whose chosen read never emits; [cancelled] counts the
/// source subscriptions that were cancelled.
class _HangBoards extends FakeBoardRepository {
  _HangBoards({required super.uid, super.data, super.clock, this.hang = ''});

  final String hang;
  int listened = 0;
  int cancelled = 0;

  Stream<T> _never<T>() {
    listened++;
    return StreamController<T>(onCancel: () => cancelled++).stream;
  }

  @override
  Stream<List<Board>> myBoards() =>
      hang == 'myBoards' ? _never() : super.myBoards();

  @override
  Stream<List<BoardCheck>> checks(
    String boardId,
    String targetId, {
    required DateTime since,
  }) => hang == 'checks'
      ? _never()
      : super.checks(boardId, targetId, since: since);
}

void main() {
  var now = DateTime.utc(2026, 11, 29, 15);
  late FakeBoardData data;
  late FakeBoardRepository me;
  late FakeSourceRepository source;
  late FakeSettingsRepository settings;
  late FakeNotificationRepository notifications;
  late AlertCenter center;

  Member member(String uid, {MemberRole role = MemberRole.member}) => Member(
    uid: uid,
    name: uid,
    role: role,
    code: 'K7P-29Q',
    joinedAt: DateTime.utc(2026, 11, 1),
  );

  BoardCheck check(String uid, String tid, DateTime at, {double? v = 60}) =>
      BoardCheck(
        id: BoardCheck.idFor(uid, at),
        targetId: tid,
        uid: uid,
        checkedAt: at,
        value: v,
        inStock: v != null,
      );

  BoardCheckRunner checkRunner({Duration? cutoff}) => BoardCheckRunner(
    boards: me,
    source: source,
    uid: 'me',
    clock: () => now,
    startCutoff: cutoff ?? const Duration(minutes: 7, seconds: 30),
  );

  BoardAlertRunner alertRunner() =>
      BoardAlertRunner(boards: me, alerts: center, clock: () => now);

  setUp(() {
    now = DateTime.utc(2026, 11, 29, 15);
    data = FakeBoardData(
      boards: [
        Board(
          id: 'b1',
          name: 'Concerts',
          ownerId: 'me',
          joinCode: 'K7P-29Q',
          createdAt: DateTime.utc(2026, 11, 1),
        ),
      ],
      members: {
        'b1': [member('me', role: MemberRole.owner), member('a'), member('b')],
      },
      targets: [target('t1'), target('t2'), target('t3')],
    );
    me = FakeBoardRepository(uid: 'me', data: data, clock: () => now);
    source = FakeSourceRepository();
    settings = FakeSettingsRepository(
      // Equal start and end: no quiet hours.
      settings: const AlertSettings(quietStartMinute: 0, quietEndMinute: 0),
    );
    notifications = FakeNotificationRepository();
    center = AlertCenter(
      ownerUid: 'u1',
      currentUid: () => 'u1',
      settings: settings,
      notifications: notifications,
      clock: () => now,
    );
  });

  group('BoardCheckRunner', () {
    test('checks each target the member has not checked today', () async {
      data.checks.add(check('me', 't2', now)); // already done today
      source.reads['https://t.example/t1'] = const ValueRead(value: 55);
      final report = await checkRunner().runDaily(now);
      expect(report.saved, 2);
      expect(report.skipped, 1);
      final mine = data.checks.where((c) => c.uid == 'me').toList();
      expect(mine, hasLength(3));
      expect(mine.firstWhere((c) => c.targetId == 't1').value, 55);
      // t2 was not read at all.
      expect(source.readWatches.map((w) => w.id), isNot(contains('t2')));
    });

    test('yesterday\'s check does not count: UTC day', () async {
      data.checks.add(check('me', 't1', DateTime.utc(2026, 11, 28, 23, 59)));
      final report = await checkRunner().runDaily(now);
      expect(report.saved, 3);
    });

    test('a second run on the same day saves nothing new', () async {
      await checkRunner().runDaily(now);
      final again = await checkRunner().runDaily(now);
      expect(again.saved, 0);
      expect(again.skipped, 3);
      expect(data.checks.where((c) => c.uid == 'me'), hasLength(3));
    });

    test('one failing target does not stop the others', () async {
      final bad = _ThrowingSource(source, 'https://t.example/t1');
      final report = await BoardCheckRunner(
        boards: me,
        source: bad,
        uid: 'me',
        clock: () => now,
      ).runDaily(now);
      expect(report.failed, 1);
      expect(report.saved, 2);
    });

    test('a lost value saves no check', () async {
      source.reads['https://t.example/t1'] = const ValueLost(
        SourceFailure.locatorMissed,
      );
      final report = await checkRunner().runDaily(now);
      expect(report.lost, 1);
      expect(data.checks.where((c) => c.targetId == 't1'), isEmpty);
    });

    test('no new check starts after the shared cutoff', () async {
      final started = now.subtract(const Duration(minutes: 8));
      final report = await checkRunner().runDaily(started);
      expect(report.stoppedEarly, isTrue);
      expect(report.saved, 0);
      expect(data.checks, isEmpty);
    });

    test('the target is read without any member\'s value', () async {
      data.checks.add(check('a', 't1', now, v: 49));
      await checkRunner().runDaily(now);
      expect(source.readWatches.every((w) => w.lastValue == null), isTrue);
    });
  });

  group('BoardAlertRunner', () {
    void twoMembers(String tid, DateTime at) {
      data.checks
        ..add(check('a', tid, at))
        ..add(check('b', tid, at.add(const Duration(hours: 1))));
    }

    test('alerts once per target-day across runs', () async {
      twoMembers('t1', DateTime.utc(2026, 11, 29, 9));
      final first = await alertRunner().runAll();
      final second = await alertRunner().runAll();
      expect(first, 1);
      expect(second, 0);
      expect(notifications.shown, hasLength(1));
      final n = notifications.shown.single;
      expect(n.title, 'Board: Concerts');
      expect(n.body, 'Show t1 on sale. Seen by 2 members.');
      expect(n.route, '/boards/b1');
      expect(settings.alerts.keys, contains('u.u1.board:b1:t1:2026-11-29'));
    });

    test('yesterday is alerted, two days ago never', () async {
      twoMembers('t1', DateTime.utc(2026, 11, 28, 9));
      twoMembers('t2', DateTime.utc(2026, 11, 27, 9));
      await alertRunner().runAll();
      expect(notifications.shown.map((n) => n.body), [
        'Show t1 on sale. Seen by 2 members.',
      ]);
    });

    test('repeat-after applies to the same target', () async {
      twoMembers('t1', DateTime.utc(2026, 11, 28, 9));
      await alertRunner().runAll(); // alerts day 28
      twoMembers('t1', DateTime.utc(2026, 11, 29, 9));
      data.checks.removeWhere(
        (c) => c.targetId == 't1' && c.checkedAt.day == 28,
      );
      await alertRunner().runAll(); // day 29 is a first day again
      expect(notifications.shown, hasLength(1)); // inside 3 days: held back
    });

    test('quiet hours defer the notice', () async {
      settings = FakeSettingsRepository(
        settings: const AlertSettings(
          quietStartMinute: 0,
          quietEndMinute: 23 * 60,
        ),
      );
      center = AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: settings,
        notifications: notifications,
        clock: () => DateTime.utc(2026, 11, 29, 15).toLocal(),
      );
      twoMembers('t1', DateTime.utc(2026, 11, 29, 9));
      await alertRunner().runAll();
      expect(notifications.shown, isEmpty);
      expect(notifications.scheduled, hasLength(1));
    });

    test('no board starts after the shared cutoff', () async {
      twoMembers('t1', DateTime.utc(2026, 11, 29, 9));
      final started = now.subtract(const Duration(minutes: 8));
      expect(await alertRunner().runAll(started: started), 0);
      expect(notifications.shown, isEmpty);
    });

    test('a member with no check of their own still gets the alert', () async {
      twoMembers('t1', DateTime.utc(2026, 11, 29, 9));
      expect(data.checks.where((c) => c.uid == 'me'), isEmpty);
      expect(await alertRunner().runAll(), 1);
    });
  });

  group('runner reads give up and cancel the source', () {
    test('checks() that never emits fails each target after 15 s', () {
      fakeAsync((async) {
        final hung = _HangBoards(
          uid: 'me',
          data: data,
          clock: () => now,
          hang: 'checks',
        );
        BoardCheckReport? report;
        BoardCheckRunner(
          boards: hung,
          source: source,
          uid: 'me',
          clock: () => now,
        ).runDaily(now).then((r) => report = r);
        async.elapse(const Duration(seconds: 14));
        expect(report, isNull);
        async.elapse(const Duration(seconds: 60));
        expect(report?.failed, 3);
        expect(hung.listened, 3);
        expect(hung.cancelled, 3);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('myBoards() that never emits ends the run empty and cancels', () {
      fakeAsync((async) {
        final hung = _HangBoards(
          uid: 'me',
          data: data,
          clock: () => now,
          hang: 'myBoards',
        );
        BoardCheckReport? report;
        BoardCheckRunner(
          boards: hung,
          source: source,
          uid: 'me',
          clock: () => now,
        ).runDaily(now).then((r) => report = r);
        async.elapse(const Duration(seconds: 16));
        expect(report?.saved, 0);
        expect(report?.failed, 0);
        expect(hung.cancelled, 1);
      });
    });

    test('the alert runner gives up on a silent myBoards() and cancels', () {
      fakeAsync((async) {
        final hung = _HangBoards(
          uid: 'me',
          data: data,
          clock: () => now,
          hang: 'myBoards',
        );
        var done = false;
        BoardAlertRunner(
          boards: hung,
          alerts: center,
          clock: () => now,
        ).runAll().then((_) => done = true);
        async.elapse(const Duration(seconds: 14));
        expect(done, isFalse);
        async.elapse(const Duration(seconds: 20));
        expect(done, isTrue);
        expect(hung.cancelled, 1);
      });
    });
  });
}

class _ThrowingSource extends FakeSourceRepository {
  _ThrowingSource(this.inner, this.url);

  final FakeSourceRepository inner;
  final String url;

  @override
  Future<SourceRead> read(watch) {
    if (watch.sourceUrl == url) throw StateError('boom');
    return inner.read(watch);
  }
}
