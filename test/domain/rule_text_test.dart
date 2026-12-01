import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/rule_text.dart';

// Mirrors cleanText in firestore.rules.
void main() {
  test('the explicit refused ranges are exactly the rule list', () {
    expect(RuleText.explicitRanges, [
      (0x034F, 0x034F),
      (0x115F, 0x115F),
      (0x1160, 0x1160),
      (0x2800, 0x2800),
      (0x3164, 0x3164),
      (0xFE00, 0xFE0F),
      (0xFFA0, 0xFFA0),
      (0xE0100, 0xE01EF),
    ]);
  });

  test('normalize strips every refused code point', () {
    for (final (a, b) in RuleText.explicitRanges) {
      for (final c in {a, b}) {
        final t = 'Jazz ${String.fromCharCode(c)}night';
        expect(IntentParser.normalize(t), 'Jazz night', reason: '$c');
      }
    }
    expect(IntentParser.normalize('a​b c'), 'ab c');
    expect(RuleText.refusedRune(0x41), isFalse);
  });

  test('normalize keeps at most two combining marks in a row', () {
    expect(
      IntentParser.normalize('x\u0301\u0302\u0303\u0304b'),
      'x\u0301\u0302b',
    );
  });

  test('U+1680 is whitespace: trimmed and collapsed', () {
    expect(IntentParser.normalize('\u1680Jazz night'), 'Jazz night');
    expect(IntentParser.normalize('Jazz night\u1680'), 'Jazz night');
    expect(IntentParser.normalize('Jazz \u1680night'), 'Jazz night');
    expect(IntentParser.normalize('Jazz\u1680 night'), 'Jazz night');
  });
}
