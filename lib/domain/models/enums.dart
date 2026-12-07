/// What a watch reads (SPEC 4.1).
enum WatchType { price, tickets, stock, page }

/// When a watch alerts (SPEC 4.1, 4.5).
enum ConditionKind { belowTarget, goodDeal, backInStock, onSale, pageChange }

/// Where the value was found (PLAN section 2).
enum SourceKind {
  ticketmaster,
  jsonld,
  microdata,
  locator;

  /// The shop's own machine-readable product data (JSON-LD, microdata or
  /// meta tags). Code reads these values straight from the page html, so a
  /// value from here is real even when the page only draws it with
  /// JavaScript and the number is not in the visible text (owner decision
  /// 2026-12-07, ADR-0001 amendment). The model still only picks among
  /// numbered candidates; it never writes a number.
  bool get isStructured =>
      this == SourceKind.jsonld || this == SourceKind.microdata;
}

/// Lifecycle of a watch. Paused watches are not checked.
enum WatchStatus { active, paused, needsAttention }

extension WatchTypeConditions on WatchType {
  /// Alert kinds a watch of this type may use (SPEC 4.1).
  List<ConditionKind> get allowedConditions => switch (this) {
    WatchType.price => const [
      ConditionKind.belowTarget,
      ConditionKind.goodDeal,
    ],
    WatchType.tickets => const [
      ConditionKind.onSale,
      ConditionKind.belowTarget,
      ConditionKind.goodDeal,
    ],
    WatchType.stock => const [ConditionKind.backInStock],
    WatchType.page => const [ConditionKind.pageChange],
  };

  /// Price and ticket watches have a numeric series and a chart.
  bool get hasChart => this == WatchType.price || this == WatchType.tickets;
}

extension ConditionKindType on ConditionKind {
  /// The watch type a kind alone points to, used when the model names a kind
  /// but no type (issue #67, ADR-0001 addendum 2026-12-07). Each implied type
  /// allows the kind; tickets also allow belowTarget and goodDeal, but a kind
  /// alone does not say "tickets", so those map to price.
  WatchType get impliedType => switch (this) {
    ConditionKind.belowTarget => WatchType.price,
    ConditionKind.goodDeal => WatchType.price,
    ConditionKind.backInStock => WatchType.stock,
    ConditionKind.onSale => WatchType.tickets,
    ConditionKind.pageChange => WatchType.page,
  };
}
