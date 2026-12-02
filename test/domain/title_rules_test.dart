import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/title_rules.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

void main() {
  // A run of conjoining Hangul vowel jamo survives NFKC and is ONE grapheme
  // cluster, so only normalize's 300 code point cut bounds it.
  const vowel = '\u1161';

  test(
    'a jamo run is one grapheme, yet a stored title never passes 320 units',
    () {
      expect((vowel * 300).characters.length, 1);
      // normalize() cuts input to IntentParser.maxLength (300) code points,
      // below the rules' 320 units, so whatever is accepted is storable.
      for (final raw in [vowel * 320, vowel * 5000, '\u1100${vowel * 400}']) {
        final stored = TitleRules.normalize(raw);
        expect(stored.length, lessThanOrEqualTo(TitleRules.maxUnits));
        expect(TitleRules.problem(raw), isNull);
      }
    },
  );

  test('astral titles are capped by UTF-16 units like the rules', () {
    expect(TitleRules.problem('\u{20000}' * 80), isNull); // 160 units
    expect(
      TitleRules.problem('\u{20000}\u{1D167}\u{1D167}' * 80), // 480 units
      TitleProblem.tooLong,
    );
  });

  test('ordinary 80 and 81 character titles keep the grapheme cap', () {
    expect(TitleRules.problem('a' * 80), isNull);
    expect(TitleRules.problem('a' * 81), TitleProblem.tooLong);
  });

  test('41 emoji from the model are capped the same way as the user path', () {
    final emoji = List.filled(41, '\u{1F600}').join(' ');
    // 41 emoji separated by spaces is 81 graphemes.
    expect(TitleRules.problem(emoji), TitleProblem.tooLong);
    final r = WatchDraftValidator.screenModelOutput({
      'title': emoji,
    }, userLink: 'https://example.com/x');
    expect(r.errors[CardField.title], CardError.titleLength);
    expect(r.kept.title, isNull);
  });
}
