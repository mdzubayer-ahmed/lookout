import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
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
}
