import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/alert_settings.dart';
import '../../domain/ticketmaster_key.dart';
import '../services/secure_store_service.dart';
import 'settings_repository.dart';

/// [SettingsRepository] on SharedPreferencesAsync, which reads from disk on
/// every call, so the background isolate and the app always agree.
class PrefsSettingsRepository implements SettingsRepository {
  PrefsSettingsRepository({
    SharedPreferencesAsync? prefs,
    SecureStoreService? secure,
  }) : _prefs = prefs ?? SharedPreferencesAsync(),
       _secure = secure ?? FlutterSecureStoreService();

  final SharedPreferencesAsync _prefs;
  final SecureStoreService _secure;

  static const _wifiOnly = 'settings.modelWifiOnly';
  static const _keyName = 'ticketmaster.key';

  static const _quietStart = 'settings.quietStartMinute';
  static const _quietEnd = 'settings.quietEndMinute';
  static const _repeat = 'settings.repeatAfterDays';
  // One key holds all three values, so a save is all-or-nothing for readers
  // (the app and the background isolate). The three old keys are still read
  // when this one is missing or unreadable (values saved by older versions).
  static const _alerts = 'settings.alerts';
  static const _asked = 'settings.notificationPermissionAsked';
  static const _alertPrefix = 'alert.';

  @override
  Future<AlertSettings> alertSettings() async {
    final packed = _unpack(await _safe(() => _prefs.getString(_alerts)));
    if (packed != null) return packed;
    const d = AlertSettings();
    final start = await _safe(() => _prefs.getInt(_quietStart));
    final end = await _safe(() => _prefs.getInt(_quietEnd));
    final repeat = await _safe(() => _prefs.getInt(_repeat));
    return AlertSettings(
      quietStartMinute: _minute(start) ?? d.quietStartMinute,
      quietEndMinute: _minute(end) ?? d.quietEndMinute,
      repeatAfterDays:
          repeat != null && AlertSettings.repeatChoices.contains(repeat)
          ? repeat
          : d.repeatAfterDays,
    );
  }

  /// A value of the wrong type (corrupt prefs) reads as missing.
  static Future<T?> _safe<T>(Future<T?> Function() read) async {
    try {
      return await read();
    } on Object {
      return null;
    }
  }

  static int? _minute(int? m) => m != null && m >= 0 && m < 1440 ? m : null;

  static AlertSettings? _unpack(String? raw) {
    final parts = raw?.split(',');
    if (parts == null || parts.length != 3) return null;
    final start = _minute(int.tryParse(parts[0]));
    final end = _minute(int.tryParse(parts[1]));
    final repeat = int.tryParse(parts[2]);
    if (start == null ||
        end == null ||
        repeat == null ||
        !AlertSettings.repeatChoices.contains(repeat)) {
      return null;
    }
    return AlertSettings(
      quietStartMinute: start,
      quietEndMinute: end,
      repeatAfterDays: repeat,
    );
  }

  @override
  Future<void> saveAlertSettings(AlertSettings s) async {
    await _prefs.setString(
      _alerts,
      '${s.quietStartMinute},${s.quietEndMinute},${s.repeatAfterDays}',
    );
    // The old keys are stale now; drop them so an unreadable packed value
    // falls back to defaults, not to pre-upgrade values. Best effort: the
    // packed key already wins when it is readable.
    for (final key in [_quietStart, _quietEnd, _repeat]) {
      try {
        await _prefs.remove(key);
      } on Object {
        // Harmless: the packed key takes precedence.
      }
    }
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
        // The snapshot may be stale (a slow prune, or markAlerted from another
        // isolate): re-read and remove only a key that is still old.
        final now = await _prefs.getInt(e.key);
        if (now != null && now < cutoff) await _prefs.remove(e.key);
      }
    }
  }

  @override
  Future<bool> modelWifiOnly() async => await _prefs.getBool(_wifiOnly) ?? true;

  @override
  Future<void> setModelWifiOnly(bool value) => _prefs.setBool(_wifiOnly, value);

  @override
  Future<bool> hasTicketmasterKey() async => await ticketmasterKey() != null;

  @override
  Future<void> setTicketmasterKey(String key) async {
    if (!TicketmasterKey.isValid(key)) throw const InvalidTicketmasterKey();
    await _secure.write(_keyName, TicketmasterKey.clean(key));
  }

  @override
  Future<void> clearTicketmasterKey() => _secure.delete(_keyName);

  @override
  Future<String?> ticketmasterKey() async {
    try {
      final v = await _secure.read(_keyName);
      return v == null || v.isEmpty ? null : v;
    } on Object {
      return null;
    }
  }
}
