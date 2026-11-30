import '../../domain/models/alert_settings.dart';
import '../../domain/ticketmaster_key.dart';
import 'settings_repository.dart';

/// In-memory [SettingsRepository] for tests and the fake-data build.
class FakeSettingsRepository implements SettingsRepository {
  FakeSettingsRepository({this._settings = const AlertSettings()});

  AlertSettings _settings;
  final Map<String, DateTime> _alerts = {};
  bool _asked = false;
  bool _wifiOnly = true;
  String? _key;

  /// Keys alerted so far, for tests.
  Map<String, DateTime> get alerts => Map.unmodifiable(_alerts);

  @override
  Future<AlertSettings> alertSettings() async => _settings;

  @override
  Future<void> saveAlertSettings(AlertSettings settings) async =>
      _settings = settings;

  @override
  Future<DateTime?> lastAlertAt(String key) async => _alerts[key];

  @override
  Future<void> markAlerted(String key, DateTime at) async => _alerts[key] = at;

  @override
  Future<bool> notificationPermissionAsked() async => _asked;

  @override
  Future<void> markNotificationPermissionAsked() async => _asked = true;

  @override
  Future<void> pruneAlertKeys(DateTime before) async =>
      _alerts.removeWhere((_, at) => at.isBefore(before));

  @override
  Future<bool> modelWifiOnly() async => _wifiOnly;

  @override
  Future<void> setModelWifiOnly(bool value) async => _wifiOnly = value;

  @override
  Future<bool> hasTicketmasterKey() async => _key != null;

  @override
  Future<void> setTicketmasterKey(String key) async {
    if (!TicketmasterKey.isValid(key)) throw const InvalidTicketmasterKey();
    _key = TicketmasterKey.clean(key);
  }

  @override
  Future<void> clearTicketmasterKey() async => _key = null;

  @override
  Future<String?> ticketmasterKey() async => _key;
}
