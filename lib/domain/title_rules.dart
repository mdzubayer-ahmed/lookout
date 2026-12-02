import 'package:characters/characters.dart';

import 'intent_parser.dart';
import 'rule_text.dart';

/// Why a title cannot be stored.
enum TitleProblem { empty, tooLong }

/// One title rule for New watch, the model's title and the Edit sheet
/// (SPEC 4.7). It is checked on the STORED (normalized) title: 1-80
/// user-perceived characters, and at most [maxRunes] Unicode code points to
/// match firestore.rules cleanText(title, 320) (rules `size()` counts code
/// points). The rune cap matters because a grapheme cluster can hold many
/// code points (e.g. a run of conjoining Hangul jamo is one grapheme).
abstract final class TitleRules {
  static const maxChars = 80;
  static const maxRunes = 320;

  /// The title as it is stored.
  static String normalize(String text) => IntentParser.normalize(text);

  /// The problem with [raw] after normalizing, or null when it is storable.
  static TitleProblem? problem(String raw) {
    final stored = normalize(raw);
    if (stored.isEmpty || stored.runes.every(RuleText.isMark)) {
      return TitleProblem.empty;
    }
    if (stored.characters.length > maxChars || stored.runes.length > maxRunes) {
      return TitleProblem.tooLong;
    }
    return null;
  }
}
