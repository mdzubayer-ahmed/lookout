import 'models/check.dart';

/// The deal score of one watch (SPEC 4.3). Pure Dart; computed on every view
/// and check, never stored.
class DealScore {
  const DealScore._({
    required this.n,
    required this.windowDays,
    this.value,
    this.median,
    this.percentile,
    this.lowest,
    this.daysSinceLower = 0,
    this.belowMedianPct,
    this.isGoodDeal = false,
  });

  /// The score of [checks] (any order, any age, valued or not) at [now].
  factory DealScore.from(Iterable<Check> checks, DateTime now) {
    final valued = [
      for (final c in checks)
        if (c.value != null) c,
    ]..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
    final start = now.subtract(_window);
    final window = [
      for (final c in valued)
        if (!c.checkedAt.isBefore(start)) c,
    ];
    if (window.isEmpty) return const DealScore._(n: 0, windowDays: 1);

    final latest = window.last;
    final v = latest.value!;
    final n = window.length;
    // Whole cents (medians in half cents) keep every comparison exact.
    final cents = [for (final c in window) _cents(c.value!)]..sort();
    final mid = n ~/ 2;
    final medianHalfCents = n.isOdd
        ? cents[mid] * 2
        : cents[mid - 1] + cents[mid];
    final vCents = _cents(v);
    final below = cents.where((c) => c < vCents).length;

    // D is not limited to the window (SPEC 4.3): any earlier valued check.
    final earlierLower = [
      for (final c in valued)
        if (c != latest &&
            c.checkedAt.isBefore(latest.checkedAt) &&
            _cents(c.value!) < vCents)
          c.checkedAt,
    ];
    final since = earlierLower.isEmpty
        ? valued.first.checkedAt
        : earlierLower.last;

    return DealScore._(
      n: n,
      windowDays: _wholeDays(valued.first.checkedAt, now).clamp(1, 60),
      value: v,
      median: medianHalfCents / 200,
      percentile: 100 * below / n,
      lowest: cents.first / 100,
      daysSinceLower: _wholeDays(since, now),
      belowMedianPct: medianHalfCents == 0
          ? null
          : (100 * (medianHalfCents - 2 * vCents) / medianHalfCents).round(),
      isGoodDeal:
          medianHalfCents > 0 &&
          n >= minChecks &&
          below * 100 <= 20 * n &&
          vCents * 20 <= 9 * medianHalfCents,
    );
  }

  /// Checks needed before a deal is judged.
  static const minChecks = 7;

  static const _window = Duration(days: 60);

  static int _cents(double v) => (v * 100).round();

  /// floor((later - earlier) / 24 h) on UTC instants; never negative.
  static int _wholeDays(DateTime earlier, DateTime later) {
    final micros = later.difference(earlier).inMicroseconds;
    return micros <= 0 ? 0 : micros ~/ Duration.microsecondsPerDay;
  }

  /// n: checks with a value in the 60-day window (including the latest).
  final int n;

  /// N: min(60, whole days from the first check to now), at least 1.
  final int windowDays;

  /// v: the latest value, or null with no check in the window.
  final double? value;

  /// m: median of the window values.
  final double? median;

  /// p: 100 x (window values strictly below v) / n.
  final double? percentile;

  /// The smallest window value.
  final double? lowest;

  /// D: whole days since the latest earlier check below v, else since the
  /// first check.
  final int daysSinceLower;

  /// P: round(100 x (m - v) / m); negative above the median.
  final int? belowMedianPct;

  /// n >= 7 and p <= 20 and v <= 0.9 x m.
  final bool isGoodDeal;

  /// The "Why" sentence after "Why: ". [target] is set when the target is
  /// met; a good deal wins when both hold.
  String why({double? target}) {
    final p = belowMedianPct;
    if (isGoodDeal && p != null) {
      final first = daysSinceLower >= 7
          ? 'lowest price in $daysSinceLower days and '
          : '';
      return '$first$p% below the $windowDays-day median.';
    }
    if (target != null) return 'at or below your ${_price(target)} target.';
    if (n < minChecks || p == null) {
      return 'Not enough history yet ($n of $minChecks checks).';
    }
    if (p > 0) return '$p% below the $windowDays-day median.';
    if (p < 0) return '${-p}% above the $windowDays-day median.';
    return 'at the $windowDays-day median.';
  }

  /// The alert body, or null when neither a good deal nor [target] applies.
  String? notificationReason({double? target}) {
    final p = belowMedianPct;
    if (isGoodDeal && p != null) {
      final first = daysSinceLower >= 7
          ? 'Lowest in $daysSinceLower days, '
          : '';
      return '$first$p% below median';
    }
    if (target != null) return 'At or below your ${_price(target)} target';
    return null;
  }

  static String _price(double v) {
    final c = _cents(v);
    return c % 100 == 0 ? '\$${c ~/ 100}' : '\$${(c / 100).toStringAsFixed(2)}';
  }
}
