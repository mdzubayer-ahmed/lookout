import '../../domain/models/enums.dart';
import '../../domain/off_sale.dart';
import '../../domain/models/watch.dart';

/// User-facing text for screens 2 and 5, word for word from SPEC.md.
abstract final class WatchCopy {
  static const watchesTitle = 'Watches';
  static const alertNotAllowed = 'Pick an alert that fits this watch.';
  static const filterAll = 'All';
  static const filterDeals = 'Deals';
  static const filterNeedsAttention = 'Needs attention';
  static const ask = '+ Ask';
  static const emptyAll =
      'No watches yet. Tap + Ask and tell Lookout what you are waiting for.';
  static const emptyDeals = 'No deals right now.';
  static const emptyNeedsAttention = 'Every watch is working.';
  static const loadError = 'Could not load your watches.';
  static const retry = 'Retry';
  static const notificationsOff =
      'Notifications are off, so Lookout cannot alert you.';
  static const turnOn = 'Turn on';

  static const goodDeal = 'Good deal';
  static const targetMet = 'Target met';
  static const onSale = 'On sale';
  static const notOnSale = 'Not on sale yet';
  static const inStock = 'In stock';
  static const backInStock = 'Back in stock';
  static const outOfStock = 'Out of stock';
  static const noChange = 'No change';
  static const changed = 'Changed';
  static const needsAttention = 'Needs attention';
  static const paused = 'Paused';

  static const checkNow = 'Check now';
  static const edit = 'Edit';
  static const pause = 'Pause';
  static const resume = 'Resume';
  static const save = 'Save';
  static const deleteWatch = 'Delete watch';
  static const deleteConfirm =
      'Delete this watch and its checks? This cannot be undone.';
  static const needsAttentionBanner =
      'Lookout could not find the value on the page. Confirm it again.';
  static const confirmValue = 'Confirm value';
  static const detailsError = 'Could not load this watch.';
  static const notFound = 'This watch no longer exists.';
  static const backToWatches = 'Back to Watches';
  static const fewChecks = 'The chart appears after the second check.';
}

/// Which status colour a line or chip uses (DESIGN.md Status chip).
enum StatusTone { good, info, neutral, attention, plain }

/// A status word with its colour.
class StatusLabel {
  const StatusLabel(this.text, this.tone);

  final String text;
  final StatusTone tone;

  @override
  bool operator ==(Object other) =>
      other is StatusLabel && other.text == text && other.tone == tone;

  @override
  int get hashCode => Object.hash(text, tone);
}

/// "$129.99": always two decimals.
String formatPrice(double value) => '\$${value.toStringAsFixed(2)}';

/// "$79", "$169", "$129.99": cents only when there are any.
String formatShortPrice(double value) {
  final cents = (value * 100).round();
  return cents % 100 == 0
      ? '\$${cents ~/ 100}'
      : '\$${(cents / 100).toStringAsFixed(2)}';
}

/// "6 h ago". Under an hour "`n` min ago", from 48 h "`n` d ago".
String formatAge(DateTime time, DateTime now) {
  final age = now.difference(time);
  if (age.inMinutes < 60) return '${age.inMinutes.clamp(0, 59)} min ago';
  if (age.inHours < 48) return '${age.inHours} h ago';
  return '${age.inDays} d ago';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "8:12 a.m.", "12:05 p.m.".
String formatClock(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${t.hour < 12 ? 'a.m.' : 'p.m.'}';
}

/// "today 8:12 a.m.", "yesterday 6:00 p.m.", "Nov 3 8:12 a.m.".
String formatWhen(DateTime t, DateTime now) {
  final day = DateTime.utc(t.year, t.month, t.day);
  final today = DateTime.utc(now.year, now.month, now.day);
  final days = today.difference(day).inDays;
  final date = switch (days) {
    0 => 'today',
    1 => 'yesterday',
    _ => '${_months[t.month - 1]} ${t.day}',
  };
  return '$date ${formatClock(t)}';
}

/// What the Watches card and Watch details say about a watch (SPEC screens
/// 2 and 5). [isGoodDeal] comes from the deal score (T05); until then it is
/// always false, so price watches show "Target met" or just the price.
class WatchPresentation {
  const WatchPresentation(
    this.watch, {
    required this.now,
    this.isGoodDeal = false,
  });

  final Watch watch;
  final DateTime now;
  final bool isGoodDeal;

  bool get _active => watch.status == WatchStatus.active;

  /// Shown under the Deals filter: a good deal or a target met now.
  ///
  /// A tickets or stock watch whose latest check is off sale / out of stock
  /// is not a deal, whatever its older value was (B50). The deal score may
  /// still use that value for display (D11).
  bool get isDeal =>
      _active &&
      !isOffSale(watch.type, watch.lastInStock) &&
      (isGoodDeal || watch.targetMet);

  /// The status word: chip on details, second part of the card line.
  StatusLabel? get status {
    switch (watch.status) {
      case WatchStatus.paused:
        return const StatusLabel(WatchCopy.paused, StatusTone.neutral);
      case WatchStatus.needsAttention:
        return const StatusLabel(
          WatchCopy.needsAttention,
          StatusTone.attention,
        );
      case WatchStatus.active:
        break;
    }
    switch (watch.type) {
      case WatchType.price:
        return _dealStatus;
      case WatchType.tickets:
        if (watch.lastInStock != true) {
          return const StatusLabel(WatchCopy.notOnSale, StatusTone.neutral);
        }
        return _dealStatus ??
            const StatusLabel(WatchCopy.onSale, StatusTone.info);
      case WatchType.stock:
        return watch.lastInStock == true
            ? const StatusLabel(WatchCopy.inStock, StatusTone.good)
            : const StatusLabel(WatchCopy.outOfStock, StatusTone.neutral);
      case WatchType.page:
        return _pageChanged
            ? const StatusLabel(WatchCopy.changed, StatusTone.info)
            : const StatusLabel(WatchCopy.noChange, StatusTone.neutral);
    }
  }

  /// A good deal wins over a met target (SPEC 4.3).
  StatusLabel? get _dealStatus {
    if (isGoodDeal) {
      return const StatusLabel(WatchCopy.goodDeal, StatusTone.good);
    }
    if (watch.targetMet) {
      return const StatusLabel(WatchCopy.targetMet, StatusTone.good);
    }
    return null;
  }

  bool get _pageChanged {
    final changed = watch.lastChangedAt;
    final checked = watch.lastCheckedAt;
    return changed != null && checked != null && !changed.isBefore(checked);
  }

  /// The big value on Watch details: "$129.99", "From $79", "In stock",
  /// "No change".
  String get bigValue {
    final v = watch.lastValue;
    switch (watch.type) {
      case WatchType.price:
        return v == null ? '' : formatPrice(v);
      case WatchType.tickets:
        if (watch.lastInStock != true) return WatchCopy.notOnSale;
        return v == null ? WatchCopy.onSale : 'From ${formatShortPrice(v)}';
      case WatchType.stock:
        return watch.lastInStock == true
            ? WatchCopy.inStock
            : WatchCopy.outOfStock;
      case WatchType.page:
        return _pageChanged ? WatchCopy.changed : WatchCopy.noChange;
    }
  }

  /// The card's second line, e.g. "$129.99 · Good deal", "From $79 · On
  /// sale", "No change · 6 h ago", "Needs attention", "Paused".
  String get statusLine {
    final s = status;
    if (!_active || s == null) {
      return s?.text ?? bigValue;
    }
    switch (watch.type) {
      case WatchType.price:
        return '$bigValue · ${s.text}';
      case WatchType.tickets:
        final v = watch.lastValue;
        if (watch.lastInStock != true || v == null) return s.text;
        return 'From ${formatShortPrice(v)} · ${s.text}';
      case WatchType.stock:
        return s.text;
      case WatchType.page:
        final at = _pageChanged ? watch.lastChangedAt : watch.lastCheckedAt;
        return at == null ? s.text : '${s.text} · ${formatAge(at, now)}';
    }
  }

  /// Tone of [statusLine]; plain (secondary text) when there is no status.
  StatusTone get tone => status?.tone ?? StatusTone.plain;
}
