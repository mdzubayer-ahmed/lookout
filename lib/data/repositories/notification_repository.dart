import 'dart:async';

import '../../domain/models/alert_notice.dart';
import '../services/notification_service.dart';
import 'settings_repository.dart';

/// Notifications as the app sees them: show, hold until later, permission,
/// and the routes of tapped notifications. Fake in
/// fake_notification_repository.dart.
abstract class NotificationRepository {
  Future<bool> enabled();

  /// Asks Android for permission; true when granted.
  Future<bool> requestPermission();

  /// Asks only the first time ever (after the first saved watch); returns
  /// the current state without asking again.
  Future<bool> requestPermissionOnce();

  Future<void> show(AlertNotice notice);

  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc);

  /// Cancels held and shown notices (sign-out: the next account must not
  /// see the last user's alerts).
  Future<void> cancelAll();

  /// Routes of notifications tapped while the app runs.
  Stream<String> get openedRoutes;

  /// Route of the notification that started the app, once.
  Future<String?> launchRoute();

  /// Opens Android's notification settings for Lookout (when asking again
  /// is no longer possible).
  Future<void> openSettings();
}

class LocalNotificationRepository implements NotificationRepository {
  LocalNotificationRepository({
    required this._service,
    required this._settings,
  });

  final NotificationService _service;
  final SettingsRepository _settings;
  final _opened = StreamController<String>.broadcast();

  Future<void>? _ready;

  /// Safe to call many times: the plugin starts once. Every method waits for
  /// it, so `main` can start it after the first frame.
  Future<void> init() => _ready ??= _service.init(onTap: _opened.add);

  @override
  Future<bool> enabled() async {
    await init();
    return _service.areEnabled();
  }

  @override
  Future<bool> requestPermission() async {
    await init();
    return _service.requestPermission();
  }

  @override
  Future<bool> requestPermissionOnce() async {
    if (await _settings.notificationPermissionAsked()) return enabled();
    await _settings.markNotificationPermissionAsked();
    return requestPermission();
  }

  @override
  Future<void> show(AlertNotice notice) async {
    await init();
    return _service.show(notice);
  }

  @override
  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc) async {
    await init();
    return _service.scheduleAt(notice, atUtc);
  }

  @override
  Future<void> cancelAll() async {
    await init();
    return _service.cancelAll();
  }

  @override
  Stream<String> get openedRoutes => _opened.stream;

  @override
  Future<String?> launchRoute() async {
    await init();
    return _service.launchRoute();
  }

  @override
  Future<void> openSettings() => _service.openSettings();
}
