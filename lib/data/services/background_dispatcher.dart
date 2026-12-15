import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import '../repositories/auth_repository.dart';
import '../repositories/check_runner_providers.dart';
import '../repositories/fake_auth_repository.dart';
import '../repositories/firebase_auth_repository.dart';
import '../repositories/notice_cleaner.dart';
import '../repositories/notification_repository.dart';
import '../repositories/prefs_settings_repository.dart';
import '../repositories/repository_providers.dart';
import '../repositories/settings_repository.dart';
import 'app_config.dart';
import 'auth_service.dart';
import 'firebase_bootstrap.dart';
import 'notification_service.dart';

/// Runs in a fresh isolate when WorkManager fires. It must not import
/// lib/ui, lib/routing, Material or any model code (architecture test).
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask(
    (task, inputData) => runDailyTask(
      () => buildBackgroundContainer(config: AppConfig.forApp()),
    ),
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

// Firestore is deliberately not terminated after a run: on Android FlutterFire
// shares one Firestore instance per process across engines and WorkManager
// runs in the app's process, so terminate() would cut the open app's live
// listeners. `container.dispose()` cancels this run's own listeners.

/// The signed-in user (or none) and the Firebase services the run uses.
typedef BackgroundSession = ({AuthRepository auth, FirebaseHandles? firebase});

/// A signed-out phone: the run is skipped (no repository is ever read).
class BackgroundSignedOut implements Exception {
  const BackgroundSignedOut();

  @override
  String toString() => 'BackgroundSignedOut';
}

/// The fake backend mirrors the signed-in fake user; the Firebase backends
/// start Firebase in this isolate and wait for the saved user to be restored.
Future<BackgroundSession> startBackgroundSession(AppConfig config) async {
  if (!config.usesFirebase) {
    return (
      auth: FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
      firebase: null,
    );
  }
  final handles = await bootstrapFirebase(config);
  final auth = FirebaseAuthRepository(FirebaseAuthService(handles!.auth));
  await auth.authStateChanges().first.timeout(const Duration(seconds: 10));
  return (auth: auth, firebase: handles);
}

/// A fresh container with the real phone-local services. Throws
/// [BackgroundSignedOut] (before anything else is started) when nobody is
/// signed in, so a signed-out run does nothing. [config] defaults to
/// [AppConfig.fromEnvironment] (fake) for tests; the WorkManager entry point
/// passes [AppConfig.forApp] so real runs use the app's backend.
Future<ProviderContainer> buildBackgroundContainer({
  AppConfig? config,
  Future<BackgroundSession> Function(AppConfig config) session =
      startBackgroundSession,
  Future<NotificationRepository> Function(SettingsRepository settings)?
  makeNotifications,
  SettingsRepository Function()? makeSettings,
  Future<void> Function()? cancelHeldNotices,
}) async {
  final cfg = config ?? AppConfig.fromEnvironment();
  final started = await session(cfg);
  if (started.auth.currentUser == null) {
    // A session revoked while the app was closed: held notices of the last
    // user must not fire. Guarded; never blocks or throws.
    try {
      await (cancelHeldNotices ?? _cancelHeldNotices)().timeout(
        const Duration(seconds: 5),
      );
    } on Object {
      // The cancel flag (set by the cleaner) is retried at the next start.
    }
    throw const BackgroundSignedOut();
  }
  final settings = makeSettings?.call() ?? PrefsSettingsRepository();
  final NotificationRepository notifications;
  if (makeNotifications != null) {
    notifications = await makeNotifications(settings);
  } else {
    final local = LocalNotificationRepository(
      service: LocalNotificationService(),
      settings: settings,
    );
    await local.init();
    notifications = local;
  }
  return ProviderContainer(
    overrides: [
      appConfigProvider.overrideWithValue(cfg),
      if (started.firebase != null)
        firebaseHandlesProvider.overrideWithValue(started.firebase!),
      authRepositoryProvider.overrideWithValue(started.auth),
      settingsRepositoryProvider.overrideWithValue(settings),
      notificationRepositoryProvider.overrideWithValue(notifications),
    ],
  );
}

Future<void> _cancelHeldNotices() async {
  final local = LocalNotificationRepository(
    service: LocalNotificationService(),
    settings: PrefsSettingsRepository(),
  );
  await NoticeCleaner(local).cancel();
}
