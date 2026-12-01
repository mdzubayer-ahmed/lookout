import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

/// Alert preferences that cannot be read (a platform error from
/// SharedPreferences); the key and the Wi-Fi switch are fine.
class _AlertsUnreadable extends FakeSettingsRepository {
  @override
  Future<AlertSettings> alertSettings() async => throw StateError('prefs');

  @override
  Future<bool> modelWifiOnly() async => false;
}

// BUG: B47. SettingsViewModel._load (settings_view_model.dart:77-83) reads
// alerts, Wi-Fi only and the key inside one try. When alertSettings() throws,
// the other two are never read, although the comment says "Keep the defaults
// for what could not be read". Settings then shows "Not set" for a saved
// Ticketmaster key (Remove key disabled) and Wi-Fi only On when it is Off.
void main() {
  test(
    'one unreadable setting does not hide the others',
    () async {
      final repo = _AlertsUnreadable();
      await repo.setTicketmasterKey('ab12' * 3);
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
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      final s = container.read(settingsViewModelProvider);
      expect(s.loaded, isTrue);
      expect(s.hasKey, isTrue);
      expect(s.wifiOnly, isFalse);
    },
    skip: 'B47: _load stops at the first failing read, key and Wi-Fi not shown',
  );
}
