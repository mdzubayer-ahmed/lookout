import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/repository_providers.dart';
import '../../../data/repositories/watch_repository.dart';
import '../../../domain/models/check.dart';
import '../../../domain/models/condition.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/watch.dart';
import '../../../domain/price_stats.dart';
import '../../core/watch_presentation.dart';
import '../../sign_in/view_models/sign_in_view_model.dart' show SignInCopy;

/// The chart window (SPEC 4.3): checks with checkedAt >= now - 60 days.
const chartWindow = Duration(days: 60);

/// What Watch details shows.
enum DetailsPhase { loading, error, notFound, ready }

/// One point of the price chart: days since the window start, and value.
typedef ChartPoint = ({double day, double value});

/// The line chart of the last 60 days, with its median and target lines.
class ChartData {
  const ChartData({
    required this.points,
    required this.median,
    required this.target,
    required this.latestTone,
  });

  /// Oldest first; the last one is the latest check.
  final List<ChartPoint> points;
  final double median;
  final double? target;
  final StatusTone latestTone;

  /// "median $169".
  String get medianLabel => 'median ${formatShortPrice(median)}';

  /// "target $150", or null without a target.
  String? get targetLabel =>
      target == null ? null : 'target ${formatShortPrice(target!)}';

  /// Text summary for screen readers (DESIGN.md Accessibility).
  String get summary {
    final parts = [
      'Now ${formatShortPrice(points.last.value)}',
      'median ${formatShortPrice(median)}',
      if (target != null) 'target ${formatShortPrice(target!)}',
    ];
    return 'Price history, ${points.length} checks. ${parts.join(', ')}.';
  }
}

/// State of Watch details (SPEC screen 5).
class WatchDetailsState {
  const WatchDetailsState({
    required this.phase,
    this.watch,
    this.bigValue = '',
    this.status,
    this.chart,
    this.fewChecks = false,
    this.why,
    this.lastCheck,
    this.lastChange,
    this.source,
  });

  final DetailsPhase phase;
  final Watch? watch;

  /// "$129.99", "From $79", "No change".
  final String bigValue;

  /// The status chip, or null when there is nothing to say.
  final StatusLabel? status;

  /// The chart, when the type has one and there are at least 2 values.
  final ChartData? chart;

  /// A chart type with fewer than 2 values: show
  /// [WatchCopy.fewChecks] instead of the chart.
  final bool fewChecks;

  /// "Why: ..." (placeholder until the deal score, T05), or null.
  final String? why;

  /// "Last check: today 8:12 a.m.".
  final String? lastCheck;

  /// Page watches: "Last change: `date`".
  final String? lastChange;

  /// "Source: product data · 46 checks".
  final String? source;

  String get title => watch?.title ?? '';
  bool get isPaused => watch?.status == WatchStatus.paused;
  bool get needsAttention => watch?.status == WatchStatus.needsAttention;
}

/// Where the value came from, as the user reads it (SPEC screens 4 and 5).
String sourceLabel(SourceKind kind) => switch (kind) {
  SourceKind.jsonld => 'product data',
  SourceKind.ticketmaster => 'Ticketmaster',
  SourceKind.microdata => 'page microdata',
  SourceKind.locator => 'page text',
};

/// One watch, live (null once deleted or unknown).
final watchByIdProvider = StreamProvider.family<Watch?, String>(
  (ref, id) => ref.watch(watchRepositoryProvider).watchOne(id),
);

/// The watch's checks in the 60-day window, live.
final windowChecksProvider = StreamProvider.family<List<Check>, String>((
  ref,
  id,
) {
  final since = ref.read(clockProvider)().subtract(chartWindow);
  return ref.watch(checkRepositoryProvider).forWatch(id, since: since);
});

/// Watch details view model: the watch, its checks, Pause, Resume, Edit
/// and Delete (SPEC screen 5).
class WatchDetailsViewModel extends Notifier<WatchDetailsState> {
  WatchDetailsViewModel(this.watchId);

  final String watchId;

  @override
  WatchDetailsState build() {
    final watch = ref.watch(watchByIdProvider(watchId));
    final checks = ref.watch(windowChecksProvider(watchId));
    if (watch.hasError || checks.hasError) {
      return const WatchDetailsState(phase: DetailsPhase.error);
    }
    if (!watch.hasValue) {
      return const WatchDetailsState(phase: DetailsPhase.loading);
    }
    final w = watch.value;
    if (w == null) return const WatchDetailsState(phase: DetailsPhase.notFound);
    final list = checks.value;
    if (list == null) {
      return const WatchDetailsState(phase: DetailsPhase.loading);
    }
    return _ready(w, list, ref.read(clockProvider)());
  }

  static WatchDetailsState _ready(Watch w, List<Check> checks, DateTime now) {
    final p = WatchPresentation(w, now: now);
    final valued = [
      for (final c in checks)
        if (c.value != null) c,
    ];
    final start = now.subtract(chartWindow);

    ChartData? chart;
    String? why;
    if (w.type.hasChart) {
      final median = medianOf(valued.map((c) => c.value!));
      if (valued.length >= 2 && median != null) {
        chart = ChartData(
          points: [
            for (final c in valued)
              (
                day: c.checkedAt.difference(start).inMinutes / (24 * 60),
                value: c.value!,
              ),
          ],
          median: median,
          target: w.condition.threshold,
          latestTone: p.tone,
        );
      }
      why = _whyPlaceholder(w, valued.length);
    }
    final checkedAt = w.lastCheckedAt;
    final changedAt = w.lastChangedAt;
    final count = checks.length;
    return WatchDetailsState(
      phase: DetailsPhase.ready,
      watch: w,
      bigValue: p.bigValue,
      status: p.status,
      chart: chart,
      fewChecks: w.type.hasChart && chart == null,
      why: why,
      lastCheck: checkedAt == null
          ? null
          : 'Last check: ${formatWhen(checkedAt, now)}',
      lastChange: w.type == WatchType.page && changedAt != null
          ? 'Last change: ${formatWhen(changedAt, now)}'
          : null,
      source:
          'Source: ${sourceLabel(w.sourceKind)} · $count '
          '${count == 1 ? 'check' : 'checks'}',
    );
  }

  /// SPEC 4.3 "Why" lines that need no deal score. The good-deal and
  /// median lines arrive with `DealScore` (T05).
  static String? _whyPlaceholder(Watch w, int n) {
    final target = w.condition.threshold;
    if (w.targetMet && target != null) {
      return 'Why: at or below your ${formatShortPrice(target)} target.';
    }
    if (n < 7) return 'Why: Not enough history yet ($n of 7 checks).';
    return null;
  }

  /// Retry after a load error.
  void retry() {
    ref.invalidate(watchByIdProvider(watchId));
    ref.invalidate(windowChecksProvider(watchId));
  }

  WatchRepository get _watches => ref.read(watchRepositoryProvider);

  /// Runs [action]; returns null on success or the SPEC error text.
  Future<String?> _run(Future<void> Function() action) async {
    try {
      await action();
      return null;
    } on WatchRepositoryException {
      return SignInCopy.noConnection;
    }
  }

  /// Pause: the watch is no longer checked.
  Future<String?> pause() =>
      _run(() => _watches.setStatus(watchId, WatchStatus.paused));

  /// Resume a paused watch.
  Future<String?> resume() =>
      _run(() => _watches.setStatus(watchId, WatchStatus.active));

  /// Edit sheet Save. Type and link cannot change. [threshold] is kept only
  /// for [ConditionKind.belowTarget].
  Future<String?> edit({
    required String title,
    required ConditionKind kind,
    double? threshold,
  }) {
    final current = state.watch;
    final condition = Condition(
      kind: kind,
      threshold: kind == ConditionKind.belowTarget ? threshold : null,
      currency: current?.condition.currency ?? 'CAD',
    );
    return _run(
      () => _watches.update(watchId, title: title.trim(), condition: condition),
    );
  }

  /// Deletes the watch and its checks.
  Future<String?> delete() => _run(() => _watches.delete(watchId));
}

final watchDetailsViewModelProvider =
    NotifierProvider.family<WatchDetailsViewModel, WatchDetailsState, String>(
      WatchDetailsViewModel.new,
    );

/// Edit sheet validation (SPEC 4.7): title 1-80 chars; a target is a number
/// > 0 and < 100000, required for belowTarget.
abstract final class WatchEditRules {
  static bool validTitle(String title) {
    final t = title.trim();
    return t.isNotEmpty && t.length <= 80;
  }

  static double? parseTarget(String text) {
    final v = double.tryParse(text.trim().replaceFirst(r'$', ''));
    return v != null && v > 0 && v < 100000 ? v : null;
  }

  static bool valid(String title, ConditionKind kind, String target) =>
      validTitle(title) &&
      (kind != ConditionKind.belowTarget || parseTarget(target) != null);
}
