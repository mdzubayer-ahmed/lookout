import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';

final now = DateTime.utc(2026, 11, 29, 12);

Watch watch(Condition c, WatchType type) => Watch(
  id: 'w1',
  type: type,
  title: 'Sony WH-1000XM5',
  sourceUrl: 'https://example.com',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: c,
  status: WatchStatus.active,
  createdAt: now.subtract(const Duration(days: 90)),
);

Check chk(int daysAgo, double v) => Check(
  id: 'c$daysAgo',
  watchId: 'w1',
  checkedAt: now.subtract(Duration(days: daysAgo)),
  value: v,
);

void main() {
  // BUG: B28. SPEC 4.1: "Price and tickets watches always also alert on a
  // good deal" (card text "at most $150 or good deal"). AlertPolicy only
  // scores the deal when v <= threshold, so a good deal above the target
  // never alerts.
  test('B28 belowTarget watch alerts on a good deal above the target', () {
    const c = Condition(kind: ConditionKind.belowTarget, threshold: 150);
    final history = [for (var d = 40; d > 0; d--) chk(d, 180), chk(0, 160)];
    final n = AlertPolicy.watchAlert(
      watch: watch(c, WatchType.price),
      latest: history.last,
      previous: history[history.length - 2],
      history: history,
      now: now,
    );
    expect(n, isNotNull);
    expect(n!.body, 'Lowest in 40 days, 11% below median');
  });

  // BUG: B28 (tickets). Card text "on sale or good deal"; onSale never
  // checks the deal score.
  test('B28 onSale tickets watch alerts on a good deal while on sale', () {
    const c = Condition(kind: ConditionKind.onSale);
    final history = [for (var d = 40; d > 0; d--) chk(d, 100), chk(0, 79)];
    final n = AlertPolicy.watchAlert(
      watch: watch(c, WatchType.tickets),
      latest: history.last,
      previous: history[history.length - 2],
      history: history,
      now: now,
    );
    expect(n, isNotNull);
  });
}
