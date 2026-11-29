/// The signed-in account, as the app sees it. No tokens, no password.
class AuthUser {
  const AuthUser({required this.uid, required this.email});

  final String uid;
  final String email;

  @override
  bool operator ==(Object other) =>
      other is AuthUser && other.uid == uid && other.email == email;

  @override
  int get hashCode => Object.hash(uid, email);

  @override
  String toString() => 'AuthUser($uid)';
}
