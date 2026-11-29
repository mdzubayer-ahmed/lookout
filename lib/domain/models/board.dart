/// A shared board (PLAN section 2, `boards/{bid}`). Counts of members and
/// targets are computed, never stored (SPEC 4.6).
class Board {
  const Board({
    required this.id,
    required this.name,
    required this.ownerId,
    required this.joinCode,
    required this.createdAt,
  });

  final String id;

  /// 1-60 chars.
  final String name;
  final String ownerId;

  /// XXX-XXX, see [JoinCode]. Unchanged in v1.
  final String joinCode;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      other is Board &&
      other.id == id &&
      other.name == name &&
      other.ownerId == ownerId &&
      other.joinCode == joinCode &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, name, ownerId, joinCode, createdAt);

  @override
  String toString() => 'Board($id, $name)';
}
