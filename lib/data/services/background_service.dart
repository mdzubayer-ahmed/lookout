import 'package:workmanager/workmanager.dart';

/// Name of the one periodic task.
const dailyTaskName = 'lookout.daily';

/// Schedules the daily background check (SPEC 4.4).
abstract class BackgroundService {
  /// Registers the top-level dispatcher with the platform.
  Future<void> initialize();

  /// One unique periodic task, about every 24 h, on a connected network and
  /// not on low battery. Calling it again keeps the existing task.
  Future<void> registerDaily();

  Future<void> cancelAll();
}

class WorkmanagerBackgroundService implements BackgroundService {
  WorkmanagerBackgroundService(this._dispatcher);

  /// The top-level `@pragma('vm:entry-point')` function.
  final Function _dispatcher;

  @override
  Future<void> initialize() => Workmanager().initialize(_dispatcher);

  @override
  Future<void> registerDaily() => Workmanager().registerPeriodicTask(
    dailyTaskName,
    dailyTaskName,
    frequency: const Duration(hours: 24),
    constraints: Constraints(
      networkType: NetworkType.connected,
      requiresBatteryNotLow: true,
    ),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    backoffPolicy: BackoffPolicy.exponential,
    backoffPolicyDelay: const Duration(minutes: 30),
  );

  @override
  Future<void> cancelAll() => Workmanager().cancelAll();
}

/// Records calls; for tests and non-Android runs.
class FakeBackgroundService implements BackgroundService {
  int initialized = 0;
  int registered = 0;
  int cancelled = 0;

  @override
  Future<void> initialize() async => initialized++;

  @override
  Future<void> registerDaily() async => registered++;

  @override
  Future<void> cancelAll() async => cancelled++;
}
