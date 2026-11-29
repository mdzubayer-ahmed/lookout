import 'package:characters/characters.dart';

/// Board and member display names. Pure, so the Firestore repository (T12)
/// and the rules regex (T13) can mirror it.
class DisplayName {
  const DisplayName._();

  static const boardMaxLength = 60;
  static const memberMaxLength = 30;

  /// C0 and C1 controls, zero-width and direction marks (U+200B-U+200F),
  /// embeddings and overrides (U+202A-U+202E), isolates (U+2066-U+2069) and
  /// the byte order mark (U+FEFF).
  static final _forbidden = RegExp(
    r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F'
    r'\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]',
  );

  static final _space = RegExp(r'\s+');

  /// [raw] with forbidden characters removed, whitespace (including tabs and
  /// line breaks) collapsed to single spaces and the ends trimmed. Returns
  /// null when nothing is left or the result is over [maxLength]
  /// user-perceived characters.
  static String? sanitise(String raw, {required int maxLength}) {
    final cleaned = raw
        .replaceAll(_forbidden, '')
        .replaceAll(_space, ' ')
        .trim();
    if (cleaned.isEmpty || cleaned.characters.length > maxLength) return null;
    return cleaned;
  }

  static String? board(String raw) => sanitise(raw, maxLength: boardMaxLength);

  static String? member(String raw) =>
      sanitise(raw, maxLength: memberMaxLength);

  /// Whether [name] equals one of [others] ignoring case. Both should already
  /// be sanitised.
  static bool isTaken(String name, Iterable<String> others) {
    final key = name.toLowerCase();
    return others.any((o) => o.toLowerCase() == key);
  }
}
