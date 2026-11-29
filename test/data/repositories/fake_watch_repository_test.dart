import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/data/repositories/watch_repository.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/price_stats.dart';

void main() {
  final now = DateTime(2026, 11, 29, 12, 0);
  final windowStart = now.subtract(const Duration(days: 60));
  late FakeCheckRepository checks;
  late FakeWatchRepository watches;

  setUp(() {
    final data = SampleData(now);
    checks = FakeCheckRepository(checks: data.checks);
    watches = FakeWatchRepository(checks: checks, watches: data.watches);
  });

  int wholeDays(DateTime earlier) => now.difference(earlier).inHours ~/ 24;

  group('sample data matches SPEC section 6', () {
    test('four wireframe watches, newest first', () async {
      final all = await watches.watchAll().first;
      expect(all.map((w) => w.title), [
        'Sony WH-1000XM5',
        'Jazz night tickets',
        'MUN exam schedule page',
        'Winter tires 205/55R16',
      ]);
      expect(all.last.status, WatchStatus.needsAttention);
    });

    test(
      'Sony: 46 window checks, median 169, first check 61 days ago',
      () async {
        final window = await checks
            .forWatch(SampleData.sonyId, since: windowStart)
            .first;
        expect(window, hasLength(46));
        expect(await checks.count(SampleData.sonyId, since: windowStart), 46);
        expect(medianOf(window.map((c) => c.value!)), 169.00);

        final everything = await checks
            .forWatch(SampleData.sonyId, since: DateTime(2000))
            .first;
        expect(wholeDays(everything.first.checkedAt), 61);

        final latest = window.last;
        expect(latest.value, 129.99);
        expect((latest.checkedAt.hour, latest.checkedAt.minute), (8, 12));
        final below = window.where((c) => c.value! < 129.99).toList();
        expect(below, hasLength(1));
        expect(below.single.value, 127.99);
        expect(wholeDays(below.single.checkedAt), 41);
      },
    );
  });

  test('setStatus and update emit the changed watch', () async {
    await watches.setStatus(SampleData.sonyId, WatchStatus.paused);
    await watches.update(
      SampleData.sonyId,
      title: 'Headphones',
      condition: const Condition(kind: ConditionKind.goodDeal),
    );
    final sony = await watches.watchOne(SampleData.sonyId).first;
    expect(sony!.status, WatchStatus.paused);
    expect(sony.title, 'Headphones');
    expect(sony.condition.kind, ConditionKind.goodDeal);
  });

  test('delete removes the checks and then the watch', () async {
    await watches.delete(SampleData.sonyId);
    expect(await watches.watchOne(SampleData.sonyId).first, isNull);
    expect(checks.all.where((c) => c.watchId == SampleData.sonyId), isEmpty);
    expect(checks.all, isNotEmpty);
  });

  test('a failing repository reports errors', () async {
    watches.failing = true;
    expect(watches.watchAll().first, throwsA(isA<WatchRepositoryException>()));
    expect(
      watches.setStatus(SampleData.sonyId, WatchStatus.paused),
      throwsA(isA<WatchRepositoryException>()),
    );
  });
}
