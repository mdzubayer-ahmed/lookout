/// A price found in text: amount and 3-letter currency code.
typedef ParsedPrice = ({double value, String currency});

/// Reads prices out of visible page text. Pure Dart.
///
/// Accepts "$1,299.99", "CA$129", "C$ 79", "US$5", "129,99 $", "129.99 CAD".
/// A bare "$" means CAD (SPEC 4.1). Amounts outside (0, 100000) are ignored.
abstract final class PriceText {
  static final RegExp _price = RegExp(
    r'(?:(?<pc>CA\$|C\$|US\$|CAD|USD|EUR|GBP|\$|€|£)\s?'
    r'(?<pn>\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?))'
    r'|(?:(?<![\d.,])(?<sn>\d{1,3}(?:[.\s]\d{3})*,\d{2}|\d+(?:\.\d{1,2})?)'
    r'\s?(?<sc>\$|€|£|CAD|USD|EUR|GBP)(?![\w$]))',
  );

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
      raw = m.namedGroup('pn')!.replaceAll(',', '');
      symbol = prefix;
    } else {
      var s = m.namedGroup('sn')!;
      if (s.contains(',')) {
        s = s.replaceAll(RegExp(r'[.\s]'), '').replaceAll(',', '.');
      }
      raw = s;
      symbol = m.namedGroup('sc')!;
    }
    final v = double.tryParse(raw);
    if (v == null || !v.isFinite) return null;
    final cents = (v * 100).round();
    if (cents <= 0 || cents >= 100000 * 100) return null;
    return (value: cents / 100, currency: _code(symbol));
  }

  /// Like [findAll], with each price's [start, end) offsets in the text.
  static List<({ParsedPrice price, int start, int end})> findAllWithOffsets(
    String visibleText,
  ) => [
    for (final m in _price.allMatches(visibleText))
      if (_fromMatch(m) case final p?) (price: p, start: m.start, end: m.end),
  ];

  /// The first price in [text], or null.
  static ParsedPrice? parse(String text) {
    final all = findAll(text);
    return all.isEmpty ? null : all.first;
  }

  /// Every price in [visibleText], in reading order.
  static List<ParsedPrice> findAll(String visibleText) => [
    for (final m in _price.allMatches(visibleText)) ?_fromMatch(m),
  ];

  /// True only when [value] is written in [visibleText] as a price, to the
  /// cent. Guards against model or JSON-LD numbers the user cannot see.
  static bool appearsInPage(double value, String visibleText) {
    final cents = (value * 100).round();
    return findAll(visibleText).any((p) => (p.value * 100).round() == cents);
  }
}
