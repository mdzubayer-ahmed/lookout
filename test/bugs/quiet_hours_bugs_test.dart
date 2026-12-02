import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/alert_settings.dart';

/// The first instant of 2026 at which the phone's local offset goes down
/// (the DST fall-back), to the minute, or null in a zone without DST.
DateTime? _fallBack() {
  var t = DateTime.utc(2026);
  final end = DateTime.utc(2027);
  while (t.isBefore(end)) {
    final next = t.add(const Duration(hours: 1));
    if (next.toLocal().timeZoneOffset < t.toLocal().timeZoneOffset) {
      var m = t;
      while (m.toLocal().timeZoneOffset == t.toLocal().timeZoneOffset) {
        m = m.add(const Duration(minutes: 1));
      }
      return m;
    }
    t = next;
  }
  return null;
}

void main() {
  // BUG: B58. AlertPolicy.quietHoursEnd (alert_policy.dart:150-156) builds
  // the end of quiet hours as a local wall-clock DateTime. On the night DST
  // ends, the hour before the change happens twice (St. John's, Nov 1 2026:
  // 01:00-02:00 local runs first in NDT, then again in NST). When quiet hours
  // end inside that repeated hour (for example 22:00-01:30) and the run is
  // in the second pass (01:10 NST = 04:40Z), DateTime(2026, 11, 1, 1, 30)
  // resolves to the FIRST 01:30 (NDT, 04:00Z), which is 40 minutes in the
  // past. AlertCenter then schedules the notice at an instant before now;
  // the real flutter_local_notifications zonedSchedule throws "Must be a
  // date in the future", so the alert is lost for that run (and nothing is
  // marked, so it only comes back a day later).
  // Expected: the quiet-hours end is never before now.
  // The bug needs a DST time zone; run with
  //   TZ=America/St_Johns flutter test test/bugs/quiet_hours_bugs_test.dart
  // Manual run (skips in UTC CI): TZ=America/St_Johns flutter test test/bugs/quiet_hours_bugs_test.dart
  final fallBack = _fallBack();
  final skip = fallBack == null
      ? 'B58 needs a DST time zone: run with TZ=America/St_Johns'
      : null;

  test('B58 quiet hours ending in the repeated hour on DST fall-back end after now', () async {
    final nowUtc = fallBack!.add(const Duration(minutes: 10));
    final nowLocal = nowUtc.toLocal();
    final m = nowLocal.hour * 60 + nowLocal.minute;
    final endMinute = (m + 20) % 1440; // 01:30 in St. John's
    final s = AlertSettings(
      quietStartMinute: (endMinute - 210 + 1440) % 1440, // 22:00
      quietEndMinute: endMinute,
    );
    final end = AlertPolicy.quietHoursEnd(nowLocal, s);
    expect(end, isNotNull);
    expect(
      end!.isAfter(nowLocal),
      isTrue,
      reason:
          'now ${nowUtc.toIso8601String()}, quiet hours end '
          '${end.toUtc().toIso8601String()}',
    );

    final notifications = FakeNotificationRepository();
    final center = AlertCenter(
      ownerUid: 'u1',
      currentUid: () => 'u1',
      settings: FakeSettingsRepository(settings: s),
      notifications: notifications,
      clock: () => nowUtc,
    );
    final result = await center.deliver(
      const AlertNotice(
        kind: NoticeKind.watchAlert,
        title: 'Jazz night: \$79',
        body: 'Below your target of \$80',
        route: '/watches/w1',
        repeatKey: 'watch:w1',
      ),
    );
    expect(result, isA<Deferred>());
    expect(
      (result as Deferred).atUtc.isAfter(nowUtc),
      isTrue,
      reason: 'scheduled at ${result.atUtc.toIso8601String()}',
    );
  }, skip: skip);
}
