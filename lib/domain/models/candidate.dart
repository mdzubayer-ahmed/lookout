import 'enums.dart';
import 'locator.dart';

/// One value found on a page, shown numbered on Confirm value (SPEC 2.4).
///
/// Only [sourceKind] and [locator] are saved with a watch. [context],
/// [wasValue] and [detail] are display text from the page: never stored and
/// never synced (ADR-0003). Re-find (D32) may give the ON-DEVICE model each
/// numbered candidate's [value] and its [context], cut to 60 chars,
/// stripped of control and bidi characters and quoted as data; it never
/// leaves the phone and never acts as an instruction (ADR-0001).
class Candidate {
  const Candidate({
    required this.number,
    required this.value,
    required this.currency,
    required this.sourceKind,
    required this.locator,
    required this.context,
    this.inStock,
    this.wasValue,
    this.detail,
    this.inPage = true,
  });

  /// 1-based, shown as "1.", "2.".
  final int number;

  /// Price or ticket price, or null for stock and page candidates.
  final double? value;
  final String currency;
  final bool? inStock;
  final SourceKind sourceKind;
  final Locator locator;

  /// At most 60 chars of nearby visible text, with bidi and control
  /// characters removed.
  final String context;

  /// A struck-through earlier price the page shows, if any.
  final double? wasValue;

  /// Extra line such as "In stock · Ships to NL", if the page shows one.
  final String? detail;

  /// The value is written in the page text (`PriceText.appearsInPage`). A
  /// candidate where this is false is never highlighted or offered.
  final bool inPage;

  Candidate copyWith({int? number, bool? inPage}) => Candidate(
    number: number ?? this.number,
    value: value,
    currency: currency,
    sourceKind: sourceKind,
    locator: locator,
    context: context,
    inStock: inStock,
    wasValue: wasValue,
    detail: detail,
    inPage: inPage ?? this.inPage,
  );

  /// The same candidate without its price: a stock reading whose price is not
  /// written in the page.
  Candidate withoutValue() => Candidate(
    number: number,
    value: null,
    currency: currency,
    sourceKind: sourceKind,
    locator: locator,
    context: context,
    inStock: inStock,
    wasValue: null,
    detail: detail,
    inPage: inPage,
  );

  @override
  bool operator ==(Object other) =>
      other is Candidate &&
      other.number == number &&
      other.value == value &&
      other.currency == currency &&
      other.inStock == inStock &&
      other.sourceKind == sourceKind &&
      other.locator == locator &&
      other.context == context &&
      other.wasValue == wasValue &&
      other.detail == detail &&
      other.inPage == inPage;

  @override
  int get hashCode => Object.hash(
    number,
    value,
    currency,
    inStock,
    sourceKind,
    locator,
    context,
    wasValue,
    detail,
    inPage,
  );

  @override
  String toString() => 'Candidate($number, $value $currency, $sourceKind)';
}
