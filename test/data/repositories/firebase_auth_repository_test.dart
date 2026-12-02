import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/repositories/firebase_auth_repository.dart';
import 'package:lookout/data/services/auth_service.dart';
import 'package:lookout/domain/models/auth_user.dart';

class _Service extends Fake implements AuthService {
  _Service(this.code);

  final String code;

  @override
  Future<AuthUser> createAccount(String email, String password) =>
      throw FirebaseAuthException(code: code);
}

void main() {
  test('weak-password becomes AuthFailureKind.weakPassword', () async {
    final repo = FirebaseAuthRepository(_Service('weak-password'));
    await expectLater(
      repo.createAccount('a@mun.ca', '123456'),
      throwsA(const AuthFailure(AuthFailureKind.weakPassword)),
    );
  });

  test('email-already-in-use keeps its own kind', () async {
    final repo = FirebaseAuthRepository(_Service('email-already-in-use'));
    await expectLater(
      repo.createAccount('a@mun.ca', 'abcdef'),
      throwsA(const AuthFailure(AuthFailureKind.emailInUse)),
    );
  });
}
