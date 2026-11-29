import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/repository_providers.dart';

/// Settings view model. For now only the Account section: the signed-in
/// email and Sign out (the rest of screen 9 arrives with T11).
class SettingsViewModel extends Notifier<String?> {
  /// The signed-in email, or null while unknown or signed out.
  @override
  String? build() => ref.watch(authStateProvider).value?.email;

  /// Signs out; the auth gate then shows Sign in.
  Future<void> signOut() => ref.read(authRepositoryProvider).signOut();
}

final settingsViewModelProvider = NotifierProvider<SettingsViewModel, String?>(
  SettingsViewModel.new,
);
