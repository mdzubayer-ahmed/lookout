import '../../domain/models/alert_settings.dart';
import 'settings_repository.dart';

/// In-memory [SettingsRepository] for tests and the fake-data build.
class FakeSettingsRepository implements SettingsRepository {
  FakeSettingsRepository({this._settings = const AlertSettings()});

  AlertSettings _settings;
  final Map<String, DateTime> _alerts = {};
  bool _asked = false;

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
}
