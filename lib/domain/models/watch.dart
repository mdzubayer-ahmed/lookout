import 'condition.dart';
import 'enums.dart';
import 'locator.dart';

/// A watch card the user saved (PLAN section 2, `users/{uid}/watches`).
class Watch {
  const Watch({
    required this.id,
    required this.type,
    required this.title,
    required this.sourceUrl,
    required this.sourceKind,
    required this.locator,
    required this.condition,
    required this.status,
    required this.createdAt,
    this.lastCheckedAt,
    this.lastValue,
    this.lastInStock,
    this.lastChangedAt,
    this.statusBeforePause,
  });

  final String id;
  final WatchType type;

  /// 1-80 chars.
  final String title;

  /// https link; never changes.
  final String sourceUrl;
  final SourceKind sourceKind;
  final Locator locator;
  final Condition condition;
  final WatchStatus status;
  final DateTime createdAt;
  final DateTime? lastCheckedAt;
  final double? lastValue;
  final bool? lastInStock;

  /// Page watches: time of the last change.
  final DateTime? lastChangedAt;

  /// While paused: the status to restore on Resume (active or
  /// needsAttention), so pausing never clears Needs attention.
  final WatchStatus? statusBeforePause;

  /// The target is met now: a belowTarget watch whose latest value is at or
  /// below its threshold (SPEC 4.5).
  bool get targetMet {
    final t = condition.threshold;
    final v = lastValue;
    return condition.kind == ConditionKind.belowTarget &&
        t != null &&
        v != null &&
        v <= t;
  }

  /// [statusBeforePause], [lastValue] and [lastInStock] are thunks so they
  /// can be set back to null.
  Watch copyWith({
    String? title,
    Condition? condition,
    WatchStatus? status,
    WatchStatus? Function()? statusBeforePause,
    SourceKind? sourceKind,
    Locator? locator,
    DateTime? lastCheckedAt,
    double? Function()? lastValue,
    bool? Function()? lastInStock,
    DateTime? lastChangedAt,
  }) => Watch(
    id: id,
    type: type,
    title: title ?? this.title,
    sourceUrl: sourceUrl,
    sourceKind: sourceKind ?? this.sourceKind,
    locator: locator ?? this.locator,
    condition: condition ?? this.condition,
    status: status ?? this.status,
    createdAt: createdAt,
    lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
    lastValue: lastValue == null ? this.lastValue : lastValue(),
    lastInStock: lastInStock == null ? this.lastInStock : lastInStock(),
    lastChangedAt: lastChangedAt ?? this.lastChangedAt,
    statusBeforePause: statusBeforePause == null
        ? this.statusBeforePause
        : statusBeforePause(),
  );

  @override
  String toString() => 'Watch($id, ${type.name}, ${status.name})';
}
