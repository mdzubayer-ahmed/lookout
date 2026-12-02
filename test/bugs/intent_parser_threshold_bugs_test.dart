import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';

/// The target Tier 0 read: the right amount, or none at all (then the target
/// stays unresolved and the model or the user is asked). A wrong amount is
/// the bug: the cascade (cascade_ai_repository.dart:116) asks the model only
/// for unresolved fields, so nothing ever corrects it.
void expectTargetOrAsk(String request, double expected) {
  final parse = IntentParser.parse(request);
  expect(parse.card.conditionKind, ConditionKind.belowTarget, reason: request);
  final t = parse.card.threshold;
  if (t == null) {
    expect(parse.unresolved, contains(CardField.threshold), reason: request);
  } else {
    expect(t, expected, reason: request);
  }
}

void main() {
  // BUG: B54. IntentParser._num (intent_parser.dart:91-92) ends a number with
  // `(?!\d)` only, so the "k" shorthand is cut off: "laptop under 2k" gives
  // a $2.00 target, "under $1.5k" $1.50. The card shows a valid target, the
  // model is never asked, and a belowTarget watch at $2 never alerts.
  // Expected: 2000 / 1500 / 1000, or no target (asked) - never 2, 1.5, 1.
  test('B54 "k" shorthand targets are not read as single dollars', () {
    expectTargetOrAsk('laptop under 2k', 2000);
    expectTargetOrAsk(r'laptop under $1.5k', 1500);
    expectTargetOrAsk(r'tell me when the gaming pc is under $1k', 1000);
  }, skip: 'B54 open');

  // BUG: B55. Space-grouped thousands, the usual Canadian French form and
  // what PriceText already reads on pages (B19: "1 299 $"), are cut at the
  // first group: "iPad under 1 299 $" gives a $1.00 target, "TV under
  // 1 000 $" $1.00, "laptop under 2 500 dollars" $2.00 (also with a no-break
  // or narrow no-break space). Root cause intent_parser.dart:91-92 (the
  // group separator class is [.,] only) and :192.
  // Expected: 1299 / 1000 / 2500 / 1049.99, or no target (asked).
  test('B55 space-grouped thousands are not cut at the first group', () {
    expectTargetOrAsk(r'iPad under 1 299 $', 1299);
    expectTargetOrAsk(r'TV under 1 000 $', 1000);
    expectTargetOrAsk('laptop under 2 500 dollars', 2500);
    expectTargetOrAsk('laptop under 2 500 \$', 2500);
    expectTargetOrAsk(r'ps5 below CA$ 1 049,99', 1049.99);
    expectTargetOrAsk(r'iphone 16 under $1 100', 1100);
  }, skip: 'B55 open');
}
