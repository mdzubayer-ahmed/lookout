import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/ui/core/watch_presentation.dart';
import 'package:lookout/ui/core/check_providers.dart';
import 'package:lookout/ui/new_watch/new_watch_copy.dart';
import 'package:lookout/ui/watch_details/view_models/watch_details_view_model.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  late WatchFakes fakes;
  late ProviderContainer container;

  setUp(() {
    fakes = WatchFakes();
    container = ProviderContainer(overrides: fakes.overrides);
    addTearDown(container.dispose);
  });

  Future<WatchDetailsState> load(String id) async {
    container.listen(watchDetailsViewModelProvider(id), (_, _) {});
    await container.read(watchByIdProvider(id).future);
    await container.read(watchChecksProvider(id).future);
    return container.read(watchDetailsViewModelProvider(id));
  }

  group('the 60-day window follows the clock', () {
    Future<WatchDetailsState> openAndClose(String id) async {
      final sub = container.listen(
        watchDetailsViewModelProvider(id),
        (_, _) {},
      );
      await container.read(watchByIdProvider(id).future);
      await container.read(watchChecksProvider(id).future);
      final state = container.read(watchDetailsViewModelProvider(id));
      sub.close();
      // Let autoDispose drop the providers.
      await Future<void>.delayed(Duration.zero);
      return state;
    }

    test(
      'reopening after 3 days counts only checks still in the window',
      () async {
        expect(
          (await openAndClose(SampleData.sonyId)).source,
          'Source: product data · 46 checks',
        );
        fakes.now = fakes.now.add(const Duration(days: 3));
        final later = await openAndClose(SampleData.sonyId);
        // Checks 59 and 58 days before the latest leave the window
        // (there is none 57 days before it).
        expect(later.source, 'Source: product data · 44 checks');
        expect(later.chart!.points, hasLength(44));
        expect(later.lastCheck, 'Last check: Nov 29 8:12 a.m.');
      },
    );

    test('reopening after 4 days drops three checks', () async {
      await openAndClose(SampleData.sonyId);
      fakes.now = fakes.now.add(const Duration(days: 4));
      expect(
        (await openAndClose(SampleData.sonyId)).source,
        'Source: product data · 43 checks',
      );
    });

    test('"today" becomes "yesterday" after midnight', () async {
      await openAndClose(SampleData.sonyId);
      fakes.now = fakes.now.add(const Duration(days: 1));
      expect(
        (await openAndClose(SampleData.sonyId)).lastCheck,
        'Last check: yesterday 8:12 a.m.',
      );
    });

    test('an open screen narrows the window on its next rebuild', () async {
      await load(SampleData.sonyId);
      fakes.now = fakes.now.add(const Duration(days: 3));
      // Any change (here a pause) rebuilds with the current clock.
      await container
          .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
          .pause();
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(watchDetailsViewModelProvider(SampleData.sonyId)).source,
        'Source: product data · 44 checks',
      );
    });
  });

  test('Resume restores Needs attention instead of clearing it', () async {
    await load(SampleData.tiresId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.tiresId).notifier,
    );
    await vm.pause();
    await Future<void>.delayed(Duration.zero);
    var state = container.read(
      watchDetailsViewModelProvider(SampleData.tiresId),
    );
    expect(state.isPaused, isTrue);

    await container
        .read(watchDetailsViewModelProvider(SampleData.tiresId).notifier)
        .resume();
    await Future<void>.delayed(Duration.zero);
    state = container.read(watchDetailsViewModelProvider(SampleData.tiresId));
    expect(state.needsAttention, isTrue);
    expect(state.watch!.statusBeforePause, isNull);
  });

  test('Resume of an active watch returns it to active', () async {
    await load(SampleData.sonyId);
    await container
        .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
        .pause();
    await Future<void>.delayed(Duration.zero);
    await container
        .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
        .resume();
    await Future<void>.delayed(Duration.zero);
    expect(
      container
          .read(watchDetailsViewModelProvider(SampleData.sonyId))
          .watch!
          .status,
      WatchStatus.active,
    );
  });

  test('an unknown id is the not-found state', () async {
    final state = await load('no-such-watch');
    expect(state.phase, DetailsPhase.notFound);
    expect(state.watch, isNull);
  });

  test('a deleted watch becomes not found', () async {
    await load(SampleData.sonyId);
    await container
        .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
        .delete();
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(watchDetailsViewModelProvider(SampleData.sonyId)).phase,
      DetailsPhase.notFound,
    );
  });

  test('Sony details: price, chip, chart lines and source line', () async {
    final state = await load(SampleData.sonyId);
    expect(state.phase, DetailsPhase.ready);
    expect(state.title, 'Sony WH-1000XM5');
    expect(state.bigValue, r'$129.99');
    expect(state.status?.text, WatchCopy.goodDeal);
    expect(state.chart!.points, hasLength(46));
    expect(state.chart!.medianLabel, r'median $169');
    expect(state.chart!.targetLabel, r'target $150');
    expect(state.lastCheck, 'Last check: today 8:12 a.m.');
    expect(state.source, 'Source: product data · 46 checks');
    expect(
      state.why,
      'Why: lowest price in 41 days and 23% below the 60-day median.',
    );
    expect(
      state.chart!.summary,
      r'Price history, 46 checks. Now $129.99, median $169, target $150.',
    );
  });

  test('Jazz has too little history for a deal reason', () async {
    final state = await load(SampleData.jazzId);
    expect(state.bigValue, r'From $79');
    expect(state.status?.text, WatchCopy.onSale);
    expect(state.chart!.targetLabel, isNull);
    expect(state.why, 'Why: Not enough history yet (3 of 7 checks).');
  });

  test('page watches have no chart and a last change line', () async {
    final state = await load(SampleData.munId);
    expect(state.chart, isNull);
    expect(state.fewChecks, isFalse);
    expect(state.bigValue, WatchCopy.noChange);
    expect(state.lastChange, startsWith('Last change: '));
  });

  test('fewer than 2 values asks for a second check', () async {
    await fakes.checks.deleteForWatch(SampleData.jazzId);
    final state = await load(SampleData.jazzId);
    expect(state.chart, isNull);
    expect(state.fewChecks, isTrue);
  });

  test('edit saves title and condition; pause and resume toggle', () async {
    await load(SampleData.sonyId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );
    expect(
      await vm.edit(
        title: '  Sony headphones ',
        kind: ConditionKind.belowTarget,
        threshold: 120,
      ),
      isNull,
    );
    await Future<void>.delayed(Duration.zero);
    var state = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId),
    );
    expect(state.title, 'Sony headphones');
    expect(state.chart!.targetLabel, r'target $120');
    expect(state.status?.text, WatchCopy.goodDeal);

    await container
        .read(watchDetailsViewModelProvider(SampleData.sonyId).notifier)
        .pause();
    await Future<void>.delayed(Duration.zero);
    state = container.read(watchDetailsViewModelProvider(SampleData.sonyId));
    expect(state.isPaused, isTrue);
    expect(state.status?.text, WatchCopy.paused);
  });

  test('edit stores the normalized title (no U+FE0F or bidi marks)', () async {
    await load(SampleData.sonyId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );
    expect(
      await vm.edit(
        title: 'Sony\u202E head\uFE0Fphones',
        kind: ConditionKind.belowTarget,
        threshold: 120,
      ),
      isNull,
    );
    await Future<void>.delayed(Duration.zero);
    final state = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId),
    );
    expect(state.title, 'Sony headphones');
  });

  test('edit rejects an invalid title itself and stores nothing', () async {
    await load(SampleData.sonyId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );
    final before = container
        .read(watchDetailsViewModelProvider(SampleData.sonyId))
        .title;
    for (final bad in ['   ', 'a' * 81, List.filled(81, 'b').join(' ')]) {
      expect(
        await vm.edit(title: bad, kind: ConditionKind.goodDeal),
        isNotNull,
      );
    }
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(watchDetailsViewModelProvider(SampleData.sonyId)).title,
      before,
    );
  });

  // BUG: B68 - edit() checks the title itself but stores any threshold:
  // NaN, 0, negative, huge, or none for belowTarget (SPEC 4.7). A NaN target
  // then throws in formatShortPrice when the chart label is built.
  test('edit rejects an invalid target itself and stores nothing', () async {
    await load(SampleData.sonyId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );
    final before = container
        .read(watchDetailsViewModelProvider(SampleData.sonyId))
        .watch!
        .condition;
    for (final bad in <double?>[
      null,
      double.nan,
      double.infinity,
      0,
      0.004,
      -5,
      100000,
      1e12,
      1e307,
    ]) {
      expect(
        await vm.edit(
          title: 'Sony headphones',
          kind: ConditionKind.belowTarget,
          threshold: bad,
        ),
        NewWatchCopy.targetRange,
        reason: '$bad',
      );
    }
    await Future<void>.delayed(Duration.zero);
    expect(
      container
          .read(watchDetailsViewModelProvider(SampleData.sonyId))
          .watch!
          .condition,
      before,
    );
  });

  test('edit rejects an alert kind the type does not allow', () async {
    await load(SampleData.sonyId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );
    final before = container
        .read(watchDetailsViewModelProvider(SampleData.sonyId))
        .watch!
        .condition;
    expect(
      await vm.edit(title: 'Sony headphones', kind: ConditionKind.backInStock),
      WatchCopy.alertNotAllowed,
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      container
          .read(watchDetailsViewModelProvider(SampleData.sonyId))
          .watch!
          .condition,
      before,
    );
  });

  test('edit stores the threshold rounded to cents', () async {
    await load(SampleData.sonyId);
    final vm = container.read(
      watchDetailsViewModelProvider(SampleData.sonyId).notifier,
    );
    expect(
      await vm.edit(
        title: 'Sony headphones',
        kind: ConditionKind.belowTarget,
        threshold: 119.994,
      ),
      isNull,
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      container
          .read(watchDetailsViewModelProvider(SampleData.sonyId))
          .watch!
          .condition
          .threshold,
      119.99,
    );
  });

  test('parseTarget rejects huge values without throwing', () {
    expect(WatchEditRules.parseTarget('1e307'), isNull);
    expect(WatchEditRules.parseTarget('100000'), isNull);
    expect(WatchEditRules.parseTarget('12.345'), 12.35);
  });

  test('a failing repository is the error state', () async {
    fakes.watches.failing = true;
    container.listen(
      watchDetailsViewModelProvider(SampleData.sonyId),
      (_, _) {},
    );
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(watchDetailsViewModelProvider(SampleData.sonyId)).phase,
      DetailsPhase.error,
    );
  });

  test('edit rules follow SPEC 4.7', () {
    expect(WatchEditRules.valid('', ConditionKind.goodDeal, ''), isFalse);
    expect(WatchEditRules.valid('a' * 81, ConditionKind.goodDeal, ''), isFalse);
    expect(WatchEditRules.valid('Tires', ConditionKind.goodDeal, ''), isTrue);
    expect(
      WatchEditRules.valid('Tires', ConditionKind.belowTarget, '0'),
      isFalse,
    );
    expect(
      WatchEditRules.valid('Tires', ConditionKind.belowTarget, '100000'),
      isFalse,
    );
    expect(
      WatchEditRules.valid('Tires', ConditionKind.belowTarget, r'$150'),
      isTrue,
    );
  });
}
