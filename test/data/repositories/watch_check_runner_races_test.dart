import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/watch_check_runner.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';

class _Source implements SourceRepository {
  final reads = <String, SourceRead>{};
  final readIds = <String>[];
  Future<void> Function(String id)? onRead;

  @override
  Future<SourceRead> read(Watch watch) async {
    readIds.add(watch.id);
    await onRead?.call(watch.id);
    return reads[watch.id] ?? const ValueRead(value: 120);
  }

  @override
  Future<SourceResult> candidates(String url, WatchType type) =>
      throw UnimplementedError();
}

final now = DateTime.utc(2026, 11, 29, 17);

Watch w(String id) => Watch(
  id: id,
  type: WatchType.price,
  title: 'Item $id',
  sourceUrl: 'https://example.com/$id',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: const Condition(kind: ConditionKind.goodDeal),
  status: WatchStatus.active,
  createdAt: DateTime.utc(2026, 1, 1),
  lastCheckedAt: DateTime.utc(2026, 11, 28, 12),
  lastValue: 120,
);

void main() {
  late FakeCheckRepository checks;
  late FakeWatchRepository watches;
  late _Source source;
  late FakeNotificationRepository notes;

  WatchCheckRunner build(List<Watch> list) {
    checks = FakeCheckRepository();
    watches = FakeWatchRepository(checks: checks, watches: list);
    source = _Source();
    notes = FakeNotificationRepository();
    return WatchCheckRunner(
      watches: watches,
      checks: checks,
      source: source,
      alerts: AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: FakeSettingsRepository(),
        notifications: notes,
        clock: () => now,
      ),
      clock: () => now,
    );
  }

  // BUG: B29. runDaily reads watchAll() once at the start and uses that stale
  // snapshot. A watch the user pauses while the run is busy with an earlier
  // watch is still read, and a lost value overwrites "paused" with
  // needsAttention and sends a needs-attention notice for a paused watch.
  test(
    'B29 a watch paused during the run is not checked or un-paused',
    () async {
      final r = build([w('a'), w('b')]);
      source.reads['b'] = const ValueLost(SourceFailure.locatorMissed);
      source.onRead = (id) async {
        if (id == 'a') await watches.setStatus('b', WatchStatus.paused);
      };
      await r.runDaily();
      final b = (await watches.watchOne('b').first)!;
      expect(source.readIds, ['a']);
      expect(b.status, WatchStatus.paused);
      expect(notes.shown, isEmpty);
    },
  );

  // BUG: B30. A watch deleted while its page is being read: _saved adds the
  // check first, then recordCheck throws on the missing watch. The check is
  // left behind with no watch (orphan; a Firestore doc under a deleted watch
  // after T12).
  test('B30 a watch deleted mid-read leaves no orphan check', () async {
    final r = build([w('a')]);
    source.onRead = (id) => watches.delete(id);
    await r.runDaily();
    expect(checks.all.where((c) => c.watchId == 'a'), isEmpty);
  });

  test('the longest-unchecked watch is read first', () async {
    final a = w('a').copyWith(lastCheckedAt: DateTime.utc(2026, 11, 28));
    final b = w('b').copyWith(lastCheckedAt: DateTime.utc(2026, 11, 20));
    final r = build([a, b]);
    await r.runDaily();
    expect(source.readIds, ['b', 'a']);
  });
}
