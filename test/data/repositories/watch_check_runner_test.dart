import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/watch_check_runner.dart';
import 'package:lookout/data/services/page_memory_service.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

class _Source implements SourceRepository {
  final reads = <String, SourceRead>{};
  final throwFor = <String>{};
  final readIds = <String>[];
  void Function()? onRead;

  @override
  Future<SourceRead> read(Watch watch) async {
    readIds.add(watch.id);
    onRead?.call();
    if (throwFor.contains(watch.id)) throw StateError('boom');
    return reads[watch.id] ?? ValueRead(value: watch.lastValue);
  }

  @override
  Future<SourceResult> candidates(String url, WatchType type) =>
      throw UnimplementedError();
}

Watch w(
  String id, {
  String title = 'Item',
  WatchStatus status = WatchStatus.active,
  Condition condition = const Condition(
    kind: ConditionKind.belowTarget,
    threshold: 100,
  ),
  WatchType type = WatchType.price,
  DateTime? last,
  double? value,
}) => Watch(
  id: id,
  type: type,
  title: title,
  sourceUrl: 'https://example.com/$id',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: condition,
  status: status,
  createdAt: DateTime.utc(2026, 1, 1),
  lastCheckedAt: last,
  lastValue: value,
);

class _HangSource implements SourceRepository {
  @override
  Future<SourceRead> read(Watch watch) => Completer<SourceRead>().future;

  @override
  Future<SourceResult> candidates(String url, WatchType type) =>
      throw UnimplementedError();
}

/// A watch repository whose reads never emit; [cancelled] counts cancelled
/// source subscriptions.
class _HangWatches extends FakeWatchRepository {
  _HangWatches({required super.checks});
  int cancelled = 0;

  Stream<T> _never<T>() =>
      StreamController<T>(onCancel: () => cancelled++).stream;

  @override
  Stream<List<Watch>> watchAll() => _never();

  @override
  Stream<Watch?> watchOne(String id) => _never();
}

class _PruneHangsSettings extends FakeSettingsRepository {
  @override
  Future<void> pruneAlertKeys(DateTime before) => Completer<void>().future;
}

class _PruneThrowsSettings extends FakeSettingsRepository {
  @override
  Future<void> pruneAlertKeys(DateTime before) =>
      throw StateError('prefs unavailable');
}

void main() {
  // 15:00 UTC = 11:30 in St. John's; make the clock local-agnostic by using
  // a noon UTC time and default quiet hours only in the dedicated test.
  var now = DateTime.utc(2026, 11, 29, 17, 0);
  late FakeCheckRepository checks;
  late FakeWatchRepository watches;
  late _Source source;
  late FakeNotificationRepository notes;
  late FakeSettingsRepository settings;

  WatchCheckRunner build([
    List<Watch> list = const [],
    PageMemoryService? memory,
  ]) {
    checks = FakeCheckRepository();
    watches = FakeWatchRepository(checks: checks, watches: list);
    source = _Source();
    notes = FakeNotificationRepository();
    settings = FakeSettingsRepository();
    return WatchCheckRunner(
      watches: watches,
      checks: checks,
      source: source,
      alerts: AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: settings,
        notifications: notes,
        clock: () => now,
      ),
      clock: () => now,
      pageMemory: memory,
    );
  }

  setUp(() => now = DateTime.utc(2026, 11, 29, 17, 0));

  test('a failing alert-key prune does not skip the checks', () async {
    // build() sets up the shared fakes; the runner under test uses its own
    // AlertCenter whose settings throw on prune.
    build([w('due', last: now.subtract(const Duration(hours: 20)))]);
    final throwing = WatchCheckRunner(
      watches: watches,
      checks: checks,
      source: source,
      alerts: AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: _PruneThrowsSettings(),
        notifications: notes,
        clock: () => now,
      ),
      clock: () => now,
    );
    final report = await throwing.runDaily();
    expect(source.readIds, ['due']);
    expect(report.saved, 1);
    expect(report.pruneFailed, isTrue);
  });

  test('a hanging alert-key prune is cut off and the checks still run', () {
    fakeAsync((async) {
      build([w('due', last: now.subtract(const Duration(hours: 20)))]);
      final hanging = WatchCheckRunner(
        watches: watches,
        checks: checks,
        source: source,
        alerts: AlertCenter(
          ownerUid: 'u1',
          currentUid: () => 'u1',
          settings: _PruneHangsSettings(),
          notifications: notes,
          clock: () => now,
        ),
        clock: () => now,
      );
      RunReport? report;
      hanging.runDaily().then((r) => report = r);
      async.elapse(const Duration(seconds: 30));
      expect(report, isNotNull);
      expect(source.readIds, ['due']);
      expect(report!.saved, 1);
      expect(report!.pruneFailed, isTrue);
    });
  });

  test('a normal prune leaves pruneFailed false', () async {
    final r = build([w('due', last: now.subtract(const Duration(hours: 20)))]);
    final report = await r.runDaily();
    expect(report.saved, 1);
    expect(report.pruneFailed, isFalse);
  });

  test('skips paused and recently checked watches', () async {
    final r = build([
      w('p', status: WatchStatus.paused),
      w('recent', last: now.subtract(const Duration(hours: 19, minutes: 59))),
      w('due', last: now.subtract(const Duration(hours: 20))),
    ]);
    final report = await r.runDaily();
    expect(source.readIds, ['due']);
    expect(report.saved, 1);
    expect(report.skipped, 2);
  });

  test('a read saves one check, updates the watch and alerts', () async {
    final r = build([w('a', title: 'Sony, black')]);
    source.reads['a'] = const ValueRead(value: 90);
    await r.runDaily();
    expect(checks.all.single.value, 90);
    final saved = (await watches.watchOne('a').first)!;
    expect(saved.lastValue, 90);
    expect(saved.lastCheckedAt, now);
    expect(notes.shown.single.title, 'Sony: \$90');
    expect(notes.shown.single.route, '/watches/a');
  });

  test('page fingerprints are saved only with a saved check', () async {
    final memory = MemoryPageMemoryService();
    final r = build([w('a', title: 'Mac mini')], memory);
    source.reads['a'] = const ValueRead(
      hash: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      fingerprints: {'0123456789abcdef'},
    );
    await r.runDaily();
    expect(checks.all, hasLength(1));
    expect(memory.saved['a'], {'0123456789abcdef'});
    // A second run the same day saves no check, so the prints stay.
    source.reads['a'] = const ValueRead(
      hash: 'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc',
      fingerprints: {'fedcba9876543210'},
    );
    await r.runDaily();
    expect(checks.all, hasLength(1));
    expect(memory.saved['a'], {'0123456789abcdef'});
  });

  test('two runs within 20 h add no second check', () async {
    final r = build([w('a')]);
    await r.runDaily();
    now = now.add(const Duration(hours: 5));
    await r.runDaily();
    expect(checks.all.length, 1);
    expect(source.readIds.length, 1);
  });

  test('an existing check of the same UTC day is never doubled', () async {
    now = DateTime.utc(2026, 11, 29, 20, 30);
    final r = build([w('a', last: DateTime.utc(2026, 11, 28, 20))]);
    await checks.add(
      Check(
        id: 'a_2026-11-29',
        watchId: 'a',
        checkedAt: DateTime.utc(2026, 11, 29, 0, 30),
        value: 80,
      ),
    );
    final report = await r.runDaily();
    expect(checks.all.length, 1);
    expect(report.skipped, 1);
  });

  test('needs attention watch read again becomes active', () async {
    final r = build([w('a', status: WatchStatus.needsAttention)]);
    source.reads['a'] = const ValueRead(value: 150);
    await r.runDaily();
    expect((await watches.watchOne('a').first)!.status, WatchStatus.active);
  });

  test('lost value: needs attention, one notice, then no repeat', () async {
    final r = build([w('a', title: 'Winter tires 205/55R16, set')]);
    source.reads['a'] = const ValueLost(SourceFailure.locatorMissed);
    final report = await r.runDaily();
    expect(report.lost, 1);
    expect(
      (await watches.watchOne('a').first)!.status,
      WatchStatus.needsAttention,
    );
    expect(notes.shown.single.title, 'Winter tires 205/55R16: needs attention');
    expect(notes.shown.single.body, 'Open Lookout to fix this watch.');
    expect(checks.all, isEmpty);
    now = now.add(const Duration(days: 1));
    await r.runDaily();
    expect(notes.shown.length, 1);
  });

  test('transient failure changes nothing and sends nothing', () async {
    final r = build([w('a')]);
    source.reads['a'] = const ValueLost(SourceFailure.timeout);
    final report = await r.runDaily();
    expect(report.failed, 1);
    expect((await watches.watchOne('a').first)!.status, WatchStatus.active);
    expect(notes.shown, isEmpty);
  });

  test('one failing watch does not stop the others', () async {
    final r = build([w('a'), w('b')]);
    source.throwFor.add('a');
    final report = await r.runDaily();
    expect(report.failed, 1);
    expect(report.saved, 1);
  });

  test(
    'the cutoff leaves room for a last slow watch (under 9 minutes)',
    () async {
      final r = build([w('a'), w('b'), w('c')]);
      source.onRead = () => now = now.add(const Duration(seconds: 228));
      final report = await r.runDaily();
      expect(source.readIds.length, 2); // third would start at 7.6 minutes
      expect(report.stoppedEarly, isTrue);
    },
  );

  test(
    'a read that outlives the watch deadline saves and sends nothing',
    () async {
      final r = build([w('a')]);
      source.onRead = () => now = now.add(const Duration(minutes: 2));
      final report = await r.runDaily();
      expect(report.failed, 1);
      expect(checks.all, isEmpty);
      expect(notes.shown, isEmpty);
    },
  );

  test('a watch that hangs is failed by the per-watch timeout', () async {
    final checks = FakeCheckRepository();
    final hang = _HangSource();
    final r = WatchCheckRunner(
      watches: FakeWatchRepository(checks: checks, watches: [w('a')]),
      checks: checks,
      source: hang,
      alerts: AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: FakeSettingsRepository(),
        notifications: FakeNotificationRepository(),
        clock: () => now,
      ),
      clock: () => now,
      watchTimeout: const Duration(milliseconds: 50),
    );
    final report = await r.runDaily();
    expect(report.failed, 1);
  });

  test('stops starting new checks after 7.5 minutes', () async {
    final r = build([w('a'), w('b'), w('c')]);
    source.onRead = () => now = now.add(const Duration(minutes: 5));
    final report = await r.runDaily();
    expect(source.readIds.length, 2);
    expect(report.stoppedEarly, isTrue);
  });

  test('Check now ignores the 20 h rule and reports the outcome', () async {
    final r = build([w('a', last: now)]);
    final outcome = await r.checkNow('a');
    expect(outcome, isA<CheckSaved>());
    expect(await r.checkNow('nope'), isA<CheckSkipped>());
    source.reads['a'] = const ValueLost(SourceFailure.timeout);
    expect(await r.checkNow('a'), isA<CheckFailed>());
  });

  test('Check now twice saves two checks', () async {
    final r = build([w('a')]);
    await r.checkNow('a');
    now = now.add(const Duration(seconds: 1));
    await r.checkNow('a');
    expect(checks.all.length, 2);
  });

  test('page watch: a changed hash alerts and sets the change time', () async {
    final r = build([
      w(
        'p',
        type: WatchType.page,
        condition: const Condition(kind: ConditionKind.pageChange),
      ),
    ]);
    await checks.add(
      Check(
        id: 'p_old',
        watchId: 'p',
        checkedAt: now.subtract(const Duration(days: 2)),
        hash: 'a' * 64,
      ),
    );
    source.reads['p'] = ValueRead(hash: 'b' * 64);
    await r.runDaily();
    expect(notes.shown.single.body, 'The page you watch has changed');
    expect((await watches.watchOne('p').first)!.lastChangedAt, now);
  });

  group('AlertCenter', () {
    test('repeat window suppresses, then allows after R days', () async {
      final r = build([w('a')]);
      source.reads['a'] = const ValueRead(value: 90);
      await r.runDaily();
      now = now.add(const Duration(days: 1, hours: 1));
      await r.runDaily();
      expect(notes.shown.length, 1);
      now = now.add(const Duration(days: 2));
      await r.runDaily();
      expect(notes.shown.length, 2);
    });

    test('quiet hours hold the alert until 8 a.m.', () async {
      final r = build([w('a')]);
      // Quiet hours cover the whole day so the test is timezone-proof.
      await settings.saveAlertSettings(
        (await settings.alertSettings()).copyWith(
          quietStartMinute: 0,
          quietEndMinute: 1439,
        ),
      );
      source.reads['a'] = const ValueRead(value: 90);
      await r.runDaily();
      expect(notes.shown, isEmpty);
      expect(notes.scheduled.single.atUtc.isAfter(now), isTrue);
      expect(settings.alerts.containsKey('u.u1.watch:a'), isTrue);
    });

    test('notifications off: nothing shown, nothing marked', () async {
      final r = build([w('a')]);
      notes.isEnabled = false;
      source.reads['a'] = const ValueRead(value: 90);
      await r.runDaily();
      expect(notes.shown, isEmpty);
      expect(settings.alerts, isEmpty);
    });
  });

  group('a repository that never emits', () {
    WatchCheckRunner hungRunner(_HangWatches hung) {
      final c = FakeCheckRepository();
      return WatchCheckRunner(
        watches: hung,
        checks: c,
        source: _Source(),
        alerts: AlertCenter(
          ownerUid: 'u1',
          currentUid: () => 'u1',
          settings: FakeSettingsRepository(),
          notifications: FakeNotificationRepository(),
          clock: () => now,
        ),
        clock: () => now,
      );
    }

    test('runDaily gives up after 15 s with an empty report', () {
      fakeAsync((async) {
        final hung = _HangWatches(checks: FakeCheckRepository());
        RunReport? report;
        hungRunner(hung).runDaily().then((r) => report = r);
        async.elapse(const Duration(seconds: 14));
        expect(report, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(report?.saved, 0);
        expect(report?.failed, 0);
        expect(hung.cancelled, 1);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('checkNow fails with a network error after 15 s and cancels', () {
      fakeAsync((async) {
        final hung = _HangWatches(checks: FakeCheckRepository());
        CheckOutcome? outcome;
        hungRunner(hung).checkNow('a').then((o) => outcome = o);
        async.elapse(const Duration(seconds: 14));
        expect(outcome, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(outcome, isA<CheckFailed>());
        expect(hung.cancelled, 1);
      });
    });
  });
}
