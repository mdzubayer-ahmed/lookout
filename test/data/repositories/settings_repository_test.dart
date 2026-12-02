// ignore_for_file: depend_on_referenced_packages
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/notification_repository.dart';
import 'package:lookout/data/repositories/prefs_settings_repository.dart';
import 'package:lookout/data/repositories/settings_repository.dart';
import 'package:lookout/data/services/notification_service.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/data/services/secure_store_service.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/domain/ticketmaster_key.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

class _FakeService implements NotificationService {
  int asks = 0;
  bool enabled = false;
  @override
  Future<bool> areEnabled() async => enabled;
  @override
  Future<void> cancelAll() async {}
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

    test('Wi-Fi only defaults to true and is saved', () async {
      final r = make();
      expect(await r.modelWifiOnly(), isTrue);
      await r.setModelWifiOnly(false);
      expect(await r.modelWifiOnly(), isFalse);
    });

    test('Ticketmaster key: trimmed, validated, removable', () async {
      final r = make();
      expect(await r.hasTicketmasterKey(), isFalse);
      await expectLater(
        r.setTicketmasterKey('short'),
        throwsA(isA<InvalidTicketmasterKey>()),
      );
      await expectLater(
        r.setTicketmasterKey('TESTKEY 12345678'),
        throwsA(isA<InvalidTicketmasterKey>()),
      );
      expect(await r.hasTicketmasterKey(), isFalse);
      await r.setTicketmasterKey('  ${'ab12' * 3} ');
      expect(await r.hasTicketmasterKey(), isTrue);
      expect(await r.ticketmasterKey(), 'ab12' * 3);
      await r.clearTicketmasterKey();
      expect(await r.hasTicketmasterKey(), isFalse);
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

/// In-memory prefs that runs [afterGetAll] once a getAll snapshot is taken.
base class _SnapshotHookPrefs extends InMemorySharedPreferencesAsync {
  _SnapshotHookPrefs() : super.empty();
  Future<void> Function()? afterGetAll;

  @override
  Future<Map<String, Object>> getPreferences(
    GetPreferencesParameters parameters,
    SharedPreferencesOptions options,
  ) async {
    final snapshot = await super.getPreferences(parameters, options);
    final hook = afterGetAll;
    afterGetAll = null;
    if (hook != null) await hook();
    return snapshot;
  }
}

void main() {
  test(
    'prune keeps a stale key that was refreshed after the snapshot',
    () async {
      final platform = _SnapshotHookPrefs();
      SharedPreferencesAsyncPlatform.instance = platform;
      final r = PrefsSettingsRepository(secure: FakeSecureStoreService());
      await r.markAlerted('watch:w1', DateTime.utc(2026, 11, 1));
      await r.markAlerted('watch:w2', DateTime.utc(2026, 11, 1));
      final fresh = DateTime.utc(2026, 11, 29);
      platform.afterGetAll = () => r.markAlerted('watch:w1', fresh);
      await r.pruneAlertKeys(DateTime.utc(2026, 11, 15));
      expect(await r.lastAlertAt('watch:w1'), fresh);
      expect(await r.lastAlertAt('watch:w2'), isNull);
    },
  );

  contract('FakeSettingsRepository', FakeSettingsRepository.new);
  contract('PrefsSettingsRepository', () {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    return PrefsSettingsRepository(secure: FakeSecureStoreService());
  });

  test(
    'a second repository on the same prefs sees saved alert settings',
    () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final app = PrefsSettingsRepository(secure: FakeSecureStoreService());
      final background = PrefsSettingsRepository(
        secure: FakeSecureStoreService(),
      );
      await app.saveAlertSettings(
        const AlertSettings(quietStartMinute: 23 * 60, repeatAfterDays: 5),
      );
      final seen = await background.alertSettings();
      expect(seen.quietStartMinute, 23 * 60);
      expect(seen.repeatAfterDays, 5);
    },
  );

  test('a stored repeat outside 1, 2, 3, 5, 7 falls back to 3', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'settings.repeatAfterDays': 4,
        });
    final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
    expect((await repo.alertSettings()).repeatAfterDays, 3);
  });

  test(
    'alert settings saved by an older version (three keys) still load',
    () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            'settings.quietStartMinute': 60,
            'settings.quietEndMinute': 120,
            'settings.repeatAfterDays': 7,
          });
      final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
      expect(
        await repo.alertSettings(),
        const AlertSettings(
          quietStartMinute: 60,
          quietEndMinute: 120,
          repeatAfterDays: 7,
        ),
      );
      // A new save takes over from the old keys.
      await repo.saveAlertSettings(const AlertSettings(quietStartMinute: 30));
      expect((await repo.alertSettings()).quietStartMinute, 30);
    },
  );

  test('an unreadable packed value falls back to the old keys', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'settings.alerts': 'garbage',
          'settings.quietStartMinute': 60,
        });
    final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
    expect((await repo.alertSettings()).quietStartMinute, 60);
  });

  for (final bad in [
    '-5,120,3',
    '60,1440,3',
    '60,120,5x',
    '60,120,4',
    '60,120',
    '60,120,3,9',
    '',
  ]) {
    test('a bad packed value "$bad" falls back to the old keys', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            'settings.alerts': bad,
            'settings.quietStartMinute': 60,
            'settings.quietEndMinute': 120,
            'settings.repeatAfterDays': 7,
          });
      final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
      expect(
        await repo.alertSettings(),
        const AlertSettings(
          quietStartMinute: 60,
          quietEndMinute: 120,
          repeatAfterDays: 7,
        ),
      );
    });
  }

  test('a bad packed value with no old keys gives the defaults', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({'settings.alerts': '60,120'});
    final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
    expect(await repo.alertSettings(), const AlertSettings());
  });

  test('a save removes the old keys', () async {
    final platform = InMemorySharedPreferencesAsync.withData({
      'settings.quietStartMinute': 60,
      'settings.quietEndMinute': 120,
      'settings.repeatAfterDays': 7,
    });
    SharedPreferencesAsyncPlatform.instance = platform;
    final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
    await repo.saveAlertSettings(const AlertSettings(quietStartMinute: 30));
    final all = await platform.getPreferences(
      const GetPreferencesParameters(filter: PreferencesFilters()),
      const SharedPreferencesOptions(),
    );
    expect(all.keys.toSet(), {'settings.alerts'});
  });

  test('wrong-typed stored values read as missing, never throw', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'settings.alerts': 5,
          'settings.quietStartMinute': 'x',
          'settings.repeatAfterDays': 'y',
        });
    final repo = PrefsSettingsRepository(secure: FakeSecureStoreService());
    expect(await repo.alertSettings(), const AlertSettings());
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
