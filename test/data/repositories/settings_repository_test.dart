// ignore_for_file: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/notification_repository.dart';
import 'package:lookout/data/repositories/prefs_settings_repository.dart';
import 'package:lookout/data/repositories/settings_repository.dart';
import 'package:lookout/data/services/notification_service.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _FakeService implements NotificationService {
  int asks = 0;
  bool enabled = false;
  @override
  Future<bool> areEnabled() async => enabled;
  @override
  Future<void> init({void Function(String route)? onTap}) async {}
  @override
  Future<String?> launchRoute() async => null;
  @override
  Future<void> openSettings() async {}
  @override
  Future<bool> requestPermission() async {
    asks++;
    return enabled = true;
  }

  @override
  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc) async {}
  @override
  Future<void> show(AlertNotice notice) async {}
}

void contract(String name, SettingsRepository Function() make) {
  group(name, () {
    test('defaults when unset', () async {
      final r = make();
      expect(await r.alertSettings(), const AlertSettings());
      expect(await r.lastAlertAt('watch:w1'), isNull);
      expect(await r.notificationPermissionAsked(), isFalse);
    });

    test('saves settings, alerts and the permission flag', () async {
      final r = make();
      const s = AlertSettings(
        quietStartMinute: 60,
        quietEndMinute: 120,
        repeatAfterDays: 7,
      );
      await r.saveAlertSettings(s);
      final at = DateTime.utc(2026, 11, 29, 12);
      await r.markAlerted('watch:w1', at);
      await r.markNotificationPermissionAsked();
      expect(await r.alertSettings(), s);
      expect(await r.lastAlertAt('watch:w1'), at);
      expect(await r.lastAlertAt('watch:w2'), isNull);
      expect(await r.notificationPermissionAsked(), isTrue);
    });

    test('prune forgets old keys only', () async {
      final r = make();
      await r.markAlerted('board:b:t:2026-11-01', DateTime.utc(2026, 11, 1));
      await r.markAlerted('watch:w1', DateTime.utc(2026, 11, 28));
      await r.pruneAlertKeys(DateTime.utc(2026, 11, 15));
      expect(await r.lastAlertAt('board:b:t:2026-11-01'), isNull);
      expect(await r.lastAlertAt('watch:w1'), isNotNull);
    });
  });
}

void main() {
  contract('FakeSettingsRepository', FakeSettingsRepository.new);
  contract('PrefsSettingsRepository', () {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    return PrefsSettingsRepository();
  });

  test('permission is requested once, then only reported', () async {
    final service = _FakeService();
    final repo = LocalNotificationRepository(
      service: service,
      settings: FakeSettingsRepository(),
    );
    expect(await repo.requestPermissionOnce(), isTrue);
    service.enabled = false;
    expect(await repo.requestPermissionOnce(), isFalse);
    expect(service.asks, 1);
  });
}
