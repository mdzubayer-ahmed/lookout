import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/repositories/check_runner_providers.dart';
import 'data/repositories/notification_repository.dart';
import 'data/repositories/prefs_settings_repository.dart';
import 'data/services/background_dispatcher.dart';
import 'data/services/background_service.dart';
import 'data/services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = PrefsSettingsRepository();
  final notifications = LocalNotificationRepository(
    service: LocalNotificationService(),
    settings: settings,
  );
  try {
    await notifications.init();
    final background = WorkmanagerBackgroundService(callbackDispatcher);
    await background.initialize();
    await background.registerDaily();
  } on Object {
    // No Android services here (tests, desktop): the app still runs.
  }
  runApp(
    ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(settings),
        notificationRepositoryProvider.overrideWithValue(notifications),
      ],
      child: const LookoutApp(),
    ),
  );
}
