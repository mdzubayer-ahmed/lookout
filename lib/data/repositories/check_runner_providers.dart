import 'package:flutter_riverpod/flutter_riverpod.dart';

import './alert_center.dart';
import './board_alert_runner.dart';
import './board_check_runner.dart';
import './board_providers.dart';
import './watch_check_runner.dart';
import '../services/extraction_service.dart';
import '../services/page_fetch_service.dart';
import '../services/page_memory_service.dart';
import '../services/ticketmaster_service.dart';
import 'fake_notification_repository.dart';
import 'fake_settings_repository.dart';
import 'fake_source_repository.dart';
import 'notification_repository.dart';
import 'page_source_repository.dart';
import 'repository_providers.dart';
import 'sample_boards.dart';
import 'settings_repository.dart';
import 'source_repository.dart';
import 'ticketmaster_source_repository.dart';

/// Phone-local settings. The fake until `main` installs the real one.
final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => FakeSettingsRepository(),
);

/// Notifications. The fake until `main` installs the real one.
final notificationRepositoryProvider = Provider<NotificationRepository>(
  (ref) => FakeNotificationRepository(),
);

/// The change filter's memory: fingerprints on this phone.
final pageMemoryProvider = Provider<PageMemoryService>(
  (ref) => ref.watch(appConfigProvider).liveSources
      ? PrefsPageMemoryService()
      : MemoryPageMemoryService(),
);

/// What the check runner reads pages with (never the model).
final runnerSourceProvider = Provider<SourceRepository>((ref) {
  if (!ref.watch(appConfigProvider).liveSources) {
    return FakeSourceRepository()..reads.addAll(SampleBoards.sourceReads);
  }
  // Ticketmaster first for event links with a saved key (SPEC 4.2, D28).
  return TicketmasterSourceRepository(
    inner: PageSourceRepository(
      PageFetchService(),
      const ExtractionService(),
      memory: ref.watch(pageMemoryProvider),
    ),
    settings: ref.watch(settingsRepositoryProvider),
    service: TicketmasterService(),
  );
});

/// Rebuilt when the signed-in account changes, so a center (and the runners
/// holding it) stays bound to the account it started for.
final alertCenterProvider = Provider<AlertCenter>((ref) {
  final owner = ref.watch(currentUidProvider);
  final auth = ref.watch(authRepositoryProvider);
  return AlertCenter(
    settings: ref.watch(settingsRepositoryProvider),
    notifications: ref.watch(notificationRepositoryProvider),
    clock: ref.watch(clockProvider),
    ownerUid: owner,
    currentUid: () => auth.currentUser?.uid,
  );
});

/// The runner behind the daily task and Check now.
final watchCheckRunnerProvider = Provider<WatchCheckRunner>(
  (ref) => WatchCheckRunner(
    watches: ref.watch(watchRepositoryProvider),
    checks: ref.watch(checkRepositoryProvider),
    source: ref.watch(runnerSourceProvider),
    alerts: ref.watch(alertCenterProvider),
    clock: ref.watch(clockProvider),
    pageMemory: ref.watch(pageMemoryProvider),
  ),
);

/// The board part of the daily task: the member's own target checks, then
/// board alerts from everyone's checks. [started] is when the run began, so
/// the watches and the boards share one 7 minute 30 second cutoff
/// (`startCutoff`).
final boardDailyRunProvider = Provider<Future<void> Function(DateTime)>((ref) {
  final uid = ref.watch(currentUidProvider);
  final clock = ref.watch(clockProvider);
  final boards = ref.watch(boardRepositoryProvider);
  final alerts = ref.watch(alertCenterProvider);
  return (started) async {
    if (uid == null) return;
    await BoardCheckRunner(
      boards: boards,
      source: ref.read(runnerSourceProvider),
      uid: uid,
      clock: clock,
    ).runDaily(started);
    await BoardAlertRunner(
      boards: boards,
      alerts: alerts,
      clock: clock,
    ).runAll(started: started);
  };
});
