import 'package:firebase_auth/firebase_auth.dart';

import '../../domain/models/auth_user.dart';
import '../services/auth_service.dart';
import 'auth_repository.dart';

/// [AuthRepository] on Firebase Auth (through [AuthService]). Firebase error
/// codes become [AuthFailure]s; the SDK's own messages never leave here.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._service);

  final AuthService _service;

  @override
  Stream<AuthUser?> authStateChanges() => _service.authStateChanges();

  @override
  AuthUser? get currentUser => _service.currentUser;

  @override
  Future<AuthUser> signIn(String email, String password) =>
      _guard(() => _service.signIn(email.trim(), password));

  @override
  Future<AuthUser> createAccount(String email, String password) =>
      _guard(() => _service.createAccount(email.trim(), password));

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _service.sendPasswordReset(email.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return;
      throw _map(e);
    } on Object {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
  }

  @override
  Future<void> signOut() => _guard(_service.signOut);

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on FirebaseAuthException catch (e) {
      throw _map(e);
    } on Object {
      throw const AuthFailure(AuthFailureKind.unknown);
    }
  }

  static AuthFailure _map(FirebaseAuthException e) => switch (e.code) {
    'user-not-found' ||
    'wrong-password' ||
    'invalid-credential' ||
    'invalid-email' => const AuthFailure(AuthFailureKind.wrongCredentials),
    'email-already-in-use' => const AuthFailure(AuthFailureKind.emailInUse),
    'weak-password' => const AuthFailure(AuthFailureKind.weakPassword),
    'network-request-failed' => const AuthFailure(AuthFailureKind.network),
    'too-many-requests' => const AuthFailure(AuthFailureKind.tooManyRequests),
    _ => const AuthFailure(AuthFailureKind.unknown),
  };
}
