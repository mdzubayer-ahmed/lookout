import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import '../repositories/auth_repository.dart';
import '../repositories/check_runner_providers.dart';
import '../repositories/fake_auth_repository.dart';
import '../repositories/notification_repository.dart';
import '../repositories/prefs_settings_repository.dart';
import '../repositories/repository_providers.dart';
import 'notification_service.dart';

/// Runs in a fresh isolate when WorkManager fires. It must not import
/// lib/ui, lib/routing, Material or any model code (architecture test).
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask(
    (task, inputData) => runDailyTask(buildBackgroundContainer),
  );
}

/// One daily run on a container from [makeContainer]. Always returns true:
/// a failed run is not retried early, the next day's run tries again.
Future<bool> runDailyTask(
  Future<ProviderContainer> Function() makeContainer,
) async {
  ProviderContainer? container;
  try {
    container = await makeContainer();
    final started = container.read(clockProvider)();
    try {
      await container.read(watchCheckRunnerProvider).runDaily();
    } on Object {
      // The boards still run.
    }
    await container.read(boardDailyRunProvider)(started);
  } on Object {
    // Never log: errors could carry page text or addresses.
  } finally {
    container?.dispose();
  }
  return true;
}

/// A fresh container with the real phone-local services. Watches and checks
/// are still the in-memory fakes until the Firebase slice (T12), so the
/// signed-in fake user is mirrored here to give the run something to check.
Future<ProviderContainer> buildBackgroundContainer() async {
  final settings = PrefsSettingsRepository();
  final notifications = LocalNotificationRepository(
    service: LocalNotificationService(),
    settings: settings,
  );
  await notifications.init();
  // Fake until the Firebase slice (BACKLOG T12) gives the background isolate the real signed-in user.
  final AuthRepository auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca');
  return ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(auth),
      settingsRepositoryProvider.overrideWithValue(settings),
      notificationRepositoryProvider.overrideWithValue(notifications),
    ],
  );
}
