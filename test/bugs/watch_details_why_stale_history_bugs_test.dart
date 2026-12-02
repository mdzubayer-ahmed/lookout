import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/ui/core/check_providers.dart';
import 'package:lookout/ui/watch_details/view_models/watch_details_view_model.dart';

import '../helpers/watch_fakes.dart' show testNow;

const _id = 'w-headphones';

void main() {
  // BUG: B71. Watch details reads the checks older than the 60-day window
  // only once, when the screen opens (watchChecksProvider,
  // lib/ui/core/check_providers.dart:18-24): dealScoreInputs is bounded by
  // the latest value at that moment. When a new, lower check arrives while
  // the screen is open (Check now, or the daily run), the open screen still
  // uses that old pre-window set, misses the newest pre-window check below
  // the new value, and the "Why" line states a wrong D. Here the price falls
  // from $100 to $90; the last lower price was $80, 70 days ago, so the
  // notification says "Lowest in 70 days" and reopening the screen says
  // "lowest price in 70 days", but the open screen says "lowest price in
  // 100 days" (days since the first check). Expected: the open screen shows
  // the same reason as a fresh open and the alert (SPEC 4.3 D).
  test('B71 an open Watch details keeps D right after a new low', () async {
    final now = testNow;
    DateTime ago(int days) => now.subtract(Duration(days: days));
    Check check(String id, int daysAgo, double value) => Check(
      id: id,
      watchId: _id,
      checkedAt: ago(daysAgo),
      value: value,
      inStock: true,
    );
    final history = [
      check('c100', 100, 200), // the first check
      check('c70', 70, 80), // the last price below $90, before the window
      check('c65', 65, 95), // the last price below $100, before the window
      for (var d = 50; d >= 5; d -= 5) check('c$d', d, 120),
      check('c1', 1, 100), // latest when the screen opens
    ];
    final checks = FakeCheckRepository(checks: history);
    final watches = FakeWatchRepository(
      checks: checks,
      clock: () => now,
      watches: [
        Watch(
          id: _id,
          type: WatchType.price,
          title: 'Headphones',
          sourceUrl: 'https://shop.example.ca/headphones',
          sourceKind: SourceKind.jsonld,
          locator: const Locator(path: 'jsonld/Product/offers/price'),
          condition: const Condition(kind: ConditionKind.goodDeal),
          status: WatchStatus.active,
          createdAt: ago(100),
          lastCheckedAt: ago(1),
          lastValue: 100,
          lastInStock: true,
        ),
      ],
    );
    final overrides = [
      authRepositoryProvider.overrideWithValue(
        FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
      ),
      clockProvider.overrideWithValue(() => now),
      watchRepositoryProvider.overrideWithValue(watches),
      checkRepositoryProvider.overrideWithValue(checks),
    ];

    Future<WatchDetailsState> open(ProviderContainer c) async {
      c.listen(watchDetailsViewModelProvider(_id), (_, _) {});
      await c.read(watchByIdProvider(_id).future);
      await c.read(watchChecksProvider(_id).future);
      await pumpEventQueue();
      return c.read(watchDetailsViewModelProvider(_id));
    }

    final screen = ProviderContainer(overrides: overrides);
    addTearDown(screen.dispose);
    await open(screen);

    // A new reading while the screen is open: $90.
    final latest = Check(
      id: 'c0',
      watchId: _id,
      checkedAt: now,
      value: 90,
      inStock: true,
    );
    await checks.add(latest);
    await watches.recordCheck(_id, latest);
    await pumpEventQueue();
    final shown = screen.read(watchDetailsViewModelProvider(_id));

    final reopened = ProviderContainer(overrides: overrides);
    addTearDown(reopened.dispose);
    final fresh = await open(reopened);

    const expected =
        'Why: lowest price in 70 days and 25% below the 60-day median.';
    expect(fresh.why, expected);
    expect(shown.why, expected);
  });
}
