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

class _FailingStatusWatches extends FakeWatchRepository {
  _FailingStatusWatches({required super.checks, super.watches});

  @override
  Future<void> setStatus(String id, WatchStatus status) =>
      throw StateError('offline');
}

/// Every read loses the value; [onRead] runs while the page is "loading".
class _LostSource implements SourceRepository {
  Future<void> Function(String id)? onRead;

  @override
  Future<SourceRead> read(Watch watch) async {
    await onRead?.call(watch.id);
    return const ValueLost(SourceFailure.locatorMissed);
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
  late FakeWatchRepository watches;
  late _LostSource source;
  late FakeNotificationRepository notes;

  WatchCheckRunner build(List<Watch> list) {
    final checks = FakeCheckRepository();
    watches = FakeWatchRepository(checks: checks, watches: list);
    source = _LostSource();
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

  // BUG: B31. The B29 fix re-reads the watch only in _saved. _lost still
  // uses the status from before the page read, so a watch paused while its
  // own page is being read is flipped from paused to needsAttention and a
  // needs-attention notice is shown for a paused watch.
  test(
    'B31 a watch paused during its own read stays paused on a lost value',
    () async {
      final r = build([w('a')]);
      source.onRead = (id) => watches.setStatus(id, WatchStatus.paused);
      await r.runDaily();
      final a = (await watches.watchOne('a').first)!;
      expect(a.status, WatchStatus.paused);
      expect(notes.shown, isEmpty);
    },
  );

  // BUG: B31 (delete). A watch deleted during its own read still gets a
  // needs-attention notice whose tap opens /watches/<deleted id>.
  test('B31 a watch deleted during its own read sends no notice', () async {
    final r = build([w('a')]);
    source.onRead = (id) => watches.delete(id);
    await r.runDaily();
    expect(notes.shown, isEmpty);
  });

  test('no needs-attention notice when setStatus fails', () async {
    final checks = FakeCheckRepository();
    final failing = _FailingStatusWatches(checks: checks, watches: [w('a')]);
    final n = FakeNotificationRepository();
    final r = WatchCheckRunner(
      watches: failing,
      checks: checks,
      source: _LostSource(),
      alerts: AlertCenter(
        ownerUid: 'u1',
        currentUid: () => 'u1',
        settings: FakeSettingsRepository(),
        notifications: n,
        clock: () => now,
      ),
      clock: () => now,
    );
    await r.runDaily();
    expect(n.shown, isEmpty);
  });
}
