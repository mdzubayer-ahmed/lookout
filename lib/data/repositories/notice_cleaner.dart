import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/notice_cancel_flag.dart';
import 'check_runner_providers.dart';
import 'notification_repository.dart';
import 'repository_providers.dart';

/// Cancels held and shown notices when the account goes away, so the next
/// user of the phone never sees the last user's alerts. A failed cancel
/// leaves a flag that [retryPending] finishes at the next start.
class NoticeCleaner {
  NoticeCleaner(
    this._notifications, {
    this.flag = const PrefsNoticeCancelFlag(),
  });

  final NotificationRepository _notifications;
  final NoticeCancelFlag flag;

  /// Marks the cancel as owed, cancels, and clears the mark on success.
  /// Never throws.
  Future<void> cancel() async {
    try {
      await flag.set();
    } on Object {
      // Still try the cancel itself.
    }
    try {
      await _notifications.cancelAll();
      await flag.clear();
    } on Object {
      // Flag stays set for the next start.
    }
  }

  /// Call right before signing out: marks the cancel as owed, so if the
  /// process dies between the sign-out and the cancel, the next start (or the
  /// background run, which sees no user) still cancels. Returns the undo to
  /// call when the sign-out fails (the user stays signed in and keeps their
  /// held alerts); it leaves a mark that was already owed. Never throws.
  Future<Future<void> Function()> beginSignOut() async {
    // If the flag cannot be read, assume it may be owed: the undo must never
    // clear a mark that might be owed.
    var wasOwed = true;
    try {
      wasOwed = await flag.isSet();
    } on Object {
      // Keep the assumption.
    }
    try {
      await flag.set();
    } on Object {
      // Best effort; the cancel after sign-out still runs.
    }
    return () async {
      if (wasOwed) return;
      try {
        await flag.clear();
      } on Object {
        // A stale mark only costs one extra cancel at the next start.
      }
    };
  }

  /// At start: finishes an owed cancel. Never throws.
  Future<void> retryPending() async {
    try {
      if (await flag.isSet()) await cancel();
    } on Object {
      // Nothing more to do here.
    }
  }
}

/// Persistent with a Firebase backend; in memory for the fake-data build.
final noticeCancelFlagProvider = Provider<NoticeCancelFlag>(
  (ref) => ref.watch(appConfigProvider).usesFirebase
      ? const PrefsNoticeCancelFlag()
      : MemoryNoticeCancelFlag(),
);

final noticeCleanerProvider = Provider<NoticeCleaner>(
  (ref) => NoticeCleaner(
    ref.read(notificationRepositoryProvider),
    flag: ref.read(noticeCancelFlagProvider),
  ),
);

/// Watch once at app start. Cancels notices when the first known state is
/// signed out, when the user goes signed in -> signed out (including
/// revoked or expired sessions), and when the uid changes.
final noticeCleanupProvider = Provider<void>((ref) {
  var seen = false;
  String? previous;
  ref.listen(authStateProvider, (_, next) {
    final value = next.asData;
    if (value == null) return;
    final uid = value.value?.uid;
    final before = previous;
    final first = !seen;
    seen = true;
    previous = uid;
    // Signed out at start, signed in -> out, or one account -> another.
    final cancel = uid == null
        ? (first || before != null)
        : before != null && before != uid;
    if (cancel) ref.read(noticeCleanerProvider).cancel();
  }, fireImmediately: true);
});
