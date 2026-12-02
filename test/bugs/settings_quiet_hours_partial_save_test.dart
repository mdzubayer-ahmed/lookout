// ignore_for_file: depend_on_referenced_packages
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/prefs_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/services/secure_store_service.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/ui/settings/settings_copy.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Prefs whose write of the quiet-hours end fails (disk full, I/O error).
base class _EndWriteFails extends InMemorySharedPreferencesAsync {
  _EndWriteFails() : super.empty();
  bool failEnd = false;

  @override
  Future<bool> setInt(
    String key,
    int value,
    SharedPreferencesOptions options,
  ) async {
    if (failEnd && key == 'settings.quietEndMinute') {
      throw StateError('disk');
    }
    return super.setInt(key, value, options);
  }

  @override
  Future<bool> setString(
    String key,
    String value,
    SharedPreferencesOptions options,
  ) async {
    if (failEnd && key == 'settings.alerts') throw StateError('disk');
    return super.setString(key, value, options);
  }
}

// BUG: B76. PrefsSettingsRepository.saveAlertSettings
// (prefs_settings_repository.dart:47-51) writes start, end and repeat as three
// separate keys. When a later write fails, the earlier ones stay on disk, while
// SettingsViewModel._saveAlerts reports "Could not save that" and keeps the old
// values on screen. Here start=8 a.m. lands next to the old end 8 a.m., so the
// phone silently has NO quiet hours (start == end) while Settings still shows
// "10 p.m. to 8 a.m.". The background check reads the disk and alerts at 3 a.m.
void main() {
  test('a failed quiet-hours save leaves the saved hours unchanged', () async {
    final platform = _EndWriteFails();
    SharedPreferencesAsyncPlatform.instance = platform;
    final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
    final container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(repo),
        aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();

    platform.failEnd = true;
    final error = await container
        .read(settingsViewModelProvider.notifier)
        .setQuietHours(start: 8 * 60, end: 9 * 60);

    expect(error, SettingsCopy.saveFailed);
    // Screen keeps the old hours...
    expect(
      container.read(settingsViewModelProvider).alerts,
      const AlertSettings(),
    );
    // ...and so must the phone (what the background check reads).
    final onDisk = await repo.alertSettings();
    expect(onDisk, const AlertSettings());
    expect(onDisk.hasQuietHours, isTrue);
  });
}
