import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/watch_card.dart';

// BUG: B81. Tier 0 reads "<n> or less" (SPEC 5: "150 or less") through
// IntentParser._orLess (intent_parser.dart:127), whose number pattern _num
// (intent_parser.dart:104) has no left word boundary. When the request names
// a model that ends in a digit right before the price ("ps5 400 or less",
// "Galaxy S24 800 or less", "RTX 4070 500 or less"), the last digits of the
// model name are glued to the price as a space-grouped thousands number:
// $5,400, $24,800 and $70,500. The card shows that target as valid, the
// model is never asked (only unresolved fields go to it), Next is enabled,
// and the saved belowTarget watch fires "Target met" on the first check at
// any normal price. Expected: the price the user typed (400 / 800 / 500),
// or no target (threshold unresolved) - never a number that starts inside
// the model name.
void main() {
  for (final (request, expected) in [
    ('ps5 400 or less', 400.0),
    ('Galaxy S24 800 or less', 800.0),
    ('RTX 4070 500 or less', 500.0),
    ('ps5 400\$ or less', 400.0),
  ]) {
    test('B81 "$request" does not glue the model number to the target', () {
      final parse = IntentParser.parse(request);
      final t = parse.card.threshold;
      if (t == null) {
        expect(parse.unresolved, contains(CardField.threshold));
      } else {
        expect(parse.card.conditionKind, ConditionKind.belowTarget);
        expect(t, expected, reason: request);
      }
    });
  }

  // Not a bug: a currency marker or a word before the number already keeps
  // the model name out of the target.
  test('Not a bug: "\$400 or less" and "for 500 or less" read right', () {
    expect(IntentParser.parse('ps5 \$400 or less').card.threshold, 400);
    expect(IntentParser.parse('Pixel 8 for 500 or less').card.threshold, 500);
  });
}
