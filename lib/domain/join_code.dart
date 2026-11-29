import 'dart:math';

/// Board join codes (SPEC 4.6): 6 characters from A-Z and 2-9 without I, L, O,
/// shown XXX-XXX.
abstract final class JoinCode {
  static const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  /// A whole code inside other text, such as the share text.
  static final _embedded = RegExp(
    r'(?<![A-Z0-9])[A-HJKMNP-Z2-9]{3}-[A-HJKMNP-Z2-9]{3}(?![A-Z0-9])',
  );

  static final _valid = RegExp(r'^[A-HJKMNP-Z2-9]{3}-[A-HJKMNP-Z2-9]{3}$');

  /// A fresh random code, e.g. `K7P-29Q`.
  static String generate(Random random) {
    String part() => String.fromCharCodes([
      for (var i = 0; i < 3; i++)
        alphabet.codeUnitAt(random.nextInt(alphabet.length)),
    ]);
    return '${part()}-${part()}';
  }

  /// Upper-cases [input], drops spaces and dashes, and inserts the dash:
  /// "k7p29q" -> "K7P-29Q". Null when the result is not a valid code.
  static String? normalize(String input) {
    final embedded = _lastEmbedded(input);
    if (embedded != null) return embedded;
    final raw = input.toUpperCase().replaceAll(RegExp(r'[\s-]'), '');
    if (raw.length != 6) return null;
    final code = '${raw.substring(0, 3)}-${raw.substring(3)}';
    return isValid(code) ? code : null;
  }

  /// The last XXX-XXX token of [input], so a pasted
  /// `Join my Lookout board "<name>" with code K7P-29Q.` gives K7P-29Q.
  static String? _lastEmbedded(String input) {
    final matches = _embedded.allMatches(input.toUpperCase());
    return matches.isEmpty ? null : matches.last.group(0);
  }

  static bool isValid(String code) => _valid.hasMatch(code);

  /// As the user types: upper-case, keep only code characters, add the dash
  /// after the third (at most 6 characters).
  static String format(String input) {
    final embedded = _lastEmbedded(input);
    if (embedded != null) return embedded;
    final raw = input
        .toUpperCase()
        .split('')
        .where(alphabet.contains)
        .take(6)
        .join();
    return raw.length <= 3 ? raw : '${raw.substring(0, 3)}-${raw.substring(3)}';
  }
}
