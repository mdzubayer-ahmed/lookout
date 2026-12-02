import 'package:characters/characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/title_rules.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

void main() {
  _derivedTitleTests();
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

void _derivedTitleTests() {
  const vowel = 'ᅡ';
  // One 19-unit grapheme cluster per word: 80 clusters would be ~1600 units.
  final word = 'ᄀ${vowel * 18}';

  test(
    'a derived title from a link slug obeys TitleRules (80 chars, 320 units)',
    () {
      final link =
          'https://shop.example/abc-${List.filled(60, word).join('-')}';
      final title = IntentParser.parse('watch this', link: link).card.title!;
      expect(title.length, lessThanOrEqualTo(TitleRules.maxUnits));
      expect(title.characters.length, lessThanOrEqualTo(TitleRules.maxChars));
      expect(TitleRules.problem(title), isNull);
    },
  );

  test('the unit cut never splits a surrogate pair or a grapheme', () {
    final astral = '\u{1F600}\u{1F3FD}'; // emoji + skin tone: one cluster
    final short = '\u1100${vowel * 9}'; // 10 units, so the word is kept
    final link =
        'https://shop.example/abc-${List.filled(70, '$short$astral').join('-')}';
    final title = IntentParser.parse('watch this', link: link).card.title!;
    expect(title, isNotEmpty);
    expect(title, contains(astral));
    expect(title.length, lessThanOrEqualTo(TitleRules.maxUnits));
    expect(title.characters.toString(), title);
    for (var i = 0; i < title.length; i++) {
      final u = title.codeUnitAt(i);
      if (u >= 0xD800 && u <= 0xDBFF) {
        expect(i + 1 < title.length, isTrue);
        expect(title.codeUnitAt(i + 1) & 0xFC00, 0xDC00);
        i++;
      } else {
        expect(u & 0xFC00, isNot(0xDC00));
      }
    }
  });
}
