import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';

/// The target Tier 0 read: the right amount, or none at all (then the target
/// stays unresolved and the model or the user is asked). A wrong amount is
/// the bug: the cascade (cascade_ai_repository.dart:116) asks the model only
/// for unresolved fields, so nothing ever corrects it.
void expectTarget(String request, double expected) {
  final parse = parseOf(request);
  expect(parse.card.conditionKind, ConditionKind.belowTarget, reason: request);
  expect(parse.card.threshold, expected, reason: request);
}

void expectNoTarget(String request) {
  final parse = parseOf(request);
  expect(parse.card.threshold, isNull, reason: request);
  expect(parse.unresolved, contains(CardField.threshold), reason: request);
}

IntentParse parseOf(String r) => IntentParser.parse(r);

void main() {
  // BUG: B54. IntentParser._num (intent_parser.dart:91-92) ends a number with
  // `(?!\d)` only, so the "k" shorthand is cut off: "laptop under 2k" gives
  // a $2.00 target, "under $1.5k" $1.50. The card shows a valid target, the
  // model is never asked, and a belowTarget watch at $2 never alerts.
  // Expected: 2000 / 1500 / 1000, or no target (asked) - never 2, 1.5, 1.
  test('B54 "k" shorthand targets are not read as single dollars', () {
    expectTarget('laptop under 2k', 2000);
    expectTarget(r'laptop under $1.5k', 1500);
    expectTarget(r'tell me when the gaming pc is under $1k', 1000);
  });

  // BUG: B55. Space-grouped thousands, the usual Canadian French form and
  // what PriceText already reads on pages (B19: "1 299 $"), are cut at the
  // first group: "iPad under 1 299 $" gives a $1.00 target, "TV under
  // 1 000 $" $1.00, "laptop under 2 500 dollars" $2.00 (also with a no-break
  // or narrow no-break space). Root cause intent_parser.dart:91-92 (the
  // group separator class is [.,] only) and :192.
  // Expected: 1299 / 1000 / 2500 / 1049.99, or no target (asked).
  test('B55 space-grouped thousands are not cut at the first group', () {
    expectTarget(r'iPad under 1 299 $', 1299);
    expectTarget(r'TV under 1 000 $', 1000);
    expectTarget('laptop under 2 500 dollars', 2500);
    expectTarget('laptop under 2 500 \$', 2500);
    expectTarget(r'ps5 below CA$ 1 049,99', 1049.99);
    expectTarget(r'iphone 16 under $1 100', 1100);
  });

  test('space groups must end the number; other digits are not a group', () {
    expectTarget(r'printer paper under $10 500 sheets', 10);
    expectTarget(r'AA batteries under $20 100 pack', 20);
    expectTarget(r'iphone under $800 256gb', 800);
    expectTarget('TV under 1 000 or less', 1000);
  });

  test('a glued unit or an out-of-range k is no target', () {
    expectNoTarget('laptop under 2kg');
    expectNoTarget('bike under 5km');
    expectNoTarget('phone under 256gb');
    expectNoTarget('laptop under 100k');
  });

  // BUG: B57. A space group that is not taken as thousands because another
  // number follows ("1 500 2 tickets") left the leading digits as the target.
  // Expected: no target (ambiguous), not 1.
  test('B57 ambiguous space-grouped digits give no target', () {
    expectNoTarget('tickets under 1 500 2 tickets');
    expectNoTarget('tickets under 1 500 2');
    // NBSP as the group separator.
    expectNoTarget('tickets under 1 500 2 tickets');
    // Currency symbol before the ambiguous group.
    expectNoTarget('tickets under \$1 500 2 tickets');
    expectTarget('tickets under 1 500 \$', 1500);
    expectTarget('tickets under 15 2 tickets', 15);
  });
}
