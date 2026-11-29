import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/ui/core/watch_presentation.dart';
import 'package:lookout/ui/core/check_providers.dart';
import 'package:lookout/ui/watch_details/view_models/watch_details_view_model.dart';
import 'package:lookout/ui/watches/view_models/watches_view_model.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  late WatchFakes fakes;
  late ProviderContainer container;

  setUp(() {
    fakes = WatchFakes();
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
    // Keep the view models alive between reads.
    container.listen(watchesViewModelProvider, (_, _) {});
  });

  Future<WatchesState> settled() async {
    await container.read(watchListProvider.future);
    await Future<void>.delayed(Duration.zero);
    return container.read(watchesViewModelProvider);
  }

  Future<void> details(String id) async {
    container.listen(watchDetailsViewModelProvider(id), (_, _) {});
    await container.read(watchByIdProvider(id).future);
    await container.read(watchChecksProvider(id).future);
  }

  WatchesViewModel vm() => container.read(watchesViewModelProvider.notifier);

  test('starts loading, then All shows the four wireframe cards', () async {
    final fresh = ProviderContainer(overrides: WatchFakes().overrides);
    addTearDown(fresh.dispose);
    expect(fresh.read(watchesViewModelProvider).loading, isTrue);
    final state = await settled();
    expect(state.filter, WatchFilter.all);
    expect(state.cards, hasLength(4));
    expect(state.cards.map((c) => (c.title, c.statusLine)), [
      ('Sony WH-1000XM5', r'$129.99 · Good deal'),
      ('Jazz night tickets', r'From $79 · On sale'),
      ('MUN exam schedule page', 'No change · 6 h ago'),
      ('Winter tires 205/55R16', 'Needs attention'),
    ]);
    expect(state.cards.last.needsAttention, isTrue);
    expect(
      state.cards.first.semanticsLabel,
      r'Sony WH-1000XM5, $129.99, Good deal. Opens details.',
    );
  });

  test('Needs attention shows Winter tires only', () async {
    await settled();
    vm().select(WatchFilter.needsAttention);
    final state = container.read(watchesViewModelProvider);
    expect(state.cards.map((c) => c.title), ['Winter tires 205/55R16']);
  });

  test('Deals shows the good deal (Sony) only', () async {
    await settled();
    vm().select(WatchFilter.deals);
    final state = container.read(watchesViewModelProvider);
    expect(state.cards.map((c) => c.id), [SampleData.sonyId]);
  });

  test('while checks load, a card keeps its score-free status', () async {
    final loading = ProviderContainer(
      overrides: [
        ...fakes.overrides,
        watchChecksProvider(SampleData.sonyId)
            .overrideWith((ref) => StreamController<List<Check>>().stream),
      ],
    );
    addTearDown(loading.dispose);
    loading.listen(watchesViewModelProvider, (_, _) {});
    await loading.read(watchListProvider.future);
    await Future<void>.delayed(Duration.zero);
    final sony = loading
        .read(watchesViewModelProvider)
        .cards
        .firstWhere((c) => c.id == SampleData.sonyId);
    // No score yet: the target-met status, never a stale Good deal.
    expect(sony.statusLine, r'$129.99 · Target met');
  });

  test('pause shows "Paused" on the card, resume restores it', () async {
    await settled();
    await details(SampleData.sonyId);
    final details_ = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );

    expect(await details_.pause(), isNull);
    var state = await settled();
    expect(state.cards.first.statusLine, WatchCopy.paused);
    expect(
      container.read(watchDetailsViewModelProvider(SampleData.sonyId)).isPaused,
      isTrue,
    );

    vm().select(WatchFilter.deals);
    expect(container.read(watchesViewModelProvider).cards, isEmpty);
    expect(
      container.read(watchesViewModelProvider).emptyText,
      WatchCopy.emptyDeals,
    );

    await container
        .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
        .resume();
    vm().select(WatchFilter.all);
    state = await settled();
    expect(state.cards.first.statusLine, r'$129.99 · Good deal');
  });

  test('delete removes the watch and its checks', () async {
    await settled();
    await details(SampleData.sonyId);
    expect(
      fakes.checks.all.where((c) => c.watchId == SampleData.sonyId),
      hasLength(47),
    );

    expect(
      await container
          .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
          .delete(),
      isNull,
    );
    final state = await settled();
    expect(state.cards, hasLength(3));
    expect(state.cards.map((c) => c.id), isNot(contains(SampleData.sonyId)));
    expect(
      fakes.checks.all.where((c) => c.watchId == SampleData.sonyId),
      isEmpty,
    );
    expect(fakes.checks.all, isNotEmpty);
  });

  test('the filter resets to All when the account changes', () async {
    await settled();
    vm().select(WatchFilter.needsAttention);
    expect(
      container.read(watchesViewModelProvider).filter,
      WatchFilter.needsAttention,
    );
    await fakes.auth.signOut();
    await Future<void>.delayed(Duration.zero);
    container.read(watchesViewModelProvider);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(watchesViewModelProvider).filter, WatchFilter.all);
  });

  test('card ages use the clock at each rebuild', () async {
    var state = await settled();
    expect(state.cards[2].statusLine, 'No change · 6 h ago');
    fakes.now = fakes.now.add(const Duration(hours: 2));
    vm().select(WatchFilter.all); // any rebuild
    container.invalidate(watchesViewModelProvider);
    state = container.read(watchesViewModelProvider);
    expect(state.cards[2].statusLine, 'No change · 8 h ago');
  });

  test('no watches shows the SPEC empty text for each filter', () async {
    final empty = WatchFakes(seeded: false);
    final c = ProviderContainer(overrides: empty.overrides);
    addTearDown(c.dispose);
    c.listen(watchesViewModelProvider, (_, _) {});
    await c.read(watchListProvider.future);
    expect(c.read(watchesViewModelProvider).emptyText, WatchCopy.emptyAll);
    c
        .read(watchesViewModelProvider.notifier)
        .select(WatchFilter.needsAttention);
    expect(
      c.read(watchesViewModelProvider).emptyText,
      WatchCopy.emptyNeedsAttention,
    );
  });

  test('a load error shows the SPEC error text', () async {
    fakes.watches.failing = true;
    vm().retry();
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    final state = container.read(watchesViewModelProvider);
    expect(state.error, WatchCopy.loadError);
    expect(state.emptyText, isNull);
  });
}
