/// Code points that `cleanText` in firestore.rules refuses in a title.
/// Mirrors the last `matches` of `cleanText` (firestore.rules, "function
/// cleanText"): \p{Cc} \p{Cf} \p{Cs} \p{Co} \p{Zl} \p{Zp} plus U+034F,
/// U+115F, U+1160, U+2800, U+3164, U+FE00-FE0F, U+FFA0 and U+E0100-E01EF.
/// The rule also refuses 3 or more combining marks in a row, an all-marks
/// text, and outer or double \p{Z} (any space separator, such as U+1680,
/// which NFKC keeps); `IntentParser.normalize` handles those.
abstract final class RuleText {
  /// The explicit ranges of the rule (inclusive start, end).
  static const explicitRanges = <(int, int)>[
    (0x034F, 0x034F),
    (0x115F, 0x115F),
    (0x1160, 0x1160),
    (0x2800, 0x2800),
    (0x3164, 0x3164),
    (0xFE00, 0xFE0F),
    (0xFFA0, 0xFFA0),
    (0xE0100, 0xE01EF),
  ];

  static final _categories = RegExp(
    r'[\p{Cc}\p{Cf}\p{Cs}\p{Co}\p{Zl}\p{Zp}]',
    unicode: true,
  );
  static final _mark = RegExp(r'\p{M}', unicode: true);

  /// True when the rule refuses [c].
  static bool refusedRune(int c) {
    if (c < 0x80) return c < 0x20 || c == 0x7F;
    for (final (a, b) in explicitRanges) {
      if (c >= a && c <= b) return true;
    }
    return _categories.hasMatch(String.fromCharCode(c));
  }

  static final _space = RegExp(r'\p{Zs}', unicode: true);

  /// True for a space separator (\p{Zs}).
  static bool isSpaceSeparator(int c) =>
      c == 0x20 || (c >= 0xA0 && _space.hasMatch(String.fromCharCode(c)));

  /// True for a combining mark (\p{M}).
  static bool isMark(int c) =>
      c >= 0x80 && _mark.hasMatch(String.fromCharCode(c));
}
