import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/repositories/firebase_auth_repository.dart';
import 'package:lookout/data/services/auth_service.dart';
import 'package:lookout/domain/models/auth_user.dart';

class _Service implements AuthService {
  String? code;
  int resets = 0;
  final _users = StreamController<AuthUser?>.broadcast();

  Never _fail() => throw FirebaseAuthException(
    code: code!,
    message: 'RAW FIREBASE MESSAGE with internals',
  );

  @override
  Stream<AuthUser?> authStateChanges() => _users.stream;

  @override
  AuthUser? get currentUser => null;

  @override
  Future<AuthUser> signIn(String email, String password) async =>
      code == null ? const AuthUser(uid: 'u', email: 'a@b.c') : _fail();

  @override
  Future<AuthUser> createAccount(String email, String password) async =>
      code == null ? const AuthUser(uid: 'u', email: 'a@b.c') : _fail();

  @override
  Future<void> sendPasswordReset(String email) async {
    resets++;
    if (code != null) _fail();
  }

  @override
  Future<void> signOut() async {}
}

void main() {
  const cases = <String, AuthFailureKind>{
    'user-not-found': AuthFailureKind.wrongCredentials,
    'wrong-password': AuthFailureKind.wrongCredentials,
    'invalid-credential': AuthFailureKind.wrongCredentials,
    'invalid-email': AuthFailureKind.wrongCredentials,
    'too-many-requests': AuthFailureKind.tooManyRequests,
    'user-disabled': AuthFailureKind.unknown,
    'operation-not-allowed': AuthFailureKind.unknown,
  };
  late _Service service;
  late FirebaseAuthRepository repo;
  setUp(() {
    service = _Service();
    repo = FirebaseAuthRepository(service);
  });

  for (final e in cases.entries) {
    test('signIn ${e.key} is ${e.value.name}', () async {
      service.code = e.key;
      await expectLater(
        repo.signIn('a@b.c', 'pw'),
        throwsA(AuthFailure(e.value)),
      );
    });
  }

  test('createAccount email-already-in-use is emailInUse', () async {
    service.code = 'email-already-in-use';
    await expectLater(
      repo.createAccount('a@b.c', 'pw'),
      throwsA(const AuthFailure(AuthFailureKind.emailInUse)),
    );
  });

  test('weak-password is its own failure kind', () async {
    service.code = 'weak-password';
    await expectLater(
      repo.createAccount('a@b.c', 'pw'),
      throwsA(const AuthFailure(AuthFailureKind.weakPassword)),
    );
  });

  test('network-request-failed is network', () async {
    service.code = 'network-request-failed';
    await expectLater(
      repo.signIn('a@b.c', 'pw'),
      throwsA(const AuthFailure(AuthFailureKind.network)),
    );
  });

  test(
    'an unknown code is generic and the raw message never escapes',
    () async {
      service.code = 'something-new';
      Object? caught;
      try {
        await repo.signIn('a@b.c', 'pw');
      } on Object catch (e) {
        caught = e;
      }
      expect(caught, const AuthFailure(AuthFailureKind.unknown));
      expect('$caught', isNot(contains('RAW')));
      expect('$caught', isNot(contains('internals')));
    },
  );

  test('a non-Firebase error is generic too', () async {
    final r = FirebaseAuthRepository(_Throwing());
    await expectLater(
      r.signIn('a@b.c', 'pw'),
      throwsA(const AuthFailure(AuthFailureKind.unknown)),
    );
  });

  test('sendPasswordReset swallows user-not-found only', () async {
    service.code = 'user-not-found';
    await repo.sendPasswordReset('x@y.z');
    expect(service.resets, 1);
    service.code = 'network-request-failed';
    await expectLater(
      repo.sendPasswordReset('x@y.z'),
      throwsA(const AuthFailure(AuthFailureKind.network)),
    );
  });
}

class _Throwing extends _Service {
  @override
  Future<AuthUser> signIn(String email, String password) async =>
      throw StateError('boom');
}
