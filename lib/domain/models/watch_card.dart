import 'condition.dart';
import 'enums.dart';
import 'watch_draft.dart';

/// The fields of the New watch card (SPEC screen 3).
enum CardField { type, title, link, conditionKind, threshold }

/// A watch card as the user edits it: any field may still be blank. It never
/// holds the request text (ADR-0003). A valid card becomes a [WatchDraft].
class WatchCard {
  const WatchCard({
    this.type,
    this.title,
    this.link,
    this.conditionKind,
    this.threshold,
    this.currency = 'CAD',
  });

  final WatchType? type;
  final String? title;
  final String? link;
  final ConditionKind? conditionKind;

  /// Target value; only meaningful for [ConditionKind.belowTarget].
  final double? threshold;

  /// 3-letter currency code; CAD by default (SPEC 4.1).
  final String currency;

  /// Copy with some fields replaced. Each argument is a thunk so a field can
  /// be set to null: `copyWith(title: () => null)`.
  WatchCard copyWith({
    WatchType? Function()? type,
    String? Function()? title,
    String? Function()? link,
    ConditionKind? Function()? conditionKind,
    double? Function()? threshold,
    String? currency,
  }) => WatchCard(
    type: type == null ? this.type : type(),
    title: title == null ? this.title : title(),
    link: link == null ? this.link : link(),
    conditionKind: conditionKind == null ? this.conditionKind : conditionKind(),
    threshold: threshold == null ? this.threshold : threshold(),
    currency: currency ?? this.currency,
  );

  /// True when [field] has no value yet.
  bool isBlank(CardField field) => switch (field) {
    CardField.type => type == null,
    CardField.title => title == null || title!.trim().isEmpty,
    CardField.link => link == null || link!.trim().isEmpty,
    CardField.conditionKind => conditionKind == null,
    CardField.threshold => threshold == null,
  };

  /// The draft for a card already checked by the validator.
  WatchDraft toDraft() => WatchDraft(
    type: type!,
    title: title!.trim(),
    sourceUrl: link!.trim(),
    condition: Condition(
      kind: conditionKind!,
      threshold: conditionKind == ConditionKind.belowTarget ? threshold : null,
      currency: currency,
    ),
  );

  @override
  bool operator ==(Object other) =>
      other is WatchCard &&
      other.type == type &&
      other.title == title &&
      other.link == link &&
      other.conditionKind == conditionKind &&
      other.threshold == threshold &&
      other.currency == currency;

  @override
  int get hashCode =>
      Object.hash(type, title, link, conditionKind, threshold, currency);

  @override
  String toString() => 'WatchCard(${type?.name}, ${conditionKind?.name})';
}
