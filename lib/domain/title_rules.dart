import 'package:characters/characters.dart';

import 'intent_parser.dart';
import 'rule_text.dart';

/// Why a title cannot be stored.
enum TitleProblem { empty, tooLong }

/// One title rule for New watch, the model's title and the Edit sheet
/// (SPEC 4.7). It is checked on the STORED (normalized) title: 1-80
/// user-perceived characters, and at most [maxUnits] UTF-16 code units to
/// match firestore.rules cleanText(title, 320) (the rules' size() counts
/// UTF-16 units, verified in test/rules/user-data.test.js). The unit cap only
/// mirrors the rules. A run of conjoining Hangul jamo (one grapheme cluster)
/// is bounded, not rejected, by normalize's cut at 300 code points.
abstract final class TitleRules {
  static const maxChars = 80;
  static const maxUnits = 320;

  /// The title as it is stored.
  static String normalize(String text) => IntentParser.normalize(text);

  /// The problem with [raw] after normalizing, or null when it is storable.
  static TitleProblem? problem(String raw) {
    final stored = normalize(raw);
    if (stored.isEmpty || stored.runes.every(RuleText.isMark)) {
      return TitleProblem.empty;
    }
    if (stored.characters.length > maxChars || stored.length > maxUnits) {
      return TitleProblem.tooLong;
    }
    return null;
  }
}
