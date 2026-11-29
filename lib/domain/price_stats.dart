/// Median of [values] (even count: mean of the two middle values), or null
/// when empty. SPEC 4.3; the full deal score arrives with T05.
double? medianOf(Iterable<double> values) {
  final sorted = values.toList()..sort();
  if (sorted.isEmpty) return null;
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : (sorted[mid - 1] + sorted[mid]) / 2;
}
