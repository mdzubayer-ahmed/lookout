import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/firebase_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/services/auth_service.dart';
import 'package:lookout/domain/models/auth_user.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

/// Firebase Auth whose signOut fails (platform channel error).
class _SignOutFails implements AuthService {
  static const _user = AuthUser(uid: 'u', email: 'a@b.c');
  @override
  Stream<AuthUser?> authStateChanges() => Stream.value(_user);
  @override
  AuthUser? get currentUser => _user;
  @override
  Future<AuthUser> signIn(String e, String p) async => _user;
  @override
  Future<AuthUser> createAccount(String e, String p) async => _user;
  @override
  Future<void> sendPasswordReset(String e) async {}
  @override
  Future<void> signOut() async =>
      throw FirebaseAuthException(code: 'internal-error', message: 'raw');
}

// BUG: B74. FirebaseAuthRepository.signOut (firebase_auth_repository.dart:41)
// is the only call not wrapped in _guard, so a FirebaseAuthException (or any
// platform error) escapes unmapped. SettingsViewModel.signOut
// (settings_view_model.dart:180) catches only AuthFailure, so the raw SDK
// exception propagates out of the Sign out button's onPressed
// (settings_screen.dart:149-151): an uncaught async error, no snack bar,
// although the VM contract says it returns the SPEC error text.
void main() {
  test('a Firebase sign-out error becomes the error text', () async {
    final container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
        aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
        notificationRepositoryProvider.overrideWithValue(
          FakeNotificationRepository(),
        ),
        authRepositoryProvider.overrideWithValue(
          FirebaseAuthRepository(_SignOutFails()),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();
    await expectLater(
      container.read(settingsViewModelProvider.notifier).signOut(),
      completion(isNotNull),
    );
  });
}
