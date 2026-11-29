import 'enums.dart';

/// A watch's alert rule. [threshold] is set only for
/// [ConditionKind.belowTarget].
class Condition {
  const Condition({required this.kind, this.threshold, this.currency = 'CAD'});

  final ConditionKind kind;

  /// Target value in (0, 100000), or null.
  final double? threshold;

  /// 3-letter currency code; CAD by default (SPEC 4.1).
  final String currency;

  @override
  bool operator ==(Object other) =>
      other is Condition &&
      other.kind == kind &&
      other.threshold == threshold &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(kind, threshold, currency);

  @override
  String toString() => 'Condition(${kind.name}, $threshold $currency)';
}
