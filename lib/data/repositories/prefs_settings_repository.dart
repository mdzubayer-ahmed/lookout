import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/alert_settings.dart';
import 'settings_repository.dart';

/// [SettingsRepository] on SharedPreferencesAsync, which reads from disk on
/// every call, so the background isolate and the app always agree.
class PrefsSettingsRepository implements SettingsRepository {
  PrefsSettingsRepository([SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const _quietStart = 'settings.quietStartMinute';
  static const _quietEnd = 'settings.quietEndMinute';
  static const _repeat = 'settings.repeatAfterDays';
  static const _asked = 'settings.notificationPermissionAsked';
  static const _alertPrefix = 'alert.';

  @override
  Future<AlertSettings> alertSettings() async {
    const d = AlertSettings();
    final start = await _prefs.getInt(_quietStart);
    final end = await _prefs.getInt(_quietEnd);
    final repeat = await _prefs.getInt(_repeat);
    return AlertSettings(
      quietStartMinute: _minute(start) ?? d.quietStartMinute,
      quietEndMinute: _minute(end) ?? d.quietEndMinute,
      repeatAfterDays: repeat != null && repeat >= 1 && repeat <= 30
          ? repeat
          : d.repeatAfterDays,
    );
  }

  static int? _minute(int? m) => m != null && m >= 0 && m < 1440 ? m : null;

  @override
  Future<void> saveAlertSettings(AlertSettings s) async {
    await _prefs.setInt(_quietStart, s.quietStartMinute);
    await _prefs.setInt(_quietEnd, s.quietEndMinute);
    await _prefs.setInt(_repeat, s.repeatAfterDays);
  }

  @override
  Future<DateTime?> lastAlertAt(String key) async {
    final ms = await _prefs.getInt('$_alertPrefix$key');
    return ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  @override
  Future<void> markAlerted(String key, DateTime at) =>
      _prefs.setInt('$_alertPrefix$key', at.toUtc().millisecondsSinceEpoch);

  @override
  Future<bool> notificationPermissionAsked() async =>
      await _prefs.getBool(_asked) ?? false;

  @override
  Future<void> markNotificationPermissionAsked() =>
      _prefs.setBool(_asked, true);

  @override
  Future<void> pruneAlertKeys(DateTime before) async {
    final cutoff = before.toUtc().millisecondsSinceEpoch;
    final all = await _prefs.getAll();
    for (final e in all.entries) {
      final v = e.value;
      if (e.key.startsWith(_alertPrefix) && v is int && v < cutoff) {
        await _prefs.remove(e.key);
      }
    }
  }
}
