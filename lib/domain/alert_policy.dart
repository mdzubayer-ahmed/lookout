import 'deal_score.dart';
import 'models/alert_notice.dart';
import 'models/alert_settings.dart';
import 'models/check.dart';
import 'models/enums.dart';
import 'models/source_read.dart';
import 'models/watch.dart';
import 'board_alert_policy.dart';
import 'change_filter.dart';
import 'money_text.dart';
import 'off_sale.dart';
import 'notice_text.dart';
import 'short_title.dart';

/// Which failures mean "try again tomorrow" and not "the value is gone".
extension SourceFailureKind on SourceFailure {
  bool get isTransient => switch (this) {
    SourceFailure.timeout ||
    SourceFailure.network ||
    SourceFailure.dns ||
    SourceFailure.httpStatus => true,
    _ => false,
  };
}

/// Pure alert rules (SPEC 4.5, screen 6). No storage, no clock reads.
abstract final class AlertPolicy {
  /// The alert for a watch whose newest reading is [latest], or null.
  /// [previous] is the check before it; [history] holds every check of the
  /// watch including [latest] (for the deal score).
  static AlertNotice? watchAlert({
    required Watch watch,
    required Check latest,
    required Check? previous,
    required List<Check> history,
    required DateTime now,
    PageChange? pageChange,
  }) {
    final c = watch.condition;
    String? reason;
    String? headline;
    final deal = DealScore.from(history, now);
    // No deal reading when the latest check has no value or is off sale.
    final dealOk =
        latest.value != null && !isOffSale(watch.type, latest.inStock);
    switch (c.kind) {
      case ConditionKind.belowTarget:
        final v = latest.value;
        final t = c.threshold;
        if (dealOk && v != null && t != null && v <= t) {
          reason = deal.notificationReason(target: t);
        }
      case ConditionKind.goodDeal:
        // No deal alert from an older value when the latest check has none
        // (off sale / out of stock, B48).
        if (dealOk) {
          reason = deal.notificationReason();
        }
      case ConditionKind.backInStock:
        if (previous != null && _on(previous) == false && _on(latest) == true) {
          reason = 'Back in stock';
          headline = 'back in stock';
        }
      case ConditionKind.onSale:
        if (previous != null && _on(previous) == false && _on(latest) == true) {
          reason = 'On sale now';
          headline = 'on sale';
        }
      case ConditionKind.pageChange:
        final h = latest.hash;
        final p = previous?.hash;
        // The change filter: only new text about the goal alerts. With no
        // judgement (nothing saved to compare) every change alerts.
        final matched = pageChange?.matched;
        if (h != null &&
            p != null &&
            h != p &&
            (pageChange?.relevant ?? true)) {
          reason = matched == null
              ? 'The page you watch has changed'
              : 'New on the page: ${NoticeText.clean(matched)}';
          headline = matched == null ? 'page changed' : 'new match';
        }
    }
    // Price and tickets watches always also alert on a good deal (SPEC 4.1);
    // the deal reason wins over the condition's own text.
    if (watch.type == WatchType.price || watch.type == WatchType.tickets) {
      if (dealOk && deal.isGoodDeal) {
        reason = deal.notificationReason() ?? reason;
      }
    }
    if (reason == null) return null;
    final v = latest.value;
    final head = v != null ? MoneyText.format(v) : (headline ?? 'alert');
    return AlertNotice(
      kind: NoticeKind.watchAlert,
      title: '${shortTitle(watch.title)}: $head',
      body: reason,
      route: '/watches/${watch.id}',
      repeatKey: 'watch:${watch.id}',
    );
  }

  /// In stock / on sale at [c]; a price with no flag counts as on sale
  /// (as for board checks).
  static bool? _on(Check c) => c.inStock ?? (c.value != null);

  /// The notice for a watch that just became Needs attention.
  static AlertNotice needsAttention(Watch watch) => AlertNotice(
    kind: NoticeKind.needsAttention,
    title: '${shortTitle(watch.title)}: needs attention',
    body: 'Open Lookout to fix this watch.',
    route: '/watches/${watch.id}',
  );

  /// The notice for a board alert (SPEC screen 6).
  static AlertNotice boardAlert(BoardAlert alert, String boardName) =>
      AlertNotice(
        kind: NoticeKind.boardAlert,
        title: 'Board: ${NoticeText.clean(boardName)}',
        body: alert.reason,
        route: '/boards/${alert.boardId}',
        repeatKey: 'board:${alert.boardId}:${alert.targetId}',
        dedupeKey: alert.dedupeKey,
      );

  /// True while an earlier alert at [last] is still inside the repeat
  /// window of [repeatAfterDays] days.
  ///
  /// The daily run checks a watch once it is [dailyDueAfter] old, so the
  /// window is R x 24 h minus that slack: the next daily run after R days
  /// is not swallowed by a few seconds of jitter (B49).
  static bool suppressed(DateTime? last, DateTime now, int repeatAfterDays) =>
      last != null &&
      now.difference(last) <
          Duration(days: repeatAfterDays) - (_day - dailyDueAfter);

  static const _day = Duration(days: 1);

  /// How old a watch's last check must be before the daily run checks it
  /// again (SPEC 4.4: about every 24 h, with slack for scheduler drift).
  static const dailyDueAfter = Duration(hours: 20);

  /// When [nowLocal] is inside quiet hours, the local time they end;
  /// otherwise null. Start is inclusive, end exclusive.
  static DateTime? quietHoursEnd(DateTime nowLocal, AlertSettings s) {
    if (!s.hasQuietHours) return null;
    final m = nowLocal.hour * 60 + nowLocal.minute;
    final start = s.quietStartMinute;
    final end = s.quietEndMinute;
    final inside = start < end
        ? (m >= start && m < end)
        : (m >= start || m < end);
    if (!inside) return null;
    // Same day when the end is still ahead today, else tomorrow.
    final addDay = m < end ? 0 : 1;
    final wall = DateTime(
      nowLocal.year,
      nowLocal.month,
      nowLocal.day + addDay,
      end ~/ 60,
      end % 60,
    );
    if (wall.isAfter(nowLocal)) return wall;
    // DST fall-back: the wall-clock time resolved to the first pass of a
    // repeated hour, before now (B58). Count the minutes from now instead.
    final minutes = (end - m + 1440) % 1440;
    return nowLocal
        .add(Duration(minutes: minutes == 0 ? 1440 : minutes))
        .subtract(Duration(seconds: nowLocal.second));
  }
}
