// ignore_for_file: depend_on_referenced_packages
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/prefs_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/services/secure_store_service.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// Android Keystore failures (flutter_secure_storage PlatformException).
class _BrokenSecureStore implements SecureStoreService {
  @override
  Future<String?> read(String name) async => null;

  @override
  Future<void> write(String name, String value) async =>
      throw PlatformException(code: 'Exception', message: 'keystore');

  @override
  Future<void> delete(String name) async =>
      throw PlatformException(code: 'Exception', message: 'keystore');
}

// BUG: B33. SettingsViewModel.saveKey / removeKey do not catch secure storage
// failures: PrefsSettingsRepository.setTicketmasterKey and
// clearTicketmasterKey let the PlatformException escape, saveKey throws
// instead of returning an error text, and the key dialog's _save/_remove
// have no catch, so the tap ends in an uncaught async error, the dialog stays
// open and the user sees no message.
void main() {
  final fakeKey = 'ab12' * 3;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(
          PrefsSettingsRepository(secure: _BrokenSecureStore()),
        ),
        aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(settingsViewModelProvider, (_, _) {});
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
  });

  SettingsViewModel vm() => container.read(settingsViewModelProvider.notifier);

  test('saveKey returns an error text when secure storage fails', () async {
    final error = await vm().saveKey(fakeKey);
    expect(error, isNotNull);
    expect(container.read(settingsViewModelProvider).hasKey, isFalse);
  });

  test('removeKey does not throw when secure storage fails', () async {
    await expectLater(vm().removeKey(), completes);
  });
}
