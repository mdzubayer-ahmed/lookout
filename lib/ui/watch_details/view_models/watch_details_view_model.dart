import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/watch_check_runner.dart';
import '../../../data/repositories/check_runner_providers.dart';
import '../../../data/repositories/repository_providers.dart';
import '../../../data/repositories/watch_repository.dart';
import '../../../domain/deal_score.dart';
import '../../../domain/models/check.dart';
import '../../../domain/models/condition.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/watch.dart';
import '../../../domain/price_stats.dart';
import '../../../domain/price_text.dart';
import '../../../domain/title_rules.dart';
import '../../core/check_providers.dart';
import '../../core/watch_presentation.dart';
import '../../core/common_copy.dart';
import '../../new_watch/new_watch_copy.dart';
import '../check_copy.dart';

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
    this.checking = false,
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

  /// "Why: ...", or null.
  final String? why;

  /// "Last check: today 8:12 a.m.".
  final String? lastCheck;

  /// Page watches: "Last change: `date`".
  final String? lastChange;

  /// "Source: product data · 46 checks".
  final String? source;

  /// A Check now is running (spinner on the button).
  final bool checking;

  WatchDetailsState withChecking(bool value) => WatchDetailsState(
    phase: phase,
    watch: watch,
    bigValue: bigValue,
    status: status,
    chart: chart,
    fewChecks: fewChecks,
    why: why,
    lastCheck: lastCheck,
    lastChange: lastChange,
    source: source,
    checking: value,
  );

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

/// How long Watch details waits for the first value of a watch.
const firstWatchTimeout = Duration(seconds: 15);

/// [source], with only the FIRST value bounded by [limit]: no value in time
/// (or a source that closes empty) is a [TimeoutException] (Watch details shows the error with Retry). Later
/// events are never timed. Cancelling the listener cancels the timer and the
/// source.
Stream<T> boundFirst<T>(Stream<T> source, Duration limit) {
  late final StreamController<T> out;
  StreamSubscription<T>? sub;
  Timer? timer;
  var gotFirst = false;
  out = StreamController<T>(
    onListen: () {
      timer = Timer(limit, () {
        out.addError(TimeoutException('No first value', limit));
        sub?.cancel();
        out.close();
      });
      sub = source.listen(
        (v) {
          gotFirst = true;
          timer?.cancel();
          out.add(v);
        },
        onError: (Object e, StackTrace st) {
          timer?.cancel();
          out.addError(e, st);
        },
        onDone: () {
          timer?.cancel();
          // Closed with no value at all: the same "no connection" error.
          if (!gotFirst) out.addError(TimeoutException('No first value'));
          out.close();
        },
      );
    },
    onCancel: () {
      timer?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}

/// One watch, live (null once deleted or unknown). Disposed when the screen
/// closes, so reopening it reads afresh. The first value is bounded
/// ([firstWatchTimeout]) so an offline, uncached read ends in the error state.
final watchByIdProvider = StreamProvider.autoDispose.family<Watch?, String>(
  (ref, id) => boundFirst(
    ref.watch(watchRepositoryProvider).watchOne(id),
    firstWatchTimeout,
  ),
);

/// Watch details view model: the watch, its checks, Pause, Resume, Edit
/// and Delete (SPEC screen 5).
class WatchDetailsViewModel extends Notifier<WatchDetailsState> {
  WatchDetailsViewModel(this.watchId);

  final String watchId;

  @override
  WatchDetailsState build() {
    final watch = ref.watch(watchByIdProvider(watchId));
    final checks = ref.watch(watchChecksProvider(watchId));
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
    return _ready(
      w,
      list,
      ref.watch(clockProvider)(),
    ).withChecking(ref.watch(checkingProvider(watchId)));
  }

  static WatchDetailsState _ready(
    Watch w,
    List<Check> allChecks,
    DateTime now,
  ) {
    final score = DealScore.from(allChecks, now);
    final p = WatchPresentation(
      w,
      now: now,
      isGoodDeal: w.type.hasChart && score.isGoodDeal,
    );
    final start = now.subtract(chartWindow);
    // The edge is included (SPEC 4.3).
    final checks = [
      for (final c in allChecks)
        if (!c.checkedAt.isBefore(start)) c,
    ];
    final valued = [
      for (final c in checks)
        if (c.value != null) c,
    ];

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
      why = _why(w, score);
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

  /// The "Why: ..." line from the deal score (SPEC 4.3).
  static String _why(Watch w, DealScore score) {
    final target = w.condition.threshold;
    return 'Why: ${score.why(target: w.targetMet ? target : null)}';
  }

  /// Retry after a load error.
  void retry() {
    ref.invalidate(watchByIdProvider(watchId));
    ref.invalidate(watchChecksProvider(watchId));
  }

  WatchRepository get _watches => ref.read(watchRepositoryProvider);

  /// Runs [action]; returns null on success or the SPEC error text.
  Future<String?> _run(Future<void> Function() action) async {
    try {
      await action();
      return null;
    } on WatchRepositoryException {
      return CommonCopy.noConnection;
    }
  }

  /// Pause: the watch is no longer checked.
  Future<String?> pause() =>
      _run(() => _watches.setStatus(watchId, WatchStatus.paused));

  /// Resume a paused watch: back to the status it had before the pause, so
  /// a Needs attention watch stays that way until a check reads its value
  /// again (SPEC 4.4).
  Future<String?> resume() => _run(
    () => _watches.setStatus(
      watchId,
      state.watch?.statusBeforePause ?? WatchStatus.active,
    ),
  );

  /// Edit sheet Save. Type and link cannot change. [threshold] is kept only
  /// for [ConditionKind.belowTarget].
  Future<String?> edit({
    required String title,
    required ConditionKind kind,
    double? threshold,
  }) async {
    // The view checks too, but the command never trusts it.
    if (TitleRules.problem(title) != null) return NewWatchCopy.titleLength;
    final current = state.watch;
    if (current != null && !current.type.allowedConditions.contains(kind)) {
      return WatchCopy.alertNotAllowed;
    }
    if (kind == ConditionKind.belowTarget &&
        !WatchEditRules.validTarget(threshold)) {
      return NewWatchCopy.targetRange;
    }
    final condition = Condition(
      kind: kind,
      threshold: kind == ConditionKind.belowTarget
          ? (threshold! * 100).round() / 100
          : null,
      currency: current?.condition.currency ?? 'CAD',
    );
    return _run(
      () => _watches.update(
        watchId,
        title: TitleRules.normalize(title),
        condition: condition,
      ),
    );
  }

  /// Check now: the same runner as the daily check, for this watch, at any
  /// time. Returns null on success or the "Check failed: reason" text.
  Future<String?> checkNow() async {
    if (state.checking) return null;
    // Cooldown: a repeat tap within a minute does nothing.
    final lastTap = ref.read(lastCheckNowProvider)[watchId];
    final now = ref.read(clockProvider)();
    if (lastTap != null && now.difference(lastTap) < CheckCopy.cooldown) {
      return null;
    }
    final flag = ref.read(checkingProvider(watchId).notifier);
    final runner = ref.read(watchCheckRunnerProvider);
    flag.set(true);
    try {
      final outcome = await runner.checkNow(watchId);
      // Only a real read starts the cooldown; a failure can be retried.
      if (outcome is CheckSaved || outcome is CheckLost) {
        ref.read(lastCheckNowProvider.notifier).stamp(watchId, now);
      }
      return switch (outcome) {
        CheckSaved() => null,
        CheckLost() => CheckCopy.failed(CheckCopy.lost),
        CheckFailed(:final reason) => CheckCopy.failed(
          CheckCopy.reason(reason),
        ),
        CheckSkipped(why: SkipReason.missing) => CheckCopy.failed(
          CheckCopy.missing,
        ),
        CheckSkipped() => null,
      };
    } finally {
      if (ref.mounted) flag.set(false);
    }
  }

  /// Deletes the watch and its checks.
  Future<String?> delete() => _run(() => _watches.delete(watchId));
}

/// When Check now last started per watch (for the 60 s cooldown). Lives for
/// the app, so leaving and re-opening the screen does not reset it.
class LastCheckNowNotifier extends Notifier<Map<String, DateTime>> {
  @override
  Map<String, DateTime> build() => {};

  void stamp(String watchId, DateTime at) => state = {...state, watchId: at};
}

final lastCheckNowProvider =
    NotifierProvider<LastCheckNowNotifier, Map<String, DateTime>>(
      LastCheckNowNotifier.new,
    );

/// True while a Check now runs for the watch. Kept apart from the view
/// model because Riverpod rebuilds it whenever the watch changes.
class CheckingNotifier extends Notifier<bool> {
  CheckingNotifier(this.watchId);

  final String watchId;

  @override
  bool build() => false;

  void set(bool value) => state = value;
}

final checkingProvider = NotifierProvider.autoDispose
    .family<CheckingNotifier, bool, String>(CheckingNotifier.new);

final watchDetailsViewModelProvider = NotifierProvider.autoDispose
    .family<WatchDetailsViewModel, WatchDetailsState, String>(
      WatchDetailsViewModel.new,
    );

/// Edit sheet validation (SPEC 4.7): title 1-80 chars; a target is a number
/// > 0 and < 100000, required for belowTarget.
abstract final class WatchEditRules {
  /// Counts user-perceived characters, as the field's maxLength does.
  static bool validTitle(String title) {
    return TitleRules.problem(title) == null;
  }

  static const maxTitleLength = 80;

  /// The target rounded to cents, or null unless 0 < cents < 100000 after
  /// rounding (so '0.001' and '99999.999' are rejected).
  static double? parseTarget(String text) {
    final t = text.trim();
    // Comma or space forms ("1,299", "129,99", "1 299,99") read as in New
    // watch. A dot-only number keeps the plain decimal reading so that
    // '12.345' rounds to cents (B3) and is not taken as a thousands dot.
    final plain = !t.contains(RegExp(r'[,\s]'));
    final v = plain
        ? double.tryParse(t.replaceFirst(r'$', ''))
        : PriceText.parseAmount(t);
    // Range first: (1e307 * 100).round() would overflow and throw.
    if (v == null || !v.isFinite || v <= 0 || v >= 100000) return null;
    final cents = (v * 100).round();
    return cents > 0 && cents < 100000 * 100 ? cents / 100 : null;
  }

  /// True for a finite target with 0 < cents < 100000 * 100, the range
  /// [parseTarget] accepts (B68: the edit command checks it too).
  static bool validTarget(double? target) {
    if (target == null || !target.isFinite) return false;
    if (target <= 0 || target >= 100000) return false;
    final cents = (target * 100).round();
    return cents > 0 && cents < 100000 * 100;
  }

  static bool valid(String title, ConditionKind kind, String target) =>
      validTitle(title) &&
      (kind != ConditionKind.belowTarget || parseTarget(target) != null);
}
