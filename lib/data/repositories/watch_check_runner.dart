import '../../domain/alert_policy.dart';
import '../../domain/check_ids.dart';
import '../../domain/models/check.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/source_read.dart';
import '../../domain/models/watch.dart';
import './check_repository.dart';
import './source_repository.dart';
import './watch_repository.dart';
import 'alert_center.dart';
import 'first_value.dart';
import '../services/page_memory_service.dart';

/// Why a watch was not checked.
enum SkipReason { paused, notDue, missing }

/// The result of checking one watch.
sealed class CheckOutcome {
  const CheckOutcome();
}

/// The value was read and one check saved; [delivery] is set when an alert
/// was raised.
final class CheckSaved extends CheckOutcome {
  const CheckSaved(this.check, this.delivery);

  final Check check;
  final AlertDelivery? delivery;
}

/// The value is gone from the page: the watch needs attention.
final class CheckLost extends CheckOutcome {
  const CheckLost(this.reason);

  final SourceFailure reason;
}

/// A temporary problem (offline, timeout): nothing saved, no status change.
final class CheckFailed extends CheckOutcome {
  const CheckFailed(this.reason);

  final SourceFailure reason;
}

final class CheckSkipped extends CheckOutcome {
  const CheckSkipped(this.why);

  final SkipReason why;
}

/// What one daily run did.
class RunReport {
  const RunReport({
    this.saved = 0,
    this.lost = 0,
    this.failed = 0,
    this.skipped = 0,
    this.stoppedEarly = false,
    this.pruneFailed = false,
  });

  final int saved;
  final int lost;
  final int failed;
  final int skipped;

  /// The time budget ran out before every watch was looked at.
  final bool stoppedEarly;

  /// The alert-key housekeeping threw or timed out. A flag only: no key names or content.
  final bool pruneFailed;
}

/// Checks watches: the daily background run and Check now use the same
/// steps (SPEC 4.4). Pages are read only through [SourceRepository.read],
/// which analyses large pages in a killable isolate. Page text never reaches
/// this class or any log.
class WatchCheckRunner {
  WatchCheckRunner({
    required this.watches,
    required this.checks,
    required this.source,
    required this.alerts,
    required this.clock,
    this.startCutoff = const Duration(minutes: 7, seconds: 30),
    this.dueAfter = AlertPolicy.dailyDueAfter,
    this.readTimeout = const Duration(seconds: 25),
    this.watchTimeout = const Duration(seconds: 60),
    this.pageMemory,
  });

  final WatchRepository watches;
  final CheckRepository checks;
  final SourceRepository source;
  final AlertCenter alerts;
  final DateTime Function() clock;

  /// The change filter's memory (page watches); null keeps no memory.
  final PageMemoryService? pageMemory;

  /// No new check starts after this long into a run.
  final Duration startCutoff;

  /// A watch checked more recently than this is skipped by the daily run.
  final Duration dueAfter;

  /// Safety net around one page read.
  final Duration readTimeout;

  /// Safety net around every step of one watch (reads of the watch, the page
  /// read and the saves). With [startCutoff] it keeps a run under about
  /// 8.5 minutes.
  final Duration watchTimeout;

  /// Longest the alert-key prune may take. A timeout counts as a failed prune:
  /// the checks go on and [RunReport.pruneFailed] is set.
  static const pruneTimeout = Duration(seconds: 5);

  /// Checks every due watch, then stops starting new ones at the cutoff. One
  /// failing watch never stops the others.
  Future<RunReport> runDaily() async {
    final started = clock();
    var saved = 0, lost = 0, failed = 0, skipped = 0;
    var stopped = false;
    var pruneFailed = false;
    final List<Watch> all;
    try {
      all = [...await _first(watches.watchAll())];
    } on Object {
      return const RunReport();
    }
    // Longest-unchecked first (never checked at the front), so the watches at
    // the tail are not starved when the time budget runs out.
    all.sort((a, b) {
      final x = a.lastCheckedAt, y = b.lastCheckedAt;
      if (x == null && y == null) return 0;
      if (x == null) return -1;
      if (y == null) return 1;
      return x.compareTo(y);
    });
    try {
      await alerts
          .pruneAlertKeys(started.subtract(const Duration(days: 30)))
          .timeout(pruneTimeout);
    } on Object {
      // Housekeeping only: a failed prune must not skip today's checks.
      pruneFailed = true;
    }
    for (final watch in all) {
      if (clock().difference(started) >= startCutoff) {
        stopped = true;
        break;
      }
      final outcome = await _guarded(watch, daily: true);
      switch (outcome) {
        case CheckSaved():
          saved++;
        case CheckLost():
          lost++;
        case CheckFailed():
          failed++;
        case CheckSkipped():
          skipped++;
      }
    }
    return RunReport(
      saved: saved,
      lost: lost,
      failed: failed,
      skipped: skipped,
      stoppedEarly: stopped,
      pruneFailed: pruneFailed,
    );
  }

  /// Check now: one watch, any time (the 20 hour rule does not apply).
  Future<CheckOutcome> checkNow(String watchId) async {
    final Watch? watch;
    try {
      watch = await _first(watches.watchOne(watchId));
    } on Object {
      return const CheckFailed(SourceFailure.network);
    }
    if (watch == null) return const CheckSkipped(SkipReason.missing);
    return _guarded(watch, daily: false);
  }

  /// First value of a repository stream; never waits forever.
  Future<T> _first<T>(Stream<T> s) => firstValue(s, within: firstValueTimeout);

  Future<CheckOutcome> _guarded(Watch watch, {required bool daily}) async {
    // `timeout` cannot cancel the work, so the steps that write or notify
    // also look at this deadline (on the injectable clock).
    final deadline = clock().add(watchTimeout);
    try {
      return await _check(
        watch,
        daily: daily,
        deadline: deadline,
      ).timeout(watchTimeout);
    } on Object {
      // Repository or source trouble: this watch fails, the run goes on.
      return const CheckFailed(SourceFailure.network);
    }
  }

  Future<CheckOutcome> _check(
    Watch snapshot, {
    required bool daily,
    required DateTime deadline,
  }) async {
    final now = clock();
    // The watch may have changed since the run started: use its state now.
    final current = await _first(watches.watchOne(snapshot.id));
    if (current == null) return const CheckSkipped(SkipReason.missing);
    final watch = current;
    if (daily) {
      if (watch.status == WatchStatus.paused) {
        return const CheckSkipped(SkipReason.paused);
      }
      final last = watch.lastCheckedAt;
      if (last != null && now.difference(last) < dueAfter) {
        return const CheckSkipped(SkipReason.notDue);
      }
    }
    final SourceRead read;
    try {
      read = await source.read(watch).timeout(readTimeout);
    } on Object {
      return const CheckFailed(SourceFailure.timeout);
    }
    switch (read) {
      case ValueLost(:final reason):
        return _lost(watch, reason, deadline);
      case ValueRead():
        return _saved(watch, read, now, daily: daily, deadline: deadline);
    }
  }

  bool _late(DateTime deadline) => !clock().isBefore(deadline);

  Future<CheckOutcome> _lost(
    Watch watch,
    SourceFailure reason,
    DateTime deadline,
  ) async {
    if (reason.isTransient) return CheckFailed(reason);
    // The watch may have been deleted or paused while its page was read.
    final still = await _first(watches.watchOne(watch.id));
    if (still == null) return const CheckSkipped(SkipReason.missing);
    if (_late(deadline)) return CheckFailed(SourceFailure.timeout);
    // Notice only on the transition into Needs attention (SPEC 4.5).
    if (still.status == WatchStatus.active) {
      await watches.setStatus(still.id, WatchStatus.needsAttention);
      if (_late(deadline)) return CheckLost(reason);
      try {
        await alerts.deliver(AlertPolicy.needsAttention(still));
      } on Object {
        // The status is already changed; a failed notice changes nothing.
      }
    }
    return CheckLost(reason);
  }

  Future<CheckOutcome> _saved(
    Watch watch,
    ValueRead read,
    DateTime now, {
    required bool daily,
    required DateTime deadline,
  }) async {
    // Deleted (or paused by a daily run) while the page was being read?
    final still = await _first(watches.watchOne(watch.id));
    if (still == null) return const CheckSkipped(SkipReason.missing);
    if (daily && still.status == WatchStatus.paused) {
      return const CheckSkipped(SkipReason.paused);
    }
    // Bounded read (not the whole history): the 60-day window plus the
    // earliest and latest-lower checks the deal score reaches back for.
    final earlier = await _first(
      Stream.fromFuture(
        checks.scoreHistory(
          watch.id,
          windowStart: now.subtract(const Duration(days: 60)),
          below: read.value,
        ),
      ),
    );
    final id = daily
        ? CheckIds.daily(watch.id, now)
        : CheckIds.manual(watch.id, now);
    // One scheduled check per watch per UTC day, even across two runs.
    if (earlier.any((c) => c.id == id)) {
      return const CheckSkipped(SkipReason.notDue);
    }
    final previous = earlier.isEmpty ? null : earlier.last;
    final check = Check(
      id: id,
      watchId: watch.id,
      checkedAt: now,
      value: read.value,
      inStock: read.inStock,
      hash: read.hash,
    );
    if (_late(deadline)) return const CheckFailed(SourceFailure.timeout);
    await checks.add(check);
    // The change filter compares the next read with this saved check.
    final prints = read.fingerprints;
    if (prints != null) {
      try {
        await pageMemory?.save(watch.id, prints);
      } on Object {
        // The check is saved; the next read compares with older prints.
      }
    }
    final changed =
        watch.type == WatchType.page &&
        previous?.hash != null &&
        read.hash != previous!.hash;
    await watches.recordCheck(watch.id, check, changedAt: changed ? now : null);
    final notice = AlertPolicy.watchAlert(
      watch: watch,
      latest: check,
      previous: previous,
      history: [...earlier, check],
      now: now,
      pageChange: read.pageChange,
    );
    AlertDelivery? delivery;
    if (notice != null && !_late(deadline)) {
      try {
        delivery = await alerts.deliver(notice);
      } on Object {
        // The check is saved; a failed notification must not undo it.
      }
    }
    return CheckSaved(check, delivery);
  }
}
