import '../../domain/alert_policy.dart';
import '../../domain/models/alert_notice.dart';
import './notification_repository.dart';
import './settings_repository.dart';

/// What happened to a notice.
sealed class AlertDelivery {
  const AlertDelivery();
}

/// Shown now.
final class Delivered extends AlertDelivery {
  const Delivered();
}

/// Inside quiet hours: shown at [atUtc] (their end).
final class Deferred extends AlertDelivery {
  const Deferred(this.atUtc);

  final DateTime atUtc;
}

/// Not shown: inside the repeat window, already alerted, notifications are
/// off, or the account that owns this delivery is no longer signed in.
/// Callers must not read it as "the user saw the notice".
final class Suppressed extends AlertDelivery {
  const Suppressed();
}

/// Applies Repeat alert after, once-per-target-day and quiet hours, then
/// shows or holds a notice (SPEC 4.5). Last-alert times stay on the phone.
class AlertCenter {
  AlertCenter({
    required this.settings,
    required this.notifications,
    required this.clock,
    required this.ownerUid,
    required this.currentUid,
  });

  final SettingsRepository settings;
  final NotificationRepository notifications;
  final DateTime Function() clock;

  /// The account this center delivers for (the one signed in when it was
  /// built). Null means nobody: nothing is delivered.
  final String? ownerUid;

  /// The account signed in right now, read again just before a notice is
  /// shown or held.
  final String? Function() currentUid;

  /// Where a logical key (`watch:<id>`, `board:<bid>:<tid>`, the target-day
  /// key) is stored: under this center's account, so a second account on the
  /// same phone has its own repeat window and dedupe (B78). The logical key
  /// text is unchanged (SPEC 4.6); only the local prefs key gets the uid
  /// prefix. Keys older builds wrote without a prefix are never read, so
  /// they cannot suppress another account's alert; pruning removes them.
  String _stored(String key) => 'u.${ownerUid ?? ''}.$key';

  /// True when the board target-day [dedupeKey] was alerted already.
  Future<bool> alreadyAlerted(String dedupeKey) async =>
      await settings.lastAlertAt(_stored(dedupeKey)) != null;

  /// Forgets last-alert times older than [before].
  Future<void> pruneAlertKeys(DateTime before) =>
      settings.pruneAlertKeys(before);

  Future<void> _tail = Future.value();

  /// One notice at a time, so two overlapping runs in this isolate (Board
  /// details opening during the daily run) cannot both pass the dedupe check
  /// and show the same alert twice. The queue is per isolate: a background
  /// isolate has its own. A duplicate across isolates reuses the stable
  /// notification id, so it replaces the earlier notification.
  Future<AlertDelivery> deliver(AlertNotice notice) {
    final run = _tail.then((_) => _deliver(notice));
    _tail = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// True while the account this center was built for is still the one
  /// signed in. Checked right before a notice is shown or held (B77).
  bool _ownerStillSignedIn() {
    final owner = ownerUid;
    return owner != null && currentUid() == owner;
  }

  Future<AlertDelivery> _deliver(AlertNotice notice) async {
    if (!_ownerStillSignedIn()) return const Suppressed();
    final now = clock();
    final prefs = await settings.alertSettings();
    final dedupe = notice.dedupeKey;
    if (dedupe != null && await alreadyAlerted(dedupe)) {
      return const Suppressed();
    }
    final repeat = notice.repeatKey;
    if (repeat != null &&
        AlertPolicy.suppressed(
          await settings.lastAlertAt(_stored(repeat)),
          now,
          prefs.repeatAfterDays,
        )) {
      return const Suppressed();
    }
    if (!await notifications.enabled()) return const Suppressed();

    // Every await above can outlive the account: a sign-out or an account
    // switch while the check ran. Nothing is shown, held or marked then.
    if (!_ownerStillSignedIn()) return const Suppressed();
    final end = AlertPolicy.quietHoursEnd(now.toLocal(), prefs);
    final AlertDelivery delivery;
    if (end == null) {
      await notifications.show(notice);
      delivery = const Delivered();
    } else {
      final atUtc = end.toUtc();
      await notifications.scheduleAt(notice, atUtc);
      delivery = Deferred(atUtc);
    }
    if (repeat != null) await settings.markAlerted(_stored(repeat), now);
    if (dedupe != null) await settings.markAlerted(_stored(dedupe), now);
    return delivery;
  }
}
