import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/background_service.dart';
import 'package:lookout/data/services/notification_service.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/board_alert_policy.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';

// T09 criteria 1 and 7: SPEC section 6 strings and notification constants.
final _now = DateTime.utc(2026, 11, 29, 12);

Watch _watch(ConditionKind k, {double? t}) => Watch(
  id: 'w1',
  type: WatchType.price,
  title: 'Sony WH-1000XM5, black',
  sourceUrl: 'https://example.com',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: Condition(kind: k, threshold: t),
  status: WatchStatus.active,
  createdAt: _now.subtract(const Duration(days: 90)),
);

Check _c(int d, double v) => Check(
  id: 'c$d',
  watchId: 'w1',
  checkedAt: _now.subtract(Duration(days: d)),
  value: v,
);

void main() {
  test('good deal with a recent lower price drops the "Lowest in" part', () {
    // A 100 price 3 days ago keeps D < 7 while 129.99 stays in the bottom 20%.
    final history = [
      for (var d = 40; d > 3; d--) _c(d, 180),
      _c(3, 100),
      for (var d = 2; d > 0; d--) _c(d, 180),
      _c(0, 129.99),
    ];
    final n = AlertPolicy.watchAlert(
      watch: _watch(ConditionKind.goodDeal),
      latest: history.last,
      previous: history[history.length - 2],
      history: history,
      now: _now,
    );
    expect(n, isNotNull);
    expect(n!.body, isNot(startsWith('Lowest in')));
    expect(n.body, endsWith('% below median'));
  });

  test('board alert notice matches SPEC screen 6', () {
    final a = BoardAlert(
      boardId: 'b1',
      targetId: 't1',
      day: DateTime.utc(2026, 11, 29),
      seenBy: 3,
      reason: 'Jazz night on sale. Seen by 3 members.',
    );
    final n = AlertPolicy.boardAlert(a, 'Concerts in St. John\'s');
    expect(n.kind, NoticeKind.boardAlert);
    expect(n.title, 'Board: Concerts in St. John\'s');
    expect(n.body, 'Jazz night on sale. Seen by 3 members.');
    expect(n.route, '/boards/b1');
  });

  test('watch alert title uses the short title (first comma)', () {
    final w = _watch(ConditionKind.belowTarget, t: 150);
    final h = [_c(0, 129)];
    final n = AlertPolicy.watchAlert(
      watch: w,
      latest: h.last,
      previous: null,
      history: h,
      now: _now,
    )!;
    expect(n.title, startsWith('Sony WH-1000XM5: '));
    expect(n.title, isNot(contains('black')));
  });

  test('channel and periodic task names', () {
    expect(LocalNotificationService.channelName, 'Lookout alerts');
    expect(dailyTaskName, 'lookout.daily');
  });
}
