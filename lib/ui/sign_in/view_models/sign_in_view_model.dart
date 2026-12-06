import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../core/common_copy.dart';

/// User-facing text for screen 1, word for word from SPEC.md.
abstract final class SignInCopy {
  static const enterEmail = 'Enter your email';
  static const validEmail = 'Enter a valid email';
  static const shortPassword = 'Password must be at least 6 characters';
  static const wrongCredentials = 'Wrong email or password.';
  static const emailInUse = 'An account with this email already exists.';
  static const noConnection = CommonCopy.noConnection;
  static const tooManyRequests =
      'Too many tries. Wait a few minutes and try again.';
  static const resetSent =
      'If an account exists for that email, a reset link is on its way.';
}

/// Which button is working, so only that one shows a spinner.
enum SignInAction { signIn, createAccount, resetPassword }

/// State of the Sign in screen. [toString] never includes the password.
class SignInState {
  const SignInState({
    this.email = '',
    this.password = '',
    this.pending,
    this.error,
    this.notice,
    this.emailError,
    this.passwordError,
  });

  final String email;
  final String password;

  /// The command in progress, or null when idle.
  final SignInAction? pending;

  /// One-line auth error shown above Sign in.
  final String? error;

  /// Neutral message (the reset confirmation), shown in the same place.
  final String? notice;

  final String? emailError;
  final String? passwordError;

  bool get busy => pending != null;

  SignInState _with({
    String? email,
    String? password,
    SignInAction? pending,
    String? error,
    String? notice,
    String? emailError,
    String? passwordError,
  }) => SignInState(
    email: email ?? this.email,
    password: password ?? this.password,
    pending: pending,
    error: error,
    notice: notice,
    emailError: emailError,
    passwordError: passwordError,
  );

  @override
  String toString() =>
      'SignInState(pending: $pending, error: $error, notice: $notice)';
}

/// View model for screen 1. Navigation is not its job: a successful sign-in
/// changes the auth state and the auth gate opens Watches.
class SignInViewModel extends Notifier<SignInState> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static const minPasswordLength = 6;

  @override
  SignInState build() => const SignInState();

  AuthRepository get _auth => ref.read(authRepositoryProvider);

  void setEmail(String value) {
    if (value == state.email) return;
    state = state._with(email: value, passwordError: state.passwordError);
  }

  void setPassword(String value) {
    if (value == state.password) return;
    state = state._with(password: value, emailError: state.emailError);
  }

  Future<bool> signIn() => _submit(
    SignInAction.signIn,
    () => _auth.signIn(state.email.trim(), state.password),
  );

  Future<bool> createAccount() => _submit(
    SignInAction.createAccount,
    () => _auth.createAccount(state.email.trim(), state.password),
  );

  /// Sends a reset link to the Email value. Shows the same message whether
  /// or not an account exists.
  Future<bool> resetPassword() async {
    if (state.busy) return false;
    final emailError = _validateEmail(state.email);
    if (emailError != null) {
      state = state._with(emailError: emailError);
      return false;
    }
    state = state._with(pending: SignInAction.resetPassword);
    try {
      await _auth.sendPasswordReset(state.email.trim());
      if (!ref.mounted) return true;
      state = state._with(notice: SignInCopy.resetSent);
      return true;
    } on AuthFailure catch (failure) {
      if (!ref.mounted) return false;
      // Only "offline" is told apart. Any other error still gets the neutral
      // message, so nothing about the account leaks.
      state = failure.kind == AuthFailureKind.network
          ? state._with(error: SignInCopy.noConnection)
          : state._with(notice: SignInCopy.resetSent);
      return false;
    }
  }

  Future<bool> _submit(
    SignInAction action,
    Future<Object?> Function() call,
  ) async {
    if (state.busy) return false;
    final emailError = _validateEmail(state.email);
    final passwordError = state.password.length < minPasswordLength
        ? SignInCopy.shortPassword
        : null;
    if (emailError != null || passwordError != null) {
      state = state._with(emailError: emailError, passwordError: passwordError);
      return false;
    }
    state = state._with(pending: action);
    try {
      await call();
      if (!ref.mounted) return true;
      // Drop the password from memory once it has been used.
      state = SignInState(email: state.email);
      return true;
    } on AuthFailure catch (failure) {
      if (!ref.mounted) return false;
      state = state._with(error: _message(failure.kind));
      return false;
    }
  }

  static String? _validateEmail(String raw) {
    final email = raw.trim();
    if (email.isEmpty) return SignInCopy.enterEmail;
    if (!_emailPattern.hasMatch(email)) return SignInCopy.validEmail;
    return null;
  }

  static String _message(AuthFailureKind kind) => switch (kind) {
    AuthFailureKind.wrongCredentials => SignInCopy.wrongCredentials,
    AuthFailureKind.emailInUse => SignInCopy.emailInUse,
    AuthFailureKind.weakPassword => SignInCopy.shortPassword,
    AuthFailureKind.tooManyRequests => SignInCopy.tooManyRequests,
    AuthFailureKind.network ||
    AuthFailureKind.unknown => SignInCopy.noConnection,
  };
}

final signInViewModelProvider =
    NotifierProvider.autoDispose<SignInViewModel, SignInState>(
      SignInViewModel.new,
    );
