import 'package:cloud_firestore/cloud_firestore.dart';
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
  /// [clearLocalData] replaces the default Firestore cache wipe (tests).
  FirebaseAuthService(
    this._auth, {
    FirebaseFirestore? firestore,
    Future<void> Function()? clearLocalData,
  }) : _clearLocalData =
           clearLocalData ??
           (firestore == null ? null : () => wipeFirestoreCache(firestore));

  final FirebaseAuth _auth;
  final Future<void> Function()? _clearLocalData;

  /// Stops [firestore] and deletes its on-disk cache, so the next account on
  /// this phone cannot read the last user's cached watches. clearPersistence
  /// is only allowed after terminate.
  static Future<void> wipeFirestoreCache(FirebaseFirestore firestore) async {
    await firestore.terminate();
    await firestore.clearPersistence();
  }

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
  Future<void> signOut() async {
    await _auth.signOut();
    // A failed wipe must not leave the user signed in or stop the sign-out.
    try {
      await _clearLocalData?.call();
    } on Object {
      // Best effort: the cache is also keyed by the signed-out rules.
    }
  }
}
