import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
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
import 'package:lookout/ui/core/common_copy.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

/// Auth whose signOut fails with [error].
class _SignOutFails implements AuthService {
  _SignOutFails(this.error);
  final Object error;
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
  Future<void> signOut() async => throw error;
}

// B74. FirebaseAuthRepository.signOut used to skip _guard, so an SDK error
// escaped SettingsViewModel.signOut (which catches only AuthFailure) and no
// snack bar showed. It is now mapped to AuthFailure like the other calls.
void main() {
  for (final error in <Object>[
    FirebaseAuthException(code: 'internal-error', message: 'raw'),
    PlatformException(code: 'channel-error'),
    StateError('plugin down'),
  ]) {
    test(
      'a sign-out error (${error.runtimeType}) becomes the error text',
      () async {
        final container = ProviderContainer(
          overrides: [
            settingsRepositoryProvider.overrideWithValue(
              FakeSettingsRepository(),
            ),
            aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
            notificationRepositoryProvider.overrideWithValue(
              FakeNotificationRepository(),
            ),
            authRepositoryProvider.overrideWithValue(
              FirebaseAuthRepository(_SignOutFails(error)),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(settingsViewModelProvider, (_, _) {});
        await pumpEventQueue();
        final result = await container
            .read(settingsViewModelProvider.notifier)
            .signOut();
        expect(result, CommonCopy.noConnection);
      },
    );
  }
}
