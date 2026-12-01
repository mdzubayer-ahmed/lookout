import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';

final now = DateTime.utc(2026, 11, 29, 12);

Watch tickets(Condition c) => Watch(
  id: 'w1',
  type: WatchType.tickets,
  title: 'Jazz night',
  sourceUrl: 'https://example.com/jazz',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: c,
  status: WatchStatus.active,
  createdAt: now.subtract(const Duration(days: 90)),
);

Check chk(int daysAgo, double? v, {bool? inStock}) => Check(
  id: 'c$daysAgo',
  watchId: 'w1',
  checkedAt: now.subtract(Duration(days: daysAgo)),
  value: v,
  inStock: inStock,
);

void main() {
  // BUG: B48. AlertPolicy.watchAlert (alert_policy.dart:39 and :68-70)
  // scores the deal with DealScore.from(history), which drops checks with no
  // value. When today's check of a tickets watch has no value (the event went
  // off sale), DealScore takes yesterday's valued check as "v", so a good
  // deal from yesterday raises a fresh alert today: "Jazz night: alert" with
  // the body "Lowest in 41 days, 21% below median", although nothing is on
  // sale. Expected: no deal alert when the latest check has no value.
  test('B48 a tickets watch that went off sale raises no stale deal alert', () {
    const c = Condition(kind: ConditionKind.onSale);
    final history = [
      for (var d = 41; d > 1; d--) chk(d, 100, inStock: true),
      chk(1, 79, inStock: true), // yesterday: a real good deal
      chk(0, null, inStock: false), // today: off sale, no price
    ];
    final n = AlertPolicy.watchAlert(
      watch: tickets(c),
      latest: history.last,
      previous: history[history.length - 2],
      history: history,
      now: now,
    );
    expect(n, isNull, reason: 'got "${n?.title}" / "${n?.body}"');
  });

  // B48 review: an off-sale reading with a stale price (value kept, inStock
  // false) must not alert either.
  for (final c in const [
    Condition(kind: ConditionKind.onSale),
    Condition(kind: ConditionKind.belowTarget, threshold: 100),
  ]) {
    test(
      'B48 off-sale check that still has a price alerts nothing (${c.kind})',
      () {
        final history = [
          for (var d = 41; d > 1; d--) chk(d, 100, inStock: true),
          chk(1, 79, inStock: true),
          chk(0, 79, inStock: false),
        ];
        final n = AlertPolicy.watchAlert(
          watch: tickets(c),
          latest: history.last,
          previous: history[history.length - 2],
          history: history,
          now: now,
        );
        expect(n, isNull, reason: 'got "${n?.title}" / "${n?.body}"');
      },
    );
  }

  // BUG: B49. AlertPolicy.suppressed (alert_policy.dart:107-108) compares a
  // full R x 24 h, but the daily run starts "about every 24 h" and checks a
  // watch once it is 20 h old (watch_check_runner.dart:81). With Repeat alert
  // after = 1 day, an alert at 9:00:10 a.m. in St. John's (12:30:10 UTC)
  // suppresses the next day's alert when that run starts ten seconds
  // earlier, so a watch that meets its condition every day alerts only every
  // other day. Expected: the next daily run after R days alerts again.
  test('B49 Repeat alert after 1 day lets the next daily run alert', () {
    final last = DateTime.utc(2026, 11, 28, 12, 30, 10);
    final next = DateTime.utc(2026, 11, 29, 12, 30); // next daily run
    expect(AlertPolicy.suppressed(last, next, 1), isFalse);
  });
}
