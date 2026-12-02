import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../domain/models/alert_notice.dart';

/// Android notifications (channel "Lookout alerts"). Wraps
/// flutter_local_notifications; the payload is only the route.
abstract class NotificationService {
  /// Creates the channel and listens for taps; [onTap] gets the route.
  Future<void> init({void Function(String route)? onTap});

  Future<void> show(AlertNotice notice);

  /// Delivers [notice] at [atUtc] (quiet hours end), inexact and allowed
  /// while idle: no exact-alarm permission needed.
  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc);

  /// Cancels every pending and shown Lookout notice.
  Future<void> cancelAll();

  Future<bool> areEnabled();

  /// Shows the Android 13+ permission dialog; true when granted.
  Future<bool> requestPermission();

  /// The route of the notification that started the app from closed.
  Future<String?> launchRoute();

  /// Opens Android's notification settings for Lookout.
  Future<void> openSettings();
}

class LocalNotificationService implements NotificationService {
  LocalNotificationService([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const _settingsChannel = MethodChannel(
    'ca.mun.mzahmed.lookout/settings',
  );

  static const channelId = 'lookout_alerts';
  static const channelName = 'Lookout alerts';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.private,
      // The plugin has no publicVersion: Android shows its own hidden-content
      // text on the lock screen.
    ),
  );

  @override
  Future<void> init({void Function(String route)? onTap}) async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (response) {
        final route = response.payload;
        if (route != null && route.isNotEmpty) onTap?.call(route);
      },
    );
  }

  @override
  Future<void> show(AlertNotice notice) => _plugin.show(
    id: notice.notificationId,
    title: notice.title,
    body: notice.body,
    notificationDetails: _details,
    payload: notice.route,
  );

  @override
  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc) =>
      _plugin.zonedSchedule(
        id: notice.notificationId,
        title: notice.title,
        body: notice.body,
        // tz.UTC needs no timezone database.
        scheduledDate: tz.TZDateTime.from(atUtc.toUtc(), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: notice.route,
      );

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> areEnabled() async =>
      await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ?? false;

  @override
  Future<String?> launchRoute() async {
    final d = await _plugin.getNotificationAppLaunchDetails();
    if (d == null || !d.didNotificationLaunchApp) return null;
    return d.notificationResponse?.payload;
  }

  @override
  Future<void> openSettings() async {
    try {
      await _settingsChannel.invokeMethod<void>('openNotificationSettings');
    } on PlatformException {
      // No settings screen to open: the banner stays.
    }
  }
}
