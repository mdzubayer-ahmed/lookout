import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../domain/models/auth_user.dart';
import 'auth_repository.dart';

/// In-memory [AuthRepository] for tests and the fake-data build.
///
/// Accounts live only in memory and are never logged or printed.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    Map<String, String> accounts = const {},
    String? signedInEmail,
    this.latency = Duration.zero,
  }) {
    accounts.forEach(_addAccount);
    if (signedInEmail != null) {
      final key = _normalize(signedInEmail);
      _addAccount(key, _accounts[key]?.password ?? '');
      _current = _accounts[key]!.user;
    }
  }

  /// Delay before each call completes, to show loading states.
  final Duration latency;

  /// When true every call fails with [AuthFailureKind.network].
  bool offline = false;

  /// When set, every call fails with this kind (a test hook; null = no failure).
  @visibleForTesting
  AuthFailureKind? failWith;

  /// Emails a reset was sent to (only for accounts that exist).
  final List<String> sentResets = [];

  final Map<String, _Account> _accounts = {};
  final StreamController<AuthUser?> _changes =
      StreamController<AuthUser?>.broadcast();
  AuthUser? _current;
  int _nextUid = 1;

  static String _normalize(String email) => email.trim().toLowerCase();

  void _addAccount(String email, String password) {
    final key = _normalize(email);
    _accounts[key] = _Account(
      AuthUser(uid: 'fake-uid-${_nextUid++}', email: key),
      password,
    );
  }

  void _setCurrent(AuthUser? user) {
    _current = user;
    _changes.add(user);
  }

  Future<void> _call() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (offline) throw const AuthFailure(AuthFailureKind.network);
    final kind = failWith;
    if (kind != null) throw AuthFailure(kind);
  }

  @override
  Stream<AuthUser?> authStateChanges() {
    // Subscribe to changes in the same tick as the listen, so a change made
    // right after listening is never missed.
    StreamSubscription<AuthUser?>? changes;
    late final StreamController<AuthUser?> controller;
    controller = StreamController<AuthUser?>(
      onListen: () {
        controller.add(_current);
        changes = _changes.stream.listen(controller.add);
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  AuthUser? get currentUser => _current;

  @override
  Future<AuthUser> signIn(String email, String password) async {
    await _call();
    final account = _accounts[_normalize(email)];
    if (account == null || account.password != password) {
      throw const AuthFailure(AuthFailureKind.wrongCredentials);
    }
    _setCurrent(account.user);
    return account.user;
  }

  @override
  Future<AuthUser> createAccount(String email, String password) async {
    await _call();
    final key = _normalize(email);
    if (_accounts.containsKey(key)) {
      throw const AuthFailure(AuthFailureKind.emailInUse);
    }
    _addAccount(key, password);
    final user = _accounts[key]!.user;
    _setCurrent(user);
    return user;
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    await _call();
    final key = _normalize(email);
    if (_accounts.containsKey(key)) sentResets.add(key);
  }

  @override
  Future<void> signOut() async {
    await _call();
    _setCurrent(null);
  }

  Future<void> dispose() => _changes.close();
}

class _Account {
  _Account(this.user, this.password);

  final AuthUser user;
  final String password;
}
