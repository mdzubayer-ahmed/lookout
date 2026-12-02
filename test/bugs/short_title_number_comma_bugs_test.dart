import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/board_alert_policy.dart';
import 'package:lookout/domain/models/board_check.dart';
import 'package:lookout/domain/models/board_target.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/domain/short_title.dart';

final _now = DateTime.utc(2026, 12, 2, 12);

void main() {
  shortTitleEdgeCases();
  // BUG: B70. shortTitle (lib/domain/short_title.dart:13-14) cuts the title
  // at the first comma, including a thousands separator inside a number.
  // A watch titled "LEGO Titanic 9,090 pieces" (any title the user types on
  // the card or in the Edit sheet, or a board target title) gives the
  // notification "LEGO Titanic 9: $599.99" and the board alert
  // "LEGO Titanic 9 is at or below $600. Seen by 2 members.": the number in
  // the item name is changed (9,090 -> 9), which reads like a wrong count or
  // price. Expected: a comma between two digits is not a title separator;
  // "Jazz night, Mary Brown's Ctr" still gives "Jazz night" (SPEC 6).
  test('B70 a comma inside a number does not cut the short title', () {
    expect(shortTitle("Jazz night, Mary Brown's Ctr"), 'Jazz night');
    expect(
      shortTitle('LEGO Titanic 9,090 pieces'),
      'LEGO Titanic 9,090 pieces',
    );
    expect(
      shortTitle('Ravensburger 1,000pc puzzle, Mill'),
      'Ravensburger 1,000pc puzzle',
    );
  });

  test('B70 watch alert title keeps the number in the item name', () {
    final watch = Watch(
      id: 'w1',
      type: WatchType.price,
      title: 'LEGO Titanic 9,090 pieces',
      sourceUrl: 'https://example.com/titanic',
      sourceKind: SourceKind.jsonld,
      locator: const Locator(path: 'x'),
      condition: const Condition(
        kind: ConditionKind.belowTarget,
        threshold: 600,
      ),
      status: WatchStatus.active,
      createdAt: _now.subtract(const Duration(days: 10)),
    );
    final previous = Check(
      id: 'c1',
      watchId: 'w1',
      checkedAt: _now.subtract(const Duration(days: 1)),
      value: 649.99,
    );
    final latest = Check(
      id: 'c0',
      watchId: 'w1',
      checkedAt: _now,
      value: 599.99,
    );
    final notice = AlertPolicy.watchAlert(
      watch: watch,
      latest: latest,
      previous: previous,
      history: [previous, latest],
      now: _now,
    )!;
    expect(notice.title, 'LEGO Titanic 9,090 pieces: \$599.99');
  });

  test('B70 board alert text keeps the number in the target name', () {
    final target = BoardTarget(
      id: 't1',
      boardId: 'b1',
      title: 'LEGO Titanic 9,090 pieces',
      type: WatchType.price,
      sourceUrl: 'https://example.com/titanic',
      sourceKind: SourceKind.jsonld,
      locator: const Locator(path: 'x'),
      condition: const Condition(
        kind: ConditionKind.belowTarget,
        threshold: 600,
      ),
      createdAt: _now.subtract(const Duration(days: 10)),
    );
    final checks = [
      for (final uid in ['u1', 'u2'])
        BoardCheck(
          id: BoardCheck.idFor(uid, _now),
          uid: uid,
          targetId: 't1',
          checkedAt: _now,
          value: 599.99,
          inStock: true,
        ),
    ];
    final alert = BoardAlertPolicy.evaluate('b1', target, checks, _now)!;
    expect(
      alert.reason,
      'LEGO Titanic 9,090 pieces is at or below \$600. Seen by 2 members.',
    );
  });
}

void shortTitleEdgeCases() {
  test('B70 edge cases for commas in short titles', () {
    expect(shortTitle('Milk 1,5 L'), 'Milk 1,5 L');
    expect(shortTitle('Item,'), 'Item');
    expect(shortTitle('Item 9, red'), 'Item 9');
    expect(shortTitle(',Item'), ',Item');
    expect(shortTitle('1,000,000 views, today'), '1,000,000 views');
  });
}
