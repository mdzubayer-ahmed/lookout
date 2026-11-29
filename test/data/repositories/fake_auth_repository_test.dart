import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';

void main() {
  const email = 'ana@mun.ca';
  const pass = 'test-pass-1';

  test('signIn with the right password signs in and emits the user', () async {
    final repo = FakeAuthRepository(accounts: {email: pass});
    final states = repo.authStateChanges().take(2).toList();

    final user = await repo.signIn(' Ana@MUN.ca ', pass);

    expect(user.email, email);
    expect(repo.currentUser, user);
    expect(await states, [null, user]);
  });

  test('wrong password and unknown email fail the same way', () async {
    final repo = FakeAuthRepository(accounts: {email: pass});
    const failure = AuthFailure(AuthFailureKind.wrongCredentials);

    await expectLater(repo.signIn(email, 'nope-nope'), throwsA(failure));
    await expectLater(repo.signIn('who@mun.ca', pass), throwsA(failure));
    expect(repo.currentUser, isNull);
  });

  test('createAccount rejects a taken email and signs in a new one', () async {
    final repo = FakeAuthRepository(accounts: {email: pass});

    await expectLater(
      repo.createAccount(email, pass),
      throwsA(const AuthFailure(AuthFailureKind.emailInUse)),
    );
    final user = await repo.createAccount('new@mun.ca', pass);
    expect(repo.currentUser, user);
  });

  test(
    'reset completes for unknown emails but sends only to accounts',
    () async {
      final repo = FakeAuthRepository(accounts: {email: pass});

      await repo.sendPasswordReset('who@mun.ca');
      await repo.sendPasswordReset(email);

      expect(repo.sentResets, [email]);
    },
  );

  test('signOut clears the user; offline fails with network', () async {
    final repo = FakeAuthRepository(signedInEmail: email);
    expect(repo.currentUser?.email, email);

    await repo.signOut();
    expect(repo.currentUser, isNull);

    repo.offline = true;
    await expectLater(
      repo.signIn(email, pass),
      throwsA(const AuthFailure(AuthFailureKind.network)),
    );
  });
}
