/// One member's reading of a board target. At most one per member per target
/// per UTC day, never edited (SPEC 4.6).
class BoardCheck {
  const BoardCheck({
    required this.id,
    required this.targetId,
    required this.uid,
    required this.checkedAt,
    this.value,
    this.inStock,
  });

  /// `<uid>_<yyyy-MM-dd>`, see [idFor].
  final String id;
  final String targetId;
  final String uid;
  final DateTime checkedAt;

  /// In (0, 100000), or null when not on sale / out of stock.
  final double? value;
  final bool? inStock;

  /// The UTC calendar day of [checkedAt] at midnight.
  DateTime get day => dayOf(checkedAt);

  /// The check id for [uid] at instant [at]: the UTC date, so the day rolls
  /// over at 8:30 p.m. in St. John's in winter.
  static String idFor(String uid, DateTime at) => '${uid}_${dayKey(at)}';

  /// `yyyy-MM-dd` of the UTC date of [at].
  static String dayKey(DateTime at) {
    final u = at.toUtc();
    final m = u.month.toString().padLeft(2, '0');
    final d = u.day.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}-$m-$d';
  }

  /// Midnight UTC of the UTC date of [at].
  static DateTime dayOf(DateTime at) {
    final u = at.toUtc();
    return DateTime.utc(u.year, u.month, u.day);
  }

  @override
  bool operator ==(Object other) =>
      other is BoardCheck &&
      other.id == id &&
      other.targetId == targetId &&
      other.uid == uid &&
      other.checkedAt == checkedAt &&
      other.value == value &&
      other.inStock == inStock;

  @override
  int get hashCode => Object.hash(id, targetId, uid, checkedAt, value, inStock);

  @override
  String toString() => 'BoardCheck($id, $targetId, $value)';
}
