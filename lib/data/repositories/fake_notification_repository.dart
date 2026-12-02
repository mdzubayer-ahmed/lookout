import 'dart:async';

import '../../domain/models/alert_notice.dart';
import 'notification_repository.dart';

/// In-memory [NotificationRepository] for tests and the fake-data build.
class FakeNotificationRepository implements NotificationRepository {
  FakeNotificationRepository({this.isEnabled = true, this.grantsOnAsk = true});

  /// Whether notifications are allowed now.
  bool isEnabled;

  /// What the permission dialog answers.
  bool grantsOnAsk;

  final shown = <AlertNotice>[];
  final scheduled = <({AlertNotice notice, DateTime atUtc})>[];
  int permissionRequests = 0;
  int settingsOpened = 0;
  bool _asked = false;
  String? launch;
  final _opened = StreamController<String>.broadcast();

  /// Simulates a tap on a notification while the app runs.
  void tap(String route) => _opened.add(route);

  @override
  Future<bool> enabled() async => isEnabled;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    isEnabled = grantsOnAsk;
    return isEnabled;
  }

  @override
  Future<bool> requestPermissionOnce() async {
    if (_asked) return isEnabled;
    _asked = true;
    return requestPermission();
  }

  @override
  Future<void> show(AlertNotice notice) async => shown.add(notice);

  @override
  Future<void> scheduleAt(AlertNotice notice, DateTime atUtc) async =>
      scheduled.add((notice: notice, atUtc: atUtc));

  @override
  Future<void> cancelAll() async {
    scheduled.clear();
    shown.clear();
  }

  @override
  Stream<String> get openedRoutes => _opened.stream;

  @override
  Future<String?> launchRoute() async {
    final r = launch;
    launch = null;
    return r;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}
