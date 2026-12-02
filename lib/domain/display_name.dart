import 'package:characters/characters.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Board and member display names. Pure, so the Firestore repository (T12)
/// and the rules regex (T13) can mirror it.
class DisplayName {
  const DisplayName._();

  static const boardMaxLength = 60;
  static const memberMaxLength = 30;

  /// Whole categories: controls, format characters (zero-width, direction
  /// marks and isolates, soft hyphen, U+061C, U+180E, U+2060-2064,
  /// U+206A-206F, U+FFF9-FFFB, tags), surrogates, private use, unassigned.
  /// Plus the blank fillers (Hangul U+115F, U+1160, U+3164, U+FFA0, braille
  /// U+2800), the combining grapheme joiner U+034F and variation selectors.
  /// The explicit ranges repeat some format characters in case the Unicode
  /// tables of the running Dart version differ.
  static final _forbidden = RegExp(
    r'[\p{Cc}\p{Cf}\p{Cs}\p{Co}\p{Cn}'
    r'­͏؜ᅟᅠ᠎⁠-⁤⁪-⁯'
    r'⠀ㅤ︀-️ﾠ￹-￻'
    r'\u{E0000}-\u{E007F}\u{E0100}-\u{E01EF}]',
    unicode: true,
  );

  /// Default_Ignorable_Code_Point members that are not in a category above
  /// (Mongolian free variation selectors, Khmer inherent vowels, the
  /// reserved blocks around U+2065 and U+FFF0, Unicode tags, variation
  /// selectors supplement, Duployan shorthand format controls U+1BCA0-1BCA3,
  /// musical symbol format controls U+1D173-1D17A).
  static final _ignorable = RegExp(
    r'[\u17B4\u17B5\u180B-\u180F\u2065\uFFF0-\uFFF8'
    r'\u{1BCA0}-\u{1BCA3}\u{1D173}-\u{1D17A}\u{E0000}-\u{E0FFF}]',
    unicode: true,
  );

  /// Longest input [key] looks at (code units); real names are at most
  /// `boardMaxLength * 4`.
  static const keyInputMax = 1024;

  static final _breaks = RegExp(r'[\t\n\r\f\v]');
  static final _space = RegExp(r'\s+');
  static final _marks = RegExp(r'\p{M}', unicode: true);
  static final _markRun = RegExp(r'\p{M}{3,}', unicode: true);

  /// [raw] with whitespace (including tabs and line breaks) collapsed to single
  /// spaces, forbidden characters removed and the ends trimmed. Returns null
  /// when nothing is left, the result is over [maxLength] user-perceived
  /// characters or over `maxLength * 4` UTF-16 code units, or it has a run of
  /// three or more combining marks (a stacked-accent attack).
  static String? sanitise(String raw, {required int maxLength}) {
    final cleaned = raw
        .replaceAll(_breaks, ' ')
        .replaceAll(_forbidden, '')
        .replaceAll(_ignorable, '')
        .replaceAll(_space, ' ')
        .trim();
    if (cleaned.isEmpty || cleaned.length > maxLength * 4) return null;
    if (_markRun.hasMatch(cleaned)) return null;
    if (cleaned.characters.length > maxLength) return null;
    // A name that compares as nothing (only combining marks) cannot be told
    // apart from another such name.
    if (key(cleaned).isEmpty) return null;
    return cleaned;
  }

  static String? board(String raw) => sanitise(raw, maxLength: boardMaxLength);

  /// A member name, or null when it is empty, too long, or its [key] cannot
  /// be a `names/{key}` document id (see [isValidKey]).
  static String? member(String raw) {
    final name = sanitise(raw, maxLength: memberMaxLength);
    return name != null && isValidKey(key(name)) ? name : null;
  }

  /// Whether [key] can be a Firestore document id that the rules accept: not
  /// empty, at most 120 UTF-16 units (the rules' size()), no slash, not `.` or `..`,
  /// not of the reserved form `__x__`.
  static bool isValidKey(String key) =>
      key.isNotEmpty &&
      key.length <= 120 &&
      !key.contains('/') &&
      key != '.' &&
      key != '..' &&
      !RegExp(r'^__.*__$').hasMatch(key);

  /// The comparison key: NFKD-normalised with combining marks dropped (so NFC
  /// and NFD forms of an accented name match, "José" equals "Jose", and so
  /// does "Ana" with a hidden mark), forbidden
  /// characters dropped, lower-cased.
  static String key(String name) {
    final input = name.length > keyInputMax
        ? name.substring(0, keyInputMax)
        : name;
    final clean = unorm
        .nfkd(input.replaceAll(_breaks, ' '))
        .replaceAll(_forbidden, '')
        .replaceAll(_ignorable, '')
        .replaceAll(_marks, '')
        .replaceAll(_space, ' ')
        .trim();
    return clean.toLowerCase();
  }

  /// Whether [name] has the same [key] as one of [others]. Sanitising is not
  /// required on either side.
  static bool isTaken(String name, Iterable<String> others) {
    final k = key(name);
    return others.any((o) => key(o) == k);
  }
}
