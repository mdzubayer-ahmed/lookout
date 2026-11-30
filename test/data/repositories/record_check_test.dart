import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/enums.dart';

void main() {
  final now = DateTime(2026, 11, 29, 12);
  late FakeCheckRepository checks;
  late FakeWatchRepository watches;

  setUp(() {
    final data = SampleData(now);
    checks = FakeCheckRepository(checks: data.checks);
    watches = FakeWatchRepository(
      checks: checks,
      watches: data.watches,
      clock: () => now,
    );
  });

  test('adding the same check id twice keeps one check', () async {
    final c = Check(id: 'x_1', watchId: 'sony', checkedAt: now, value: 100);
    final before = checks.all.length;
    await checks.add(c);
    await checks.add(c);
    expect(checks.all.length, before + 1);
  });

  test(
    'recordCheck updates the watch and reactivates Needs attention',
    () async {
      final at = now.add(const Duration(hours: 1));
      await watches.recordCheck(
        SampleData.tiresId,
        Check(id: 't', watchId: SampleData.tiresId, checkedAt: at, value: 400),
      );
      final w = (await watches.watchOne(SampleData.tiresId).first)!;
      expect(w.status, WatchStatus.active);
      expect(w.lastValue, 400);
      expect(w.lastCheckedAt, at);
    },
  );

  test('recordCheck keeps a paused watch paused and sets changedAt', () async {
    await watches.setStatus(SampleData.munId, WatchStatus.paused);
    await watches.recordCheck(
      SampleData.munId,
      Check(id: 'm', watchId: SampleData.munId, checkedAt: now, hash: 'h'),
      changedAt: now,
    );
    final w = (await watches.watchOne(SampleData.munId).first)!;
    expect(w.status, WatchStatus.paused);
    expect(w.lastChangedAt, now);
  });
}
