import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/deal_score.dart';
import 'package:lookout/domain/models/check.dart';

final now = DateTime.utc(2026, 11, 29, 12);
const day = Duration(days: 1);

Check at(Duration ago, double? value, [int id = 0]) => Check(
  id: 'c$id${ago.inMicroseconds}',
  watchId: 'w',
  checkedAt: now.subtract(ago),
  value: value,
);

/// One check per day, oldest first, ending today with the last value.
List<Check> series(List<double> values) => [
  for (var i = 0; i < values.length; i++)
    at(day * (values.length - 1 - i), values[i], i),
];

void main() {
  test('no checks: nothing to score', () {
    final s = DealScore.from(const [], now);
    expect(s.n, 0);
    expect(s.windowDays, 1);
    expect(s.median, isNull);
    expect(s.isGoodDeal, isFalse);
    expect(s.why(), 'Not enough history yet (0 of 7 checks).');
    expect(s.notificationReason(), isNull);
  });

  test('null values are ignored', () {
    final s = DealScore.from([at(day, null), at(Duration.zero, 10)], now);
    expect(s.n, 1);
  });

  test('6 checks is not enough, even at the lowest price', () {
    final s = DealScore.from(series([200, 200, 200, 200, 200, 100]), now);
    expect(s.n, 6);
    expect(s.isGoodDeal, isFalse);
    expect(s.why(), 'Not enough history yet (6 of 7 checks).');
  });

  test('exactly 7 checks can be a good deal', () {
    final s = DealScore.from(series([200, 200, 200, 200, 200, 200, 100]), now);
    expect(s.n, 7);
    expect(s.isGoodDeal, isTrue);
    expect(s.daysSinceLower, 6);
    expect(s.notificationReason(), '50% below median');
  });

  test('even n: the median is the mean of the middle two', () {
    final s = DealScore.from(series([10, 20, 30, 40, 50, 60, 70, 80]), now);
    expect(s.median, 45);
  });

  test('a tie at the median is not below it', () {
    final s = DealScore.from(series([5, 8, 9, 10, 11, 12, 13, 10]), now);
    expect(s.median, 10);
    expect(s.percentile, 100 * 3 / 8);
    expect(s.belowMedianPct, 0);
    expect(s.isGoodDeal, isFalse);
    expect(s.why(), 'at the 7-day median.');
  });

  test('all-equal series: percentile 0, P 0, no deal', () {
    final s = DealScore.from(series(List.filled(10, 50)), now);
    expect(s.percentile, 0);
    expect(s.belowMedianPct, 0);
    expect(s.lowest, 50);
    expect(s.isGoodDeal, isFalse);
    expect(s.why(), 'at the 9-day median.');
  });

  test('p = 20 and v = 0.9 m are both inclusive', () {
    // 10 values: 2 below the latest -> p = 20; median 100, v = 90.
    final s = DealScore.from(
      series([80, 85, 100, 100, 100, 100, 100, 100, 100, 90]),
      now,
    );
    expect(s.percentile, 20);
    expect(s.median, 100);
    expect(s.isGoodDeal, isTrue);
  });

  test('p = 30 fails even when far below the median', () {
    final s = DealScore.from(
      series([50, 60, 70, 200, 200, 200, 200, 200, 200, 80]),
      now,
    );
    expect(s.percentile, 30);
    expect(s.isGoodDeal, isFalse);
  });

  test('a value above the median reads "above"', () {
    final s = DealScore.from(
      series([100, 100, 100, 100, 100, 100, 100, 120]),
      now,
    );
    expect(s.belowMedianPct, -20);
    expect(s.why(), '20% above the 7-day median.');
  });

  test('a small gain below the median is not a deal', () {
    final s = DealScore.from(
      series([100, 100, 100, 100, 100, 100, 100, 95]),
      now,
    );
    expect(s.belowMedianPct, 5);
    expect(s.isGoodDeal, isFalse);
    expect(s.why(), '5% below the 7-day median.');
  });

  test('P rounds to the nearest whole percent', () {
    // m = 100, v = 87.4 -> 12.6 -> 13; v = 87.6 -> 12.4 -> 12.
    final a = DealScore.from(
      series([100, 100, 100, 100, 100, 100, 100, 87.4]),
      now,
    );
    final b = DealScore.from(
      series([100, 100, 100, 100, 100, 100, 100, 87.6]),
      now,
    );
    expect(a.belowMedianPct, 13);
    expect(b.belowMedianPct, 12);
  });

  test(
    'a check at exactly now - 60 days is in the window, 1 ms older is out',
    () {
      final edge = at(day * 60, 10, 1);
      final out = at(day * 60 + const Duration(milliseconds: 1), 10, 2);
      expect(DealScore.from([edge, at(Duration.zero, 10, 3)], now).n, 2);
      expect(DealScore.from([out, at(Duration.zero, 10, 3)], now).n, 1);
    },
  );

  test('whole days floor: 41 d 23 h is 41', () {
    final s = DealScore.from([
      at(day * 41 + const Duration(hours: 23), 50, 1),
      at(day * 20, 100, 2),
      at(Duration.zero, 90, 3),
    ], now);
    expect(s.daysSinceLower, 41);
  });

  test('whole days floor: first check 6 d 23 h ago is N = 6', () {
    final s = DealScore.from([
      at(day * 6 + const Duration(hours: 23), 100, 1),
      at(Duration.zero, 90, 2),
    ], now);
    expect(s.windowDays, 6);
  });

  test('N is capped at 60 and at least 1', () {
    expect(
      DealScore.from([
        at(day * 90, 10, 1),
        at(Duration.zero, 10, 2),
      ], now).windowDays,
      60,
    );
    expect(DealScore.from([at(Duration.zero, 10)], now).windowDays, 1);
  });

  test('no lower value ever: D counts from the first check', () {
    final s = DealScore.from(
      series([200, 200, 200, 200, 200, 200, 200, 100]),
      now,
    );
    expect(s.daysSinceLower, 7);
    expect(s.why(), 'lowest price in 7 days and 50% below the 7-day median.');
    expect(s.notificationReason(), 'Lowest in 7 days, 50% below median');
  });

  test('D under 7 drops the "lowest" part', () {
    final s = DealScore.from([
      for (var i = 0; i < 8; i++) at(day * (20 - i), 200, i),
      at(day * 3, 90, 20),
      at(Duration.zero, 100, 21),
    ], now);
    expect(s.isGoodDeal, isTrue);
    expect(s.daysSinceLower, 3);
    expect(s.why(), '50% below the 20-day median.');
    expect(s.notificationReason(), '50% below median');
  });

  test('target met: a good deal wins, otherwise the target line', () {
    final deal = DealScore.from(
      series([200, 200, 200, 200, 200, 200, 200, 100]),
      now,
    );
    expect(deal.why(target: 150), startsWith('lowest price'));
    expect(deal.notificationReason(target: 150), startsWith('Lowest in'));
    final flat = DealScore.from(series(List.filled(8, 140)), now);
    expect(flat.why(target: 150), 'at or below your \$150 target.');
    expect(
      flat.notificationReason(target: 150),
      'At or below your \$150 target',
    );
  });

  test('Sony sample: lowest in 41 days and 23% below the 60-day median', () {
    final sampleNow = DateTime(2026, 11, 29, 12);
    final s = DealScore.from(
      SampleData(sampleNow).checks.where((c) => c.watchId == SampleData.sonyId),
      sampleNow,
    );
    expect(s.n, 46);
    expect(s.windowDays, 60);
    expect(s.median, 169.00);
    expect(s.percentile, closeTo(2.17, 0.01));
    expect(s.lowest, 127.99);
    expect(s.daysSinceLower, 41);
    expect(s.belowMedianPct, 23);
    expect(s.isGoodDeal, isTrue);
    expect(s.why(), 'lowest price in 41 days and 23% below the 60-day median.');
    expect(s.notificationReason(), 'Lowest in 41 days, 23% below median');
  });

  test('D looks past the window for an earlier lower check', () {
    final s = DealScore.from([
      at(day * 90, 200, 1),
      at(day * 70, 50, 2),
      for (var d = 50; d >= 1; d -= 7) at(day * d, 200, 10 + d),
      at(Duration.zero, 100, 3),
    ], now);
    expect(s.daysSinceLower, 70);
  });

  test('values that round to 0 cents do not throw and are no deal', () {
    final s = DealScore.from(series([0.001, 0.001, 0.001]), now);
    expect(s.belowMedianPct, isNull);
    expect(s.isGoodDeal, isFalse);
    expect(s.why(), 'Not enough history yet (3 of 7 checks).');
    final seven = DealScore.from(series(List.filled(7, 0.001)), now);
    expect(seven.isGoodDeal, isFalse);
    expect(seven.why(), isNotEmpty);
  });
}
