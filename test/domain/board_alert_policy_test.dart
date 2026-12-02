import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/board_alert_policy.dart';
import 'package:lookout/domain/models/board_check.dart';
import 'package:lookout/domain/models/board_target.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';

BoardTarget target(
  ConditionKind kind, {
  double? threshold,
  String title = "Jazz night, Mary Brown's Ctr",
}) => BoardTarget(
  id: 't1',
  boardId: 'b1',
  title: title,
  type: WatchType.tickets,
  sourceUrl: 'https://example.com/jazz',
  sourceKind: SourceKind.jsonld,
  locator: const Locator(path: 'x'),
  condition: Condition(kind: kind, threshold: threshold),
  createdAt: DateTime.utc(2026, 11, 1),
);

final d = DateTime.utc(2026, 11, 29);
DateTime day(int back) => d.subtract(Duration(days: back));

BoardCheck check(
  String uid,
  DateTime on, {
  double? value = 79,
  bool? inStock = true,
  int hour = 9,
}) => BoardCheck(
  id: '${uid}_${BoardCheck.dayKey(on)}_$hour',
  targetId: 't1',
  uid: uid,
  checkedAt: on.add(Duration(hours: hour)),
  value: value,
  inStock: inStock,
);

void main() {
  final onSale = target(ConditionKind.onSale);

  BoardAlert? eval(BoardTarget t, List<BoardCheck> c, {Set<String>? seen}) =>
      BoardAlertPolicy.evaluate('b1', t, c, d, alerted: seen ?? const {});

  test('one member alone never alerts', () {
    expect(eval(onSale, [check('a', d)]), isNull);
  });

  test('two different members the same day alert, with the SPEC text', () {
    final alert = eval(onSale, [check('a', d), check('b', d, hour: 10)])!;
    expect(alert.seenBy, 2);
    expect(alert.reason, 'Jazz night on sale. Seen by 2 members.');
    expect(alert.dedupeKey, 'board:b1:t1:2026-11-29');
  });

  test('the same member twice does not count as two', () {
    expect(eval(onSale, [check('a', d), check('a', d, hour: 12)]), isNull);
  });

  test('two members on different days do not alert', () {
    expect(eval(onSale, [check('a', d), check('b', day(1))]), isNull);
  });

  test('members who do not meet the condition are not counted', () {
    final checks = [
      check('a', d),
      check('b', d, value: null, inStock: false),
      check('c', d, value: null, inStock: false),
    ];
    expect(eval(onSale, checks), isNull);
    expect(eval(onSale, [...checks, check('e', d)])!.seenBy, 2);
  });

  test('members with a stale price but inStock false are not counted', () {
    final off = [
      check('a', d, value: 79, inStock: false),
      check('b', d, value: 79, inStock: false, hour: 10),
    ];
    expect(
      eval(target(ConditionKind.belowTarget, threshold: 100), off),
      isNull,
    );
    expect(eval(target(ConditionKind.goodDeal), off), isNull);
  });

  test('onSale fires on the first qualifying day only', () {
    final both = [
      check('a', day(1)),
      check('b', day(1)),
      check('a', d),
      check('b', d),
    ];
    expect(eval(onSale, both), isNull);
    expect(BoardAlertPolicy.evaluate('b1', onSale, both, day(1))!.seenBy, 2);
  });

  test('onSale fires again after a day it did not hold', () {
    final checks = [
      check('a', day(2)),
      check('b', day(2)),
      check('a', d),
      check('b', d),
    ];
    expect(eval(onSale, checks), isNotNull);
  });

  test('a day with no checks counts as "did not hold" for onSale', () {
    // Qualifying two days ago, nobody checked yesterday, qualifying today:
    // SPEC 4.6 treats the empty day as not held, so today alerts again.
    final checks = [
      check('a', day(2)),
      check('b', day(2)),
      check('a', d),
      check('b', d),
    ];
    final back = target(ConditionKind.backInStock);
    expect(eval(onSale, checks)!.seenBy, 2);
    expect(eval(back, checks)!.seenBy, 2);
    expect(BoardAlertPolicy.evaluate('b1', onSale, checks, day(1)), isNull);
  });

  test('backInStock uses inStock and also fires on the first day only', () {
    final t = target(ConditionKind.backInStock);
    final checks = [check('a', d, value: null), check('b', d, value: null)];
    expect(
      eval(t, checks)!.reason,
      'Jazz night back in stock. Seen by 2 members.',
    );
    expect(
      eval(t, [
        ...checks,
        check('a', day(1), value: null),
        check('b', day(1), value: null),
      ]),
      isNull,
    );
  });

  test('belowTarget needs each member at or below the threshold', () {
    final t = target(ConditionKind.belowTarget, threshold: 80);
    expect(
      eval(t, [check('a', d, value: 79), check('b', d, value: 85)]),
      isNull,
    );
    final alert = eval(t, [
      check('a', d, value: 79),
      check('b', d, value: 80),
    ])!;
    expect(alert.reason, 'Jazz night is at or below \$80. Seen by 2 members.');
    // Not first-day-only: it holds again the next day.
    expect(
      BoardAlertPolicy.evaluate('b1', t, [
        check('a', day(1), value: 70),
        check('b', day(1), value: 70),
        check('a', d, value: 70),
        check('b', d, value: 70),
      ], d),
      isNotNull,
    );
  });

  test('goodDeal scores each member against the daily median series', () {
    final t = target(ConditionKind.goodDeal);
    final history = [
      for (var i = 2; i <= 9; i++) ...[
        check('a', day(i), value: 100),
        check('b', day(i), value: 100),
      ],
    ];
    final cheap = [check('a', d, value: 70), check('b', d, value: 75)];
    expect(eval(t, [...history, ...cheap])!.seenBy, 2);
    final oneCheap = [check('a', d, value: 70), check('b', d, value: 99)];
    expect(eval(t, [...history, ...oneCheap]), isNull);
    // Too little history: nobody is a good deal.
    expect(eval(t, cheap), isNull);
  });

  test('a target-day whose dedupe key was alerted is not returned', () {
    final checks = [check('a', d), check('b', d)];
    expect(eval(onSale, checks, seen: {'board:b1:t1:2026-11-29'}), isNull);
    expect(eval(onSale, checks, seen: {'board:b1:t1:2026-11-28'}), isNotNull);
  });

  group('evaluateRecent (today and the previous UTC day only)', () {
    List<BoardAlert> recent(List<BoardCheck> c, {Set<String>? seen}) =>
        BoardAlertPolicy.evaluateRecent(
          'b1',
          onSale,
          c,
          d.add(const Duration(hours: 15)),
          alerted: seen ?? const {},
        );

    test('yesterday\'s alert is still returned (earlier member, next run)', () {
      final out = recent([check('a', day(1)), check('b', day(1))]);
      expect(out.map((a) => a.dedupeKey), ['board:b1:t1:2026-11-28']);
    });

    test('day d-2 is never alerted', () {
      expect(recent([check('a', day(2)), check('b', day(2))]), isEmpty);
    });

    test('a member with no check of their own still gets the alert', () {
      expect(recent([check('a', d), check('b', d)]), hasLength(1));
    });

    test('the same target-day is alerted once across runs', () {
      final checks = [check('a', d), check('b', d)];
      final first = recent(checks);
      expect(first, hasLength(1));
      final second = recent(checks, seen: {first.single.dedupeKey});
      expect(second, isEmpty);
    });
  });

  group('short title (SPEC 6)', () {
    BoardAlert? alertFor(String title) {
      BoardCheck check(String uid) => BoardCheck(
        id: BoardCheck.idFor(uid, d),
        targetId: 't1',
        uid: uid,
        checkedAt: d.add(const Duration(hours: 1)),
        value: 40,
        inStock: true,
      );
      return BoardAlertPolicy.evaluate(
        'b1',
        target(ConditionKind.onSale, title: title),
        [check('a'), check('b')],
        d,
      );
    }

    test('a long comma-free title is capped at 30 characters', () {
      final alert = alertFor(
        'Memorial University Winter Carnival Gala Night Tickets',
      )!;
      final short = alert.reason.split(' on sale.').first;
      expect(short, 'Memorial University Winter Car');
      expect(short.characters.length, lessThanOrEqualTo(30));
    });

    test('counts characters, not UTF-16 units', () {
      final alert = alertFor('\u{1F3B7}' * 40)!;
      final short = alert.reason.split(' on sale.').first;
      expect(short.characters.length, 30);
    });

    test('a short title before a comma is unchanged', () {
      expect(
        alertFor("Jazz night, Mary Brown's Ctr")!.reason,
        startsWith('Jazz night on sale.'),
      );
    });
  });
}
