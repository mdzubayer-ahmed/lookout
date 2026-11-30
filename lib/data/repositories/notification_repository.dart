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

  /// Routes of notifications tapped while the app runs.
  Stream<String> get openedRoutes;

  /// Route of the notification that started the app, once.
  Future<String?> launchRoute();
}

class LocalNotificationRepository implements NotificationRepository {
  LocalNotificationRepository({
    required this._service,
    required this._settings,
  });

  final NotificationService _service;
  final SettingsRepository _settings;
  final _opened = StreamController<String>.broadcast();

  /// Call once at start-up.
  Future<void> init() => _service.init(onTap: _opened.add);

  @override
  Future<bool> enabled() => _service.areEnabled();

  @override
  Future<bool> requestPermission() => _service.requestPermission();

  @override
  Future<bool> requestPermissionOnce() async {
    if (await _settings.notificationPermissionAsked()) return enabled();
    await _settings.markNotificationPermissionAsked();
    return _service.requestPermission();
  }

  @override
  Future<void> show(AlertNotice notice) => _service.show(notice);

  @override
  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc) =>
      _service.scheduleAt(notice, atUtc);

  @override
  Stream<String> get openedRoutes => _opened.stream;

  @override
  Future<String?> launchRoute() => _service.launchRoute();
}
