/// One reading of a watch. Never updated; deleted only with its watch.
class Check {
  const Check({
    required this.id,
    required this.watchId,
    required this.checkedAt,
    this.value,
    this.inStock,
    this.hash,
  });

  final String id;
  final String watchId;
  final DateTime checkedAt;

  /// Price or lowest ticket price in (0, 100000), or null.
  final double? value;

  /// In stock / on sale at this check, when the page shows it.
  final bool? inStock;

  /// SHA-256 of the watched section (page watches), 64 hex chars.
  final String? hash;

  @override
  String toString() => 'Check($id, $watchId, $value, $checkedAt)';
}
