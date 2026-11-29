/// What a watch reads (SPEC 4.1).
enum WatchType { price, tickets, stock, page }

/// When a watch alerts (SPEC 4.1, 4.5).
enum ConditionKind { belowTarget, goodDeal, backInStock, onSale, pageChange }

/// Where the value was found (PLAN section 2).
enum SourceKind { ticketmaster, jsonld, microdata, locator }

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
