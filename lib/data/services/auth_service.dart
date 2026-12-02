import 'package:firebase_auth/firebase_auth.dart';

import '../../domain/models/auth_user.dart';

/// Thin wrapper over the Firebase Auth SDK: no mapping, no policy. It exists
/// so [FirebaseAuthRepository] can be tested without the SDK.
abstract class AuthService {
  Stream<AuthUser?> authStateChanges();
  AuthUser? get currentUser;
  Future<AuthUser> signIn(String email, String password);
  Future<AuthUser> createAccount(String email, String password);
  Future<void> sendPasswordReset(String email);
  Future<void> signOut();
}

/// [AuthService] on [FirebaseAuth]. Errors are [FirebaseAuthException]s.
class FirebaseAuthService implements AuthService {
  FirebaseAuthService(this._auth);

  final FirebaseAuth _auth;

  static AuthUser? _user(User? user) =>
      user == null ? null : AuthUser(uid: user.uid, email: user.email ?? '');

  @override
  Stream<AuthUser?> authStateChanges() => _auth.authStateChanges().map(_user);

  @override
  AuthUser? get currentUser => _user(_auth.currentUser);

  @override
  Future<AuthUser> signIn(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    return _user(cred.user) ?? (throw StateError('no user'));
  }

  @override
  Future<AuthUser> createAccount(String email, String password) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    return _user(cred.user) ?? (throw StateError('no user'));
  }

  @override
  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  @override
  Future<void> signOut() => _auth.signOut();
}
