/// A price found in text: amount and 3-letter currency code.
typedef ParsedPrice = ({double value, String currency});

/// Reads prices out of visible page text. Pure Dart.
///
/// Accepts "$1,299.99", "CA$129", "C$ 79", "US$5", "129,99 $", "129.99 CAD".
/// A bare "$" means CAD (SPEC 4.1). Amounts outside (0, 100000) are ignored.
abstract final class PriceText {
  // Every repetition is bounded so a hostile run such as "111 111 111 ..."
  // is scanned in linear time (SEC-1).
  static final RegExp _price = RegExp(
    r'(?:(?<pc>CA\$|C\$|US\$|CAD|USD|EUR|GBP|\$|€|£)\s?'
    r'(?<pn>\d{1,3}(?:\s\d{3}){0,4},\d{2}(?!\d)'
    r'|\d{1,3}(?:,\d{3}){1,5}(?:\.\d{1,2})?|\d{1,12}(?:\.\d{1,2})?))'
    r'|(?:(?<![\d.,])'
    r'(?<sn>\d{1,3}(?:[.\s]\d{3}){0,4},\d{2}|\d{1,3}(?:\s\d{3}){1,4}'
    r'|\d{1,12}(?:\.\d{1,2})?)'
    r'\s?(?<sc>\$|€|£|CAD|USD|EUR|GBP)(?![\w$]))',
  );

  static final RegExp _commaDecimal = RegExp(r'^\d{1,3}(?:\s\d{3})*,\d{2}$');
  static final RegExp _groupSeparator = RegExp(r'[.\s]');

  /// Reads a typed amount: "1,299", "1,299.99", "1.299,99", "12,50", "12.5".
  /// A comma is a decimal point only when exactly 1-2 digits follow it at the
  /// end and it is the only separator kind; otherwise it groups thousands.
  /// One dot followed by exactly 3 digits ("1.299") is a thousands dot. A dot after a comma is the decimal point, and the reverse. Returns null
  /// when the text is not a number. The range is not checked here.
  static double? parseAmount(String text) {
    var s = text.replaceAll(RegExp(r'[\s$€£]'), '');
    if (s.isEmpty || s.length > 20) return null;
    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');
    if (lastDot >= 0 && lastComma >= 0) {
      final decimalIsComma = lastComma > lastDot;
      s = decimalIsComma
          ? s.replaceAll('.', '').replaceAll(',', '.')
          : s.replaceAll(',', '');
    } else if (lastComma >= 0) {
      s = RegExp(r'^\d+,\d{1,2}$').hasMatch(s)
          ? s.replaceAll(',', '.')
          : s.replaceAll(',', '');
    } else if (lastDot >= 0 &&
        (s.indexOf('.') != lastDot ||
            RegExp(r'^\d{1,3}\.\d{3}$').hasMatch(s))) {
      // Several dots, or one dot and exactly 3 digits: thousands separators.
      s = s.replaceAll('.', '');
    }
    if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(s)) return null;
    final v = double.tryParse(s);
    return v != null && v.isFinite ? v : null;
  }

  /// Longest text a single call scans; longer input is cut (SEC-1).
  static const maxScan = 4 * 1024 * 1024;

  /// [value] in whole cents, or null if it is not finite or outside
  /// (0, 100000). Checked before multiplying so no value can overflow.
  static int? toCents(double value) {
    if (!value.isFinite || value <= 0 || value >= 100000) return null;
    final cents = (value * 100).round();
    return cents > 0 ? cents : null;
  }

  static String _code(String symbol) => switch (symbol) {
    'US\$' || 'USD' => 'USD',
    '€' || 'EUR' => 'EUR',
    '£' || 'GBP' => 'GBP',
    _ => 'CAD',
  };

  static ParsedPrice? _fromMatch(RegExpMatch m) {
    final prefix = m.namedGroup('pc');
    final String raw;
    final String symbol;
    if (prefix != null) {
      final n = m.namedGroup('pn')!;
      raw = _commaDecimal.hasMatch(n)
          ? n.replaceAll(_groupSeparator, '').replaceAll(',', '.')
          : n.replaceAll(',', '');
      symbol = prefix;
    } else {
      var s = m.namedGroup('sn')!;
      if (s.contains(',')) {
        s = s.replaceAll(_groupSeparator, '').replaceAll(',', '.');
      } else if (RegExp(r'\s').hasMatch(s)) {
        s = s.replaceAll(_groupSeparator, '');
      }
      raw = s;
      symbol = m.namedGroup('sc')!;
    }
    final v = double.tryParse(raw);
    final cents = v == null ? null : toCents(v);
    if (cents == null) return null;
    return (value: cents / 100, currency: _code(symbol));
  }

  static String _bounded(String t) =>
      t.length <= maxScan ? t : t.substring(0, maxScan);

  /// Like [findAll], with each price's [start, end) offsets in the text.
  static List<({ParsedPrice price, int start, int end})> findAllWithOffsets(
    String visibleText,
  ) => [
    for (final m in _price.allMatches(_bounded(visibleText)))
      if (_fromMatch(m) case final p?) (price: p, start: m.start, end: m.end),
  ];

  /// The first price in [text], or null.
  static ParsedPrice? parse(String text) {
    final all = findAll(text);
    return all.isEmpty ? null : all.first;
  }

  /// Every price in [visibleText], in reading order.
  static List<ParsedPrice> findAll(String visibleText) => [
    for (final m in _price.allMatches(_bounded(visibleText))) ?_fromMatch(m),
  ];

  /// The set of every price in [visibleText], in whole cents. Build it once
  /// per page and test candidates with [Set.contains].
  static Set<int> centsIn(String visibleText) => {
    for (final m in _price.allMatches(_bounded(visibleText)))
      if (_fromMatch(m) case final p?) toCents(p.value)!,
  };

  /// True only when [value] is written in [visibleText] as a price, to the
  /// cent. Guards against model or JSON-LD numbers the user cannot see.
  /// For many values, build [centsIn] once instead.
  static bool appearsInPage(double value, String visibleText) {
    final cents = toCents(value);
    return cents != null && centsIn(visibleText).contains(cents);
  }
}
