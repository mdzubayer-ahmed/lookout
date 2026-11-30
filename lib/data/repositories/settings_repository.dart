import '../../domain/models/alert_settings.dart';

/// Phone-local settings: alert preferences, last-alert times and the
/// notification-permission flag. Nothing here goes to Firestore (SPEC 4.5).
/// Fake in fake_settings_repository.dart; the real one keeps the values in
/// shared preferences, which the background isolate shares.
abstract class SettingsRepository {
  Future<AlertSettings> alertSettings();

  Future<void> saveAlertSettings(AlertSettings settings);

  /// When the alert for [key] was last raised (`watch:<id>`,
  /// `board:<bid>:<tid>` or a board target-day key), or null.
  Future<DateTime?> lastAlertAt(String key);

  Future<void> markAlerted(String key, DateTime at);

  /// True once the Android permission dialog was shown (SPEC 2.4).
  Future<bool> notificationPermissionAsked();

  Future<void> markNotificationPermissionAsked();

  /// Forgets alert keys older than [before] (target-day keys pile up).
  Future<void> pruneAlertKeys(DateTime before);

  /// "Download on Wi-Fi only" for the model (default true).
  Future<bool> modelWifiOnly();

  Future<void> setModelWifiOnly(bool value);

  /// True when a Ticketmaster key is saved. The key itself stays on the phone.
  Future<bool> hasTicketmasterKey();

  /// Saves the trimmed key. Throws `InvalidTicketmasterKey` when it does not
  /// look like a key. Never logged, never synced.
  Future<void> setTicketmasterKey(String key);

  Future<void> clearTicketmasterKey();

  /// The saved key, for the Ticketmaster source only (data layer; never
  /// shown or put in view model state).
  Future<String?> ticketmasterKey();
}
