import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/domain/deal_score.dart';
import 'package:lookout/domain/models/check.dart';

Check c(int daysAgo, double? v) => Check(
  id: 'c$daysAgo',
  watchId: 'w',
  checkedAt: DateTime.utc(2026, 11, 30).subtract(Duration(days: daysAgo)),
  value: v,
);

void main() {
  test('scoreHistory keeps the window, earliest, lower and newest', () async {
    final repo = FakeCheckRepository(
      checks: [
        c(300, 50), // earliest valued
        c(200, 90), // old, not lower than 100 -> dropped
        c(150, 80), // old lower than 100 (older)
        c(100, 70), // newest old lower than 100
        c(90, 120), // old, higher -> dropped
        c(30, 110),
        c(0, 100),
      ],
    );
    final h = await repo.scoreHistory(
      'w',
      windowStart: DateTime.utc(
        2026,
        11,
        30,
      ).subtract(const Duration(days: 60)),
      below: 100,
    );
    expect(h.map((x) => x.id), ['c300', 'c100', 'c30', 'c0']);
  });

  test(
    'scoreHistory returns the newest check even outside the window',
    () async {
      final repo = FakeCheckRepository(checks: [c(200, 90), c(100, 95)]);
      final h = await repo.scoreHistory(
        'w',
        windowStart: DateTime.utc(
          2026,
          11,
          30,
        ).subtract(const Duration(days: 60)),
      );
      expect(h.map((x) => x.id), ['c200', 'c100']);
    },
  );

  test('scoreHistory gives the same deal score as the full history', () async {
    final now = DateTime.utc(2026, 11, 30, 12);
    final windowStart = now.subtract(const Duration(days: 60));
    final rnd = Random(4768);
    for (var round = 0; round < 300; round++) {
      final n = rnd.nextInt(40);
      final history = <Check>[
        for (var i = 0; i < n; i++)
          Check(
            id: 'h$i',
            watchId: 'w',
            // Whole days back; day 60 is exactly on windowStart.
            checkedAt: now.subtract(
              Duration(days: 1 + rnd.nextInt(130), minutes: i), // unique
            ),
            // Few distinct values so equal cents happen; some null.
            value: rnd.nextInt(5) == 0 ? null : 90 + rnd.nextInt(6) * 5.0,
          ),
      ];
      if (round.isEven) {
        // One check exactly on windowStart (edge included).
        history.add(
          Check(id: 'edge', watchId: 'w', checkedAt: windowStart, value: 95),
        );
      }
      // Distinct ids per day are not needed; ids are unique above.
      for (final value in [null, 90.0, 100.0, 110.0, 120.0]) {
        final fresh = Check(
          id: 'new',
          watchId: 'w',
          checkedAt: now,
          value: value,
        );
        final repo = FakeCheckRepository(checks: history);
        final bounded = await repo.scoreHistory(
          'w',
          windowStart: windowStart,
          below: value,
        );
        final a = DealScore.from([...history, fresh], now);
        final b = DealScore.from([...bounded, fresh], now);
        final msg = 'round $round value $value';
        expect(b.n, a.n, reason: msg);
        expect(b.windowDays, a.windowDays, reason: msg);
        expect(b.value, a.value, reason: msg);
        expect(b.median, a.median, reason: msg);
        expect(b.percentile, a.percentile, reason: msg);
        expect(b.lowest, a.lowest, reason: msg);
        expect(b.daysSinceLower, a.daysSinceLower, reason: msg);
        expect(b.belowMedianPct, a.belowMedianPct, reason: msg);
        expect(b.isGoodDeal, a.isGoodDeal, reason: msg);
      }
    }
  });
}
