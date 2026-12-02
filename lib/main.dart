import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/repositories/check_runner_providers.dart';
import 'data/repositories/notice_cleaner.dart';
import 'data/repositories/notification_repository.dart';
import 'data/repositories/prefs_settings_repository.dart';
import 'data/repositories/repository_providers.dart';
import 'data/services/app_config.dart';
import 'data/services/background_dispatcher.dart';
import 'data/services/background_service.dart';
import 'data/services/firebase_bootstrap.dart';
import 'data/services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig.fromEnvironment();
  final FirebaseHandles? firebase;
  try {
    firebase = await bootstrapFirebase(config);
  } on BootstrapException catch (e) {
    runApp(StartupErrorApp(message: e.message));
    return;
  }
  final settings = PrefsSettingsRepository();
  final notifications = LocalNotificationRepository(
    service: LocalNotificationService(),
    settings: settings,
  );
  // Finish a cancel that failed last time, before the router is built.
  await NoticeCleaner(notifications).retryPending();
  runApp(
    ProviderScope(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        if (firebase != null)
          firebaseHandlesProvider.overrideWithValue(firebase),
        settingsRepositoryProvider.overrideWithValue(settings),
        notificationRepositoryProvider.overrideWithValue(notifications),
      ],
      child: const LookoutApp(),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => unawaited(_startServices(notifications)),
  );
}

/// Notification plugin, WorkManager and the daily registration: started after
/// the first frame so they never delay start-up.
Future<void> _startServices(LocalNotificationRepository notifications) async {
  try {
    await notifications.init();
    final background = WorkmanagerBackgroundService(callbackDispatcher);
    await background.initialize();
    await background.registerDaily();
  } on Object {
    // No Android services here (tests, desktop): the app still runs.
  }
}
