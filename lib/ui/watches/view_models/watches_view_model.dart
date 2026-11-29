import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/repository_providers.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/watch.dart';
import '../../core/check_providers.dart';
import '../../core/watch_presentation.dart';

/// The filter chips on Watches (SPEC screen 2).
enum WatchFilter {
  all(WatchCopy.filterAll, WatchCopy.emptyAll),
  deals(WatchCopy.filterDeals, WatchCopy.emptyDeals),
  needsAttention(WatchCopy.filterNeedsAttention, WatchCopy.emptyNeedsAttention);

  const WatchFilter(this.label, this.emptyText);

  final String label;
  final String emptyText;
}

/// One watch card: title, status line in its colour, and the merged
/// screen-reader label ("Sony WH-1000XM5, $129.99, Target met. Opens
/// details.").
class WatchCardData {
  const WatchCardData({
    required this.id,
    required this.title,
    required this.statusLine,
    required this.tone,
  });

  final String id;
  final String title;
  final String statusLine;
  final StatusTone tone;

  bool get needsAttention => tone == StatusTone.attention;

  String get semanticsLabel =>
      '$title, ${statusLine.replaceAll(' · ', ', ')}. Opens details.';
}

/// What the Watches screen shows.
class WatchesState {
  const WatchesState({
    required this.filter,
    this.cards = const [],
    this.loading = false,
    this.error,
  });

  final WatchFilter filter;

  /// Cards for [filter], newest first.
  final List<WatchCardData> cards;
  final bool loading;

  /// SPEC error text, or null.
  final String? error;

  /// The SPEC empty text for [filter] when there are no cards.
  String? get emptyText =>
      !loading && error == null && cards.isEmpty ? filter.emptyText : null;
}

/// The selected chip. Kept apart from [WatchesViewModel] because Riverpod
/// recreates a notifier whenever the watch list changes.
class WatchFilterNotifier extends Notifier<WatchFilter> {
  /// Back to All whenever the signed-in account changes.
  @override
  WatchFilter build() {
    ref.watch(currentUidProvider);
    return WatchFilter.all;
  }

  void select(WatchFilter filter) => state = filter;
}

final watchFilterProvider = NotifierProvider<WatchFilterNotifier, WatchFilter>(
  WatchFilterNotifier.new,
);

/// The signed-in user's watches as a live list (rebuilt for a new uid).
final watchListProvider = StreamProvider<List<Watch>>(
  (ref) => ref.watch(watchRepositoryProvider).watchAll(),
);

/// Watches view model: filters and cards (SPEC screen 2).
class WatchesViewModel extends Notifier<WatchesState> {
  @override
  WatchesState build() {
    final filter = ref.watch(watchFilterProvider);
    final watches = ref.watch(watchListProvider);
    if (watches.hasError && !watches.hasValue) {
      return WatchesState(filter: filter, error: WatchCopy.loadError);
    }
    final list = watches.value;
    if (list == null) return WatchesState(filter: filter, loading: true);

    final now = ref.watch(clockProvider)();
    final presentations = [
      for (final watch in list)
        WatchPresentation(
          watch,
          now: now,
          isGoodDeal: dealScoreFor(ref, watch, now)?.isGoodDeal ?? false,
        ),
    ];
    final cards = [
      for (final p in presentations)
        if (_matches(filter, p)) _card(p),
    ];
    return WatchesState(
      filter: filter,
      cards: cards,
      error: watches.hasError ? WatchCopy.loadError : null,
    );
  }

  static bool _matches(WatchFilter filter, WatchPresentation p) =>
      switch (filter) {
        WatchFilter.all => true,
        WatchFilter.deals => p.isDeal,
        WatchFilter.needsAttention =>
          p.watch.status == WatchStatus.needsAttention,
      };

  static WatchCardData _card(WatchPresentation p) => WatchCardData(
    id: p.watch.id,
    title: p.watch.title,
    statusLine: p.statusLine,
    tone: p.tone,
  );

  /// Tap a chip.
  void select(WatchFilter filter) =>
      ref.read(watchFilterProvider.notifier).select(filter);

  /// Retry after a load error.
  void retry() => ref.invalidate(watchListProvider);
}

final watchesViewModelProvider =
    NotifierProvider<WatchesViewModel, WatchesState>(WatchesViewModel.new);
