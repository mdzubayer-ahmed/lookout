import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../sign_in/view_models/sign_in_view_model.dart' show SignInCopy;

/// Settings view model. For now only the Account section: the signed-in
/// email and Sign out (the rest of screen 9 arrives with T11).
class SettingsViewModel extends Notifier<String?> {
  /// The signed-in email, or null while unknown or signed out.
  @override
  String? build() => ref.watch(authStateProvider).value?.email;

  /// Signs out; the auth gate then shows Sign in. Returns the SPEC error
  /// text when sign out fails (the user stays signed in), or null.
  Future<String?> signOut() async {
    try {
      await ref.read(authRepositoryProvider).signOut();
      return null;
    } on AuthFailure {
      return SignInCopy.noConnection;
    }
  }
}

final settingsViewModelProvider = NotifierProvider<SettingsViewModel, String?>(
  SettingsViewModel.new,
);
