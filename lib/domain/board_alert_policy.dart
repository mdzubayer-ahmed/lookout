import 'package:characters/characters.dart';

import 'deal_score.dart';
import 'models/board_check.dart';
import 'models/board_target.dart';
import 'models/check.dart';
import 'models/enums.dart';
import 'price_stats.dart';

/// A board alert for one target on one UTC day (SPEC 4.6).
class BoardAlert {
  const BoardAlert({
    required this.boardId,
    required this.targetId,
    required this.day,
    required this.seenBy,
    required this.reason,
  });

  final String boardId;
  final String targetId;

  /// Midnight UTC of the day the rule held.
  final DateTime day;

  /// Members whose check on [day] met the condition.
  final int seenBy;

  /// "Jazz night on sale. Seen by 3 members."
  final String reason;

  /// Kept on the phone so a target-day alerts once.
  String get dedupeKey => 'board:$boardId:$targetId:${BoardCheck.dayKey(day)}';

  @override
  String toString() => 'BoardAlert($dedupeKey, $seenBy)';
}

/// Pure board alert rules (SPEC 4.6). Storage of the already-alerted keys,
/// notifications and quiet hours belong to the runner (T09).
abstract final class BoardAlertPolicy {
  /// Distinct members needed on one day.
  static const minMembers = 2;

  /// The alerts for today and the previous UTC day of [now]; older days are
  /// never alerted. Keys in [alerted] are skipped. Oldest day first.
  static List<BoardAlert> evaluateRecent(
    String boardId,
    BoardTarget target,
    List<BoardCheck> checks,
    DateTime now, {
    Set<String> alerted = const {},
  }) {
    final today = BoardCheck.dayOf(now);
    return [
      for (final day in [today.subtract(const Duration(days: 1)), today])
        ?evaluate(boardId, target, checks, day, alerted: alerted),
    ];
  }

  /// The alert for [target] on UTC day [utcDay], or null.
  static BoardAlert? evaluate(
    String boardId,
    BoardTarget target,
    List<BoardCheck> checks,
    DateTime utcDay, {
    Set<String> alerted = const {},
  }) {
    final day = BoardCheck.dayOf(utcDay);
    final seenBy = _meeting(target, checks, day);
    if (seenBy < minMembers) return null;
    final kind = target.condition.kind;
    if (kind == ConditionKind.onSale || kind == ConditionKind.backInStock) {
      final before = day.subtract(const Duration(days: 1));
      if (_meeting(target, checks, before) >= minMembers) return null;
    }
    final alert = BoardAlert(
      boardId: boardId,
      targetId: target.id,
      day: day,
      seenBy: seenBy,
      reason:
          '${_shortTitle(target.title)} ${_phrase(target)}. '
          'Seen by $seenBy members.',
    );
    return alerted.contains(alert.dedupeKey) ? null : alert;
  }

  /// Longest short title (SPEC 6), in user-perceived characters.
  static const shortTitleMax = 30;

  /// "Jazz night, Mary Brown's Ctr" -> "Jazz night": up to the first comma,
  /// at most [shortTitleMax] characters.
  static String _shortTitle(String title) {
    final comma = title.indexOf(',');
    final head = (comma > 0 ? title.substring(0, comma) : title).trim();
    return head.characters.take(shortTitleMax).toString().trim();
  }

  static String _phrase(BoardTarget t) => switch (t.condition.kind) {
    ConditionKind.onSale => 'on sale',
    ConditionKind.backInStock => 'back in stock',
    ConditionKind.goodDeal => 'is a good deal',
    ConditionKind.belowTarget || ConditionKind.pageChange =>
      t.condition.threshold == null
          ? 'met the target'
          : 'is at or below ${_price(t.condition.threshold!)}',
  };

  static String _price(double v) {
    final c = (v * 100).round();
    return c % 100 == 0 ? '\$${c ~/ 100}' : '\$${(c / 100).toStringAsFixed(2)}';
  }

  /// Distinct members whose check on [day] meets the condition.
  static int _meeting(BoardTarget t, List<BoardCheck> checks, DateTime day) {
    final onDay = [
      for (final c in checks)
        if (c.targetId == t.id && BoardCheck.dayOf(c.checkedAt) == day) c,
    ];
    final members = <String>{};
    for (final c in onDay) {
      if (_meets(t, checks, day, c)) members.add(c.uid);
    }
    return members.length;
  }

  static bool _meets(
    BoardTarget t,
    List<BoardCheck> checks,
    DateTime day,
    BoardCheck c,
  ) {
    final v = c.value;
    switch (t.condition.kind) {
      case ConditionKind.belowTarget:
        final limit = t.condition.threshold;
        return v != null && limit != null && v <= limit;
      case ConditionKind.onSale:
      case ConditionKind.backInStock:
        return c.inStock ?? v != null;
      case ConditionKind.goodDeal:
        return v != null && _isGoodDeal(t, checks, day, v);
      case ConditionKind.pageChange:
        return false;
    }
  }

  /// The member's value against the target's daily series: the median of
  /// each earlier day's member values, then this member's value as the
  /// latest point.
  static bool _isGoodDeal(
    BoardTarget t,
    List<BoardCheck> checks,
    DateTime day,
    double value,
  ) {
    final byDay = <DateTime, List<double>>{};
    for (final c in checks) {
      final v = c.value;
      final d = BoardCheck.dayOf(c.checkedAt);
      if (c.targetId == t.id && v != null && d.isBefore(day)) {
        byDay.putIfAbsent(d, () => []).add(v);
      }
    }
    DateTime at(DateTime d) => d.add(const Duration(hours: 12));
    final series = [
      for (final e in byDay.entries)
        Check(
          id: BoardCheck.dayKey(e.key),
          watchId: t.id,
          checkedAt: at(e.key),
          value: medianOf(e.value),
        ),
      Check(id: 'now', watchId: t.id, checkedAt: at(day), value: value),
    ];
    return DealScore.from(series, at(day)).isGoodDeal;
  }
}
