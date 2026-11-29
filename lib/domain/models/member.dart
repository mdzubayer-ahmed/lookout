enum MemberRole { owner, member }

/// A member record of a board (`boards/{bid}/members/{uid}`). [name] is the
/// board nickname; emails are never shown to other members (SPEC 4.6).
class Member {
  const Member({
    required this.uid,
    required this.name,
    required this.role,
    required this.code,
    required this.joinedAt,
  });

  final String uid;

  /// 1-30 chars.
  final String name;
  final MemberRole role;

  /// The join code the member used (the board's code for the owner).
  final String code;
  final DateTime joinedAt;

  bool get isOwner => role == MemberRole.owner;

  @override
  bool operator ==(Object other) =>
      other is Member &&
      other.uid == uid &&
      other.name == name &&
      other.role == role &&
      other.code == code &&
      other.joinedAt == joinedAt;

  @override
  int get hashCode => Object.hash(uid, name, role, code, joinedAt);

  @override
  String toString() => 'Member($uid, $name, ${role.name})';
}
