import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/domain/models/auth_user.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/ui/sign_in/view_models/sign_in_view_model.dart';

void main() {
  weakPasswordTest();
  const email = 'ana@mun.ca';
  const pass = 'test-pass-1';

  late FakeAuthRepository auth;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuthRepository(accounts: {email: pass});
    container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(auth)],
    );
    addTearDown(container.dispose);
    // Keep the auto-dispose view model alive for the whole test.
    container.listen(signInViewModelProvider, (_, _) {});
  });

  SignInViewModel vm() => container.read(signInViewModelProvider.notifier);
  SignInState state() => container.read(signInViewModelProvider);

  void fill(String e, String p) {
    vm()
      ..setEmail(e)
      ..setPassword(p);
  }

  test('sign in succeeds, signs the user in and clears the password', () async {
    fill(email, pass);

    final future = vm().signIn();
    expect(state().busy, isTrue);
    expect(state().pending, SignInAction.signIn);

    expect(await future, isTrue);
    expect(auth.currentUser?.email, email);
    expect(state().busy, isFalse);
    expect(state().error, isNull);
    expect(state().password, isEmpty);
  });

  test('wrong password shows the SPEC error and stays signed out', () async {
    fill(email, 'wrong-pass');

    expect(await vm().signIn(), isFalse);
    expect(state().error, 'Wrong email or password.');
    expect(state().busy, isFalse);
    expect(auth.currentUser, isNull);
  });

  test('unknown email gets the same error as a wrong password', () async {
    fill('who@mun.ca', pass);

    await vm().signIn();
    expect(state().error, SignInCopy.wrongCredentials);
  });

  test('empty fields are rejected before calling the repository', () async {
    expect(await vm().signIn(), isFalse);
    expect(state().emailError, 'Enter your email');
    expect(state().passwordError, 'Password must be at least 6 characters');
    expect(state().busy, isFalse);
    expect(auth.currentUser, isNull);
  });

  test('a malformed email and a short password are rejected', () async {
    fill('ana-at-mun', '12345');

    expect(await vm().createAccount(), isFalse);
    expect(state().emailError, 'Enter a valid email');
    expect(state().passwordError, SignInCopy.shortPassword);
  });

  test('editing a field clears its validation error', () async {
    await vm().signIn();
    vm().setEmail('a');
    expect(state().emailError, isNull);
    expect(state().passwordError, isNotNull);
  });

  test('create account with a taken email shows the SPEC error', () async {
    fill(email, 'another-pass');

    expect(await vm().createAccount(), isFalse);
    expect(state().error, 'An account with this email already exists.');
  });

  test('create account with a new email signs in', () async {
    fill('new@mun.ca', pass);

    expect(await vm().createAccount(), isTrue);
    expect(auth.currentUser?.email, 'new@mun.ca');
  });

  test('offline shows the no-connection error', () async {
    auth.offline = true;
    fill(email, pass);

    await vm().signIn();
    expect(state().error, 'No connection. Try again.');
  });

  test('reset message is the same for known and unknown emails', () async {
    const message =
        'If an account exists for that email, a reset link is on its way.';

    vm().setEmail(email);
    await vm().resetPassword();
    final known = state().notice;

    vm().setEmail('who@mun.ca');
    await vm().resetPassword();
    final unknown = state().notice;

    expect(known, message);
    expect(unknown, message);
    expect(state().error, isNull);
    expect(auth.sentResets, [email]);
  });

  test('reset needs a valid email and ignores the password', () async {
    expect(await vm().resetPassword(), isFalse);
    expect(state().emailError, SignInCopy.enterEmail);
    expect(state().passwordError, isNull);
  });

  test('sign in and create account show the rate-limit copy', () async {
    const copy = 'Too many tries. Wait a few minutes and try again.';
    auth.failWith = AuthFailureKind.tooManyRequests;
    fill(email, pass);

    expect(await vm().signIn(), isFalse);
    expect(state().error, copy);
    expect(await vm().createAccount(), isFalse);
    expect(state().error, copy);
  });

  test('an unknown failure shows the no-connection copy', () async {
    auth.failWith = AuthFailureKind.unknown;
    fill(email, pass);

    expect(await vm().signIn(), isFalse);
    expect(state().error, SignInCopy.noConnection);
  });

  test('a rate-limited reset keeps the neutral message', () async {
    auth.failWith = AuthFailureKind.tooManyRequests;
    vm().setEmail(email);

    await vm().resetPassword();
    expect(state().notice, SignInCopy.resetSent);
    expect(state().error, isNull);
  });

  test('state text never contains the password', () {
    fill(email, pass);
    expect(state().toString(), isNot(contains(pass)));
  });
}

class _WeakPasswordAuth extends FakeAuthRepository {
  @override
  Future<AuthUser> createAccount(String email, String password) =>
      throw const AuthFailure(AuthFailureKind.weakPassword);
}

void weakPasswordTest() {
  test('a weak-password refusal shows the password copy', () async {
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(_WeakPasswordAuth()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(signInViewModelProvider, (_, _) {});
    final vm = container.read(signInViewModelProvider.notifier)
      ..setEmail('new@mun.ca')
      ..setPassword('abcdef');

    expect(await vm.createAccount(), isFalse);
    expect(
      container.read(signInViewModelProvider).error,
      SignInCopy.shortPassword,
    );
  });
}
