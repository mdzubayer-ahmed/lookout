import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/check_ids.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/domain/short_title.dart';

final now = DateTime.utc(2026, 11, 29, 12);

Watch watch(
  Condition c, {
  WatchType type = WatchType.price,
  String title = 'Sony WH-1000XM5',
}) => Watch(
  id: 'w1',
  type: type,
  title: title,
  sourceUrl: 'https://example.com',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: c,
  status: WatchStatus.active,
  createdAt: now.subtract(const Duration(days: 90)),
);

Check chk(int daysAgo, {double? v, bool? stock, String? hash}) => Check(
  id: 'c$daysAgo',
  watchId: 'w1',
  checkedAt: now.subtract(Duration(days: daysAgo)),
  value: v,
  inStock: stock,
  hash: hash,
);

AlertNotice? run(Watch w, List<Check> history) => AlertPolicy.watchAlert(
  watch: w,
  latest: history.last,
  previous: history.length > 1 ? history[history.length - 2] : null,
  history: history,
  now: now,
);

void main() {
  group('watchAlert', () {
    const below = Condition(kind: ConditionKind.belowTarget, threshold: 150);

    test('belowTarget is inclusive and names the target', () {
      final n = run(watch(below), [chk(1, v: 160), chk(0, v: 150)])!;
      expect(n.title, 'Sony WH-1000XM5: \$150');
      expect(n.body, 'At or below your \$150 target');
      expect(n.route, '/watches/w1');
      expect(n.repeatKey, 'watch:w1');
      expect(run(watch(below), [chk(1, v: 160), chk(0, v: 150.01)]), isNull);
    });

    test('a good deal wins over the target reason', () {
      final history = [
        for (var d = 40; d > 0; d--) chk(d, v: 180),
        chk(0, v: 129.99),
      ];
      final n = run(watch(below), history)!;
      expect(n.title, 'Sony WH-1000XM5: \$129.99');
      expect(n.body, 'Lowest in 40 days, 28% below median');
    });

    test('goodDeal needs enough history', () {
      const kind = Condition(kind: ConditionKind.goodDeal);
      expect(run(watch(kind), [chk(1, v: 100), chk(0, v: 50)]), isNull);
    });

    test('backInStock and onSale need a previous out-of-stock check', () {
      const back = Condition(kind: ConditionKind.backInStock);
      final w = watch(back, type: WatchType.stock);
      expect(run(w, [chk(0, stock: true)]), isNull);
      expect(run(w, [chk(1, stock: true), chk(0, stock: true)]), isNull);
      final n = run(w, [chk(1, stock: false), chk(0, stock: true)])!;
      expect(n.title, 'Sony WH-1000XM5: back in stock');
      expect(n.body, 'Back in stock');
      const sale = Condition(kind: ConditionKind.onSale);
      final t = watch(sale, type: WatchType.tickets);
      final s = run(t, [chk(1), chk(0, v: 79)])!;
      expect(s.title, 'Sony WH-1000XM5: \$79');
      expect(s.body, 'On sale now');
    });

    test(
      'pageChange: none on the first check, alerts when the hash differs',
      () {
        const kind = Condition(kind: ConditionKind.pageChange);
        final w = watch(kind, type: WatchType.page);
        expect(run(w, [chk(0, hash: 'a')]), isNull);
        expect(run(w, [chk(1, hash: 'a'), chk(0, hash: 'a')]), isNull);
        expect(run(w, [chk(1, hash: 'a'), chk(0, hash: 'b')]), isNotNull);
      },
    );
  });

  test('needs attention and board notices use the SPEC text', () {
    final n = AlertPolicy.needsAttention(
      watch(
        const Condition(kind: ConditionKind.goodDeal),
        title: 'Winter tires 205/55R16, set of 4',
      ),
    );
    expect(n.title, 'Winter tires 205/55R16: needs attention');
    expect(n.body, 'Open Lookout to fix this watch.');
    expect(n.repeatKey, isNull);
    expect(n.route, '/watches/w1');
  });

  group('repeat after', () {
    final last = DateTime.utc(2026, 11, 26, 12);
    test('R days edges', () {
      expect(AlertPolicy.suppressed(null, now, 3), isFalse);
      // The window is R x 24 h minus the daily-run slack (24 h - 20 h): B49.
      final edge = last.add(const Duration(hours: 4)); // exactly 3 d - 4 h
      expect(AlertPolicy.suppressed(edge, now, 3), isFalse);
      expect(AlertPolicy.suppressed(last, now, 3), isFalse);
      expect(
        AlertPolicy.suppressed(edge.add(const Duration(seconds: 1)), now, 3),
        isTrue,
      );
      expect(AlertPolicy.suppressed(last, now, 7), isTrue);
    });
  });

  group('quiet hours 22:00-08:00', () {
    const s = AlertSettings();
    DateTime? end(int h, int m) =>
        AlertPolicy.quietHoursEnd(DateTime(2026, 11, 29, h, m), s);
    test('defaults', () {
      expect(s.quietStartMinute, 1320);
      expect(s.quietEndMinute, 480);
      expect(s.repeatAfterDays, 3);
    });
    test('edges across midnight', () {
      expect(end(21, 59), isNull);
      expect(end(22, 0), DateTime(2026, 11, 30, 8));
      expect(end(23, 30), DateTime(2026, 11, 30, 8));
      expect(end(7, 59), DateTime(2026, 11, 29, 8));
      expect(end(8, 0), isNull);
    });
    test('same-day window and equal start/end', () {
      const day = AlertSettings(quietStartMinute: 600, quietEndMinute: 660);
      expect(
        AlertPolicy.quietHoursEnd(DateTime(2026, 1, 1, 10, 30), day),
        DateTime(2026, 1, 1, 11),
      );
      expect(AlertPolicy.quietHoursEnd(DateTime(2026, 1, 1, 11), day), isNull);
      const none = AlertSettings(quietStartMinute: 0, quietEndMinute: 0);
      expect(AlertPolicy.quietHoursEnd(DateTime(2026, 1, 1, 3), none), isNull);
    });
  });

  test('transient failures', () {
    expect(SourceFailure.timeout.isTransient, isTrue);
    expect(SourceFailure.httpStatus.isTransient, isTrue);
    expect(SourceFailure.locatorMissed.isTransient, isFalse);
    expect(SourceFailure.notHttps.isTransient, isFalse);
  });

  test('short title: first comma, at most 30 characters', () {
    expect(shortTitle("Jazz night, Mary Brown's Ctr"), 'Jazz night');
    expect(shortTitle('A' * 40), 'A' * 30);
    expect(shortTitle('Sony WH-1000XM5'), 'Sony WH-1000XM5');
  });

  test('check ids and notification ids', () {
    expect(CheckIds.daily('w1', now), 'w1_2026-11-29');
    expect(CheckIds.manual('w1', now), isNot(CheckIds.daily('w1', now)));
    const a = AlertNotice(
      kind: NoticeKind.watchAlert,
      title: 't',
      body: 'b',
      route: '/watches/w1',
      repeatKey: 'watch:w1',
    );
    const b = AlertNotice(
      kind: NoticeKind.needsAttention,
      title: 't',
      body: 'b',
      route: '/watches/w1',
    );
    expect(a.notificationId, a.notificationId);
    expect(a.notificationId, isNot(b.notificationId));
    expect(a.notificationId, lessThan(1 << 31));
  });
}
