import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/data/repositories/watch_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch_draft.dart';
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
    watches = FakeWatchRepository(
      checks: checks,
      watches: data.watches,
      clock: () => now,
    );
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

  group('create and updateLocator (Confirm value)', () {
    const draft = WatchDraft(
      type: WatchType.price,
      title: 'Sony headphones',
      sourceUrl: 'https://shop.example/sony',
      condition: Condition(kind: ConditionKind.goodDeal),
    );

    test('create saves an active watch and its first check together', () async {
      final id = await watches.create(draft, FakeSourceRepository.sony.first);
      final w = (await watches.watchOne(id).first)!;
      expect(w.status, WatchStatus.active);
      expect(w.title, 'Sony headphones');
      expect(w.sourceKind, SourceKind.jsonld);
      expect(w.locator, FakeSourceRepository.sony.first.locator);
      expect(w.lastValue, 129.99);
      expect(w.createdAt, now);
      final saved = checks.all.where((c) => c.watchId == id).toList();
      expect(saved.single.value, 129.99);
      expect(saved.single.checkedAt, now);
      expect((await watches.watchAll().first).first.id, id);
    });

    test('two creates get different ids', () async {
      final a = await watches.create(draft, FakeSourceRepository.sony.first);
      final b = await watches.create(draft, FakeSourceRepository.sony.first);
      expect(a, isNot(b));
    });

    test('updateLocator makes Winter tires active with a new check', () async {
      const locator = Locator(path: 'jsonld/0/offers/price');
      final before = checks.all.length;
      await watches.updateLocator(
        SampleData.tiresId,
        SourceKind.jsonld,
        locator,
        value: 589.0,
        inStock: true,
      );
      final w = (await watches.watchOne(SampleData.tiresId).first)!;
      expect(w.status, WatchStatus.active);
      expect(w.sourceKind, SourceKind.jsonld);
      expect(w.locator, locator);
      expect(w.lastValue, 589.0);
      expect(w.lastCheckedAt, now);
      expect(checks.all.length, before + 1);
      expect(checks.all.last.value, 589.0);
    });

    test('updateLocator with a page candidate clears the old value', () async {
      // Winter tires had a price and a stock flag before.
      expect(
        (await watches.watchOne(SampleData.tiresId).first)!.lastValue,
        isNotNull,
      );
      await watches.updateLocator(
        SampleData.tiresId,
        SourceKind.locator,
        const Locator(path: 'html>body>p'),
      );
      final w = (await watches.watchOne(SampleData.tiresId).first)!;
      expect(w.lastValue, isNull);
      expect(w.lastInStock, isNull);
      expect(checks.all.last.value, isNull);
      expect(checks.all.last.inStock, isNull);
    });

    test('failures throw WatchRepositoryException', () async {
      watches.failing = true;
      await expectLater(
        watches.create(draft, FakeSourceRepository.sony.first),
        throwsA(isA<WatchRepositoryException>()),
      );
      await expectLater(
        watches.updateLocator(
          SampleData.tiresId,
          SourceKind.jsonld,
          const Locator(path: 'x'),
        ),
        throwsA(isA<WatchRepositoryException>()),
      );
    });
  });

  group('malformed section hash is rejected before writing', () {
    const page = WatchDraft(
      type: WatchType.page,
      title: 'Announcements',
      sourceUrl: 'https://example.com/a',
      condition: Condition(kind: ConditionKind.pageChange),
    );
    Candidate withHash(String h) => Candidate(
      number: 1,
      value: null,
      currency: 'CAD',
      sourceKind: SourceKind.locator,
      locator: const Locator(path: 'section/main'),
      context: '',
      sectionHash: h,
    );

    for (final bad in ['xyz', 'AB' * 32, 'ab' * 31, '${'ab' * 32}0']) {
      test('create rejects "${bad.length} chars"', () async {
        final before = (await watches.watchAll().first).length;
        await expectLater(
          watches.create(page, withHash(bad)),
          throwsArgumentError,
        );
        expect((await watches.watchAll().first).length, before);
      });

      test('updateLocator rejects "${bad.length} chars"', () async {
        final id = (await watches.watchAll().first).first.id;
        final n =
            (await checks.forWatch(id, since: DateTime(2000)).first).length;
        await expectLater(
          watches.updateLocator(
            id,
            SourceKind.locator,
            const Locator(path: 'section/main'),
            hash: bad,
          ),
          throwsArgumentError,
        );
        expect(
          (await checks.forWatch(id, since: DateTime(2000)).first).length,
          n,
        );
      });
    }
  });
}
