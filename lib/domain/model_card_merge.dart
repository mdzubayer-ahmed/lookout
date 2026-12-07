import 'models/enums.dart';
import 'models/watch_card.dart';

/// How the on-device model's classification and the Tier 0 card become one
/// card (owner go on issue #67, option (c), 2026-12-07). Pure Dart.
///
/// The model reads every request and answers `watch_type` and
/// `condition_kind`. FunctionGemma 270M often answers only the kind (B53
/// eval), so the type is derived from the kind. A keyword the quick rules
/// matched still wins when the model disagrees with it.
abstract final class ModelCardMerge {
  /// The type a condition kind belongs to. Below target and good deal fit
  /// price and tickets; [hint] (the Tier 0 type) picks between them.
  static WatchType typeOf(ConditionKind kind, {WatchType? hint}) =>
      switch (kind) {
        ConditionKind.backInStock => WatchType.stock,
        ConditionKind.pageChange => WatchType.page,
        ConditionKind.onSale => WatchType.tickets,
        ConditionKind.belowTarget || ConditionKind.goodDeal =>
          hint == WatchType.tickets ? WatchType.tickets : WatchType.price,
      };

  /// Fills a missing model type from the model's kind.
  static WatchCard withDerivedType(WatchCard model, {WatchType? hint}) {
    final kind = model.conditionKind;
    if (model.type != null || kind == null) return model;
    return model.copyWith(type: () => typeOf(kind, hint: hint));
  }

  /// The final card from the Tier 0 card [tier0] and the screened model
  /// card [model] (title and threshold already filled only where Tier 0
  /// left them blank).
  ///
  /// [kindByKeyword] says a word in the request chose Tier 0's kind; then
  /// the model may not change it, only a default kind.
  static ({WatchCard card, bool modelDecided}) merge(
    WatchCard tier0,
    WatchCard model, {
    bool kindByKeyword = false,
  }) {
    final m = withDerivedType(model, hint: tier0.type);
    final keywordType = tier0.type;
    final type = keywordType ?? m.type;
    if (type == null) return (card: m, modelDecided: false);

    // A number written in the request means "below target" (Tier 0 reads
    // it; the model never invents one).
    final threshold = tier0.threshold ?? m.threshold;
    final tier0Kind = tier0.conditionKind;
    final modelKind = m.conditionKind;
    final allowed = type.allowedConditions;
    ConditionKind kind;
    var modelDecided = keywordType == null;
    if (tier0Kind == ConditionKind.belowTarget) {
      kind = ConditionKind.belowTarget;
      modelDecided = modelDecided || modelKind == kind;
    } else if (kindByKeyword && tier0Kind != null) {
      // A word in the request chose the kind ("go on sale", "cheaper").
      kind = tier0Kind;
      modelDecided = modelDecided || modelKind == kind;
    } else if (modelKind != null &&
        allowed.contains(modelKind) &&
        (modelKind != ConditionKind.belowTarget ||
            threshold != null ||
            keywordType == null)) {
      // The model may choose among the kinds this type allows (for tickets:
      // on sale or a good deal). A target with no number written is kept
      // only when the model alone typed the card: the card then asks the
      // user for the number ("Fill this in").
      kind = modelKind;
      modelDecided = true;
    } else if (tier0Kind != null && allowed.contains(tier0Kind)) {
      // The keyword wins over a conflicting model kind.
      kind = tier0Kind;
    } else {
      kind = _defaultKind(type, hasNumber: threshold != null);
    }

    final card = WatchCard(
      type: type,
      title: tier0.isBlank(CardField.title) ? m.title : tier0.title,
      link: tier0.link,
      conditionKind: kind,
      threshold: kind == ConditionKind.belowTarget ? threshold : null,
      currency: m.currency,
    );
    return (card: card, modelDecided: modelDecided);
  }

  static ConditionKind _defaultKind(
    WatchType type, {
    required bool hasNumber,
  }) => switch (type) {
    WatchType.price =>
      hasNumber ? ConditionKind.belowTarget : ConditionKind.goodDeal,
    WatchType.tickets =>
      hasNumber ? ConditionKind.belowTarget : ConditionKind.onSale,
    WatchType.stock => ConditionKind.backInStock,
    WatchType.page => ConditionKind.pageChange,
  };
}
