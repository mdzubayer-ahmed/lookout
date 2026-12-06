import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/source_repository.dart';
import 'package:lookout/domain/models/watch.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/data/repositories/source_providers.dart';
import 'package:lookout/domain/models/candidate.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/domain/models/watch_draft.dart';
import 'package:lookout/ui/confirm_value/confirm_copy.dart';
import 'package:lookout/ui/confirm_value/view_models/confirm_value_view_model.dart';
import 'package:lookout/ui/core/common_copy.dart';
import 'package:lookout/ui/core/pending_draft.dart';
import 'package:lookout/ui/core/watch_presentation.dart';

import '../../helpers/silent_watch_repository.dart';
import '../../helpers/watch_fakes.dart';

const _tiresUrl = 'https://www.canadiantire.ca/en/winter-tires-205-55r16';

const draft = WatchDraft(
  type: WatchType.price,
  title: 'Sony WH-1000XM5',
  sourceUrl: 'https://shop.example/sony',
  condition: Condition(kind: ConditionKind.goodDeal),
);

Candidate cand(int n, double v, {bool inPage = true}) => Candidate(
  number: n,
  value: v,
  currency: 'CAD',
  sourceKind: SourceKind.locator,
  locator: Locator(path: 'html>body>p', index: n),
  context: 'ctx $n',
  inPage: inPage,
);

/// candidates() throws, as the page source can on a hostile page.
class ThrowingSource implements SourceRepository {
  @override
  Future<SourceResult> candidates(String url, WatchType type) async =>
      throw UnsupportedError('Infinity or NaN toInt');

  @override
  Future<SourceRead> read(Watch watch) async =>
      const ValueLost(SourceFailure.network);
}

/// create() waits on [gate] so a test can leave the screen mid-save, and
/// throws [error] when set.
class SlowWatchRepository extends FakeWatchRepository {
  SlowWatchRepository({required super.checks});
  final gate = Completer<void>();
  Object? error;

  @override
  Future<String> create(WatchDraft draft, Candidate candidate) async {
    await gate.future;
    final e = error;
    if (e != null) throw e;
    return super.create(draft, candidate);
  }
}

void main() {
  late WatchFakes fakes;
  late FakeSourceRepository source;
  late ProviderContainer container;

  ProviderContainer make() {
    final c = ProviderContainer(
      overrides: [
        ...fakes.overrides,
        sourceRepositoryProvider.overrideWithValue(source),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    fakes = WatchFakes();
    source = FakeSourceRepository();
    container = make();
  });

  const newArgs = (watchId: null, boardId: null);
  ConfirmValueViewModel vm(ConfirmArgs a) =>
      container.read(confirmValueViewModelProvider(a).notifier);

  group('load', () {
    test('new mode: Sony candidates, top highlighted', () async {
      container.read(pendingDraftProvider.notifier).set(draft);
      final sub = container.listen(
        confirmValueViewModelProvider(newArgs),
        (_, _) {},
      );
      addTearDown(sub.close);
      expect(sub.read().phase, ConfirmPhase.loading);
      await vm(newArgs).load();
      final s = sub.read();
      expect(s.phase, ConfirmPhase.ready);
      expect(s.mode, ConfirmMode.newWatch);
      expect(s.title, 'Sony WH-1000XM5');
      expect(s.candidates.first.value, 129.99);
      expect(s.highlighted, s.candidates.first);
      expect(source.requested, ['https://shop.example/sony']);
    });

    test('again mode reads url and type from the watch', () async {
      final args = (watchId: SampleData.tiresId, boardId: null);
      final sub = container.listen(
        confirmValueViewModelProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      await vm(args).load();
      expect(sub.read().mode, ConfirmMode.again);
      expect(sub.read().phase, ConfirmPhase.ready);
      expect(source.requested.single, contains('canadiantire'));
      expect(sub.read().title, 'Winter tires 205/55R16');
    });

    test(
      'a candidate failing the in-page check is never highlighted',
      () async {
        source.pages['https://shop.example/sony'] = [
          cand(1, 5.0, inPage: false),
          cand(2, 129.99),
        ];
        container.read(pendingDraftProvider.notifier).set(draft);
        final sub = container.listen(
          confirmValueViewModelProvider(newArgs),
          (_, _) {},
        );
        addTearDown(sub.close);
        await vm(newArgs).load();
        expect(sub.read().highlighted?.value, 129.99);
        expect(sub.read().candidates.map((c) => c.value), [129.99]);

        source.pages['https://shop.example/sony'] = [
          cand(1, 5.0, inPage: false),
        ];
        await vm(newArgs).load();
        expect(sub.read().phase, ConfirmPhase.noCandidates);
        expect(sub.read().highlighted, isNull);
      },
    );

    test('lists at most 8 candidates', () async {
      source.pages['https://shop.example/sony'] = [
        for (var i = 1; i <= 12; i++) cand(i, i * 10.0),
      ];
      container.read(pendingDraftProvider.notifier).set(draft);
      final sub = container.listen(
        confirmValueViewModelProvider(newArgs),
        (_, _) {},
      );
      addTearDown(sub.close);
      await vm(newArgs).load();
      expect(sub.read().candidates.length, 8);
    });

    test(
      'page errors carry the SPEC reason; empty page is its own state',
      () async {
        container.read(pendingDraftProvider.notifier).set(draft);
        final sub = container.listen(
          confirmValueViewModelProvider(newArgs),
          (_, _) {},
        );
        addTearDown(sub.close);
        final expected = {
          SourceFailure.notHttps: ConfirmCopy.notHttps,
          SourceFailure.blockedAddress: ConfirmCopy.blocked,
          SourceFailure.timeout: ConfirmCopy.tooSlow,
          SourceFailure.tooLarge: ConfirmCopy.tooLarge,
          SourceFailure.network: CommonCopy.noConnection,
          SourceFailure.httpStatus: null,
        };
        for (final e in expected.entries) {
          source.failure = e.key;
          await vm(newArgs).load();
          expect(sub.read().phase, ConfirmPhase.failed, reason: '${e.key}');
          expect(sub.read().errorText, e.value, reason: '${e.key}');
        }
        source.failure = SourceFailure.noCandidates;
        await vm(newArgs).load();
        expect(sub.read().phase, ConfirmPhase.noCandidates);
        // Try again after the problem is gone.
        source.failure = null;
        await vm(newArgs).load();
        expect(sub.read().phase, ConfirmPhase.ready);
      },
    );

    test(
      'no draft, unknown watch and board mode fail without crashing',
      () async {
        for (final args in <ConfirmArgs>[
          newArgs,
          (watchId: 'nope', boardId: null),
          (watchId: null, boardId: 'b1'),
        ]) {
          final sub = container.listen(
            confirmValueViewModelProvider(args),
            (_, _) {},
          );
          addTearDown(sub.close);
          await vm(args).load();
          expect(sub.read().phase, ConfirmPhase.failed, reason: '$args');
          expect(sub.read().errorText, isNotNull);
          await vm(args).save(); // nothing to save: ignored
          expect(sub.read().phase, ConfirmPhase.failed);
        }
      },
    );
  });

  group('pick', () {
    test('moves the highlight; bad indexes are ignored', () async {
      container.read(pendingDraftProvider.notifier).set(draft);
      final sub = container.listen(
        confirmValueViewModelProvider(newArgs),
        (_, _) {},
      );
      addTearDown(sub.close);
      await vm(newArgs).load();
      vm(newArgs).pick(2);
      expect(sub.read().highlighted?.value, 139.0);
      vm(newArgs).pick(99);
      vm(newArgs).pick(-1);
      expect(sub.read().selected, 2);
    });
  });

  group('save', () {
    test('new mode creates the watch and its first check', () async {
      container.read(pendingDraftProvider.notifier).set(draft);
      final sub = container.listen(
        confirmValueViewModelProvider(newArgs),
        (_, _) {},
      );
      addTearDown(sub.close);
      await vm(newArgs).load();
      vm(newArgs).pick(1);
      await vm(newArgs).save();
      final s = sub.read();
      expect(s.phase, ConfirmPhase.saved);
      final w = (await fakes.watches.watchOne(s.savedWatchId!).first)!;
      expect(w.title, 'Sony WH-1000XM5');
      expect(w.status, WatchStatus.active);
      expect(w.lastValue, 179.99);
      expect(fakes.checks.all.where((c) => c.watchId == w.id), hasLength(1));
      expect(container.read(pendingDraftProvider), isNull);
    });

    test(
      'again mode: Winter tires get the new locator, active, a check',
      () async {
        final args = (watchId: SampleData.tiresId, boardId: null);
        final sub = container.listen(
          confirmValueViewModelProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        final before = fakes.checks.all.length;
        await vm(args).load();
        await vm(args).save();
        expect(sub.read().phase, ConfirmPhase.saved);
        expect(sub.read().savedWatchId, SampleData.tiresId);
        final w = (await fakes.watches.watchOne(SampleData.tiresId).first)!;
        expect(w.status, WatchStatus.active);
        expect(w.sourceKind, SourceKind.jsonld);
        expect(w.locator, FakeSourceRepository.sony.first.locator);
        expect(fakes.checks.all.length, before + 1);
        expect(fakes.checks.all.last.value, 129.99);
      },
    );

    test(
      'a write failure returns to ready with the no-connection text',
      () async {
        container.read(pendingDraftProvider.notifier).set(draft);
        final sub = container.listen(
          confirmValueViewModelProvider(newArgs),
          (_, _) {},
        );
        addTearDown(sub.close);
        await vm(newArgs).load();
        fakes.watches.failing = true;
        await vm(newArgs).save();
        expect(sub.read().phase, ConfirmPhase.ready);
        expect(sub.read().errorText, CommonCopy.noConnection);
        fakes.watches.failing = false;
        await vm(newArgs).save();
        expect(sub.read().phase, ConfirmPhase.saved);
      },
    );
  });

  group('closing the screen and unexpected errors', () {
    test('a throwing source ends in failed with Try again text', () async {
      final c = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          sourceRepositoryProvider.overrideWithValue(ThrowingSource()),
        ],
      );
      addTearDown(c.dispose);
      c.read(pendingDraftProvider.notifier).set(draft);
      final p = confirmValueViewModelProvider(newArgs);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.notifier).load();
      expect(sub.read().phase, ConfirmPhase.failed);
      expect(sub.read().errorText, CommonCopy.noConnection);
      expect(sub.read().canRetry, isTrue);
    });

    test('board mode and no draft cannot retry', () async {
      for (final args in <ConfirmArgs>[
        newArgs,
        (watchId: null, boardId: 'b1'),
      ]) {
        final sub = container.listen(
          confirmValueViewModelProvider(args),
          (_, _) {},
        );
        addTearDown(sub.close);
        await vm(args).load();
        expect(sub.read().phase, ConfirmPhase.failed);
        expect(sub.read().canRetry, isFalse, reason: '$args');
      }
    });

    test('an unexpected save error returns to ready with the error', () async {
      final slow = SlowWatchRepository(checks: fakes.checks)
        ..error = StateError('boom');
      slow.gate.complete();
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakes.auth),
          clockProvider.overrideWithValue(() => fakes.now),
          checkRepositoryProvider.overrideWithValue(fakes.checks),
          watchRepositoryProvider.overrideWithValue(slow),
        ],
      );
      addTearDown(c.dispose);
      c.read(pendingDraftProvider.notifier).set(draft);
      final p = confirmValueViewModelProvider(newArgs);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.notifier).load();
      await c.read(p.notifier).save();
      expect(sub.read().phase, ConfirmPhase.ready);
      expect(sub.read().errorText, CommonCopy.noConnection);
      expect(c.read(pendingDraftProvider), draft);
    });

    test('leaving mid-save clears the draft and does not throw', () async {
      final slow = SlowWatchRepository(checks: fakes.checks);
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakes.auth),
          clockProvider.overrideWithValue(() => fakes.now),
          checkRepositoryProvider.overrideWithValue(fakes.checks),
          watchRepositoryProvider.overrideWithValue(slow),
        ],
      );
      addTearDown(c.dispose);
      c.read(pendingDraftProvider.notifier).set(draft);
      final p = confirmValueViewModelProvider(newArgs);
      final sub = c.listen(p, (_, _) {});
      final model = c.read(p.notifier);
      await model.load();
      expect(c.read(p).phase, ConfirmPhase.ready);

      Object? error;
      final saving = model.save().catchError((Object e) => error = e);
      sub.close(); // the user taps Back
      await Future<void>.delayed(Duration.zero);
      slow.gate.complete();
      await saving;

      expect(error, isNull);
      expect(c.read(pendingDraftProvider), isNull);
      expect(
        (await slow.watchAll().first).where((w) => w.title == draft.title),
        hasLength(1),
      );
    });

    test('leaving while the page loads does not throw', () async {
      source = FakeSourceRepository(latency: const Duration(milliseconds: 20));
      final c = make();
      c.read(pendingDraftProvider.notifier).set(draft);
      final p = confirmValueViewModelProvider(newArgs);
      final sub = c.listen(p, (_, _) {});
      Object? error;
      final loading = c
          .read(p.notifier)
          .load()
          .catchError((Object e) => error = e);
      sub.close(); // the user taps Back
      await loading;
      expect(error, isNull);
    });

    test('leaving while a watch loads (again mode) does not throw', () async {
      final args = (watchId: SampleData.tiresId, boardId: null);
      source = FakeSourceRepository(latency: const Duration(milliseconds: 20));
      final c = make();
      final p = confirmValueViewModelProvider(args);
      final sub = c.listen(p, (_, _) {});
      Object? error;
      final loading = c
          .read(p.notifier)
          .load()
          .catchError((Object e) => error = e);
      sub.close();
      await loading;
      expect(error, isNull);
    });
  });

  group('again mode re-find (criterion 7, D30)', () {
    const args = (watchId: SampleData.tiresId, boardId: null);
    late FakeAiRepository ai;

    Future<ConfirmValueState> loadWith(int? answer) async {
      ai = FakeAiRepository()..refindAnswer = answer;
      final c = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          sourceRepositoryProvider.overrideWithValue(source),
          aiRepositoryProvider.overrideWithValue(ai),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(confirmValueViewModelProvider(args), (_, _) {});
      addTearDown(sub.close);
      await c.read(confirmValueViewModelProvider(args).notifier).load();
      return sub.read();
    }

    setUp(() {
      source.pages[_tiresUrl] = [
        cand(1, 99.0),
        cand(2, 5.0, inPage: false),
        cand(3, 149.0),
        cand(4, 159.0),
      ];
    });

    test('the re-found candidate is highlighted', () async {
      final s = await loadWith(2);
      expect(s.phase, ConfirmPhase.ready);
      expect(s.highlighted?.value, 159.0);
      // Only verified candidates are offered to the model.
      expect(ai.refindCalls.single.map((c) => c.value), [99.0, 149.0, 159.0]);
    });

    test('no answer or no model: the T06 top candidate', () async {
      final s = await loadWith(null);
      expect(s.selected, 0);
      expect(s.highlighted?.value, 99.0);
    });

    test('an out-of-range answer falls back to the top candidate', () async {
      expect((await loadWith(7)).selected, 0);
      expect((await loadWith(-1)).selected, 0);
    });

    test('new mode never asks the model to re-find', () async {
      ai = FakeAiRepository()..refindAnswer = 1;
      final c = ProviderContainer(
        overrides: [
          ...fakes.overrides,
          sourceRepositoryProvider.overrideWithValue(source),
          aiRepositoryProvider.overrideWithValue(ai),
        ],
      );
      addTearDown(c.dispose);
      c.read(pendingDraftProvider.notifier).set(draft);
      final sub = c.listen(confirmValueViewModelProvider(newArgs), (_, _) {});
      addTearDown(sub.close);
      await c.read(confirmValueViewModelProvider(newArgs).notifier).load();
      expect(ai.refindCalls, isEmpty);
      expect(sub.read().selected, 0);
    });
  });

  test('Confirm value on a page watch stores the section hash', () async {
    final hash = 'ab' * 32;
    source.pages[_tiresUrl] = [
      Candidate(
        number: 1,
        value: null,
        currency: 'CAD',
        sourceKind: SourceKind.locator,
        locator: const Locator(path: 'section/main'),
        context: 'Exam schedule',
        sectionHash: hash,
      ),
    ];
    final args = (watchId: SampleData.tiresId, boardId: null);
    final sub = container.listen(
      confirmValueViewModelProvider(args),
      (_, _) {},
    );
    addTearDown(sub.close);
    await vm(args).load();
    await vm(args).save();
    final all = await fakes.checks
        .forWatch(SampleData.tiresId, since: DateTime(2000))
        .first;
    all.sort((a, b) => b.checkedAt.compareTo(a.checkedAt));
    expect(all.first.hash, hash);
  });

  // BUG: B69. Confirm value for a deleted (or unknown) watch id says
  // "Lookout could not open this page." + "No connection." with a Try again
  // that can never succeed. SPEC screen 3 names the copy for a deleted id:
  // "This watch no longer exists." (WatchCopy.notFound).
  test('B69 Confirm value for a deleted watch shows not found, not No '
      'connection', () async {
    const args = (watchId: 'deleted-watch', boardId: null);
    final sub = container.listen(
      confirmValueViewModelProvider(args),
      (_, _) {},
    );
    addTearDown(sub.close);
    await vm(args).load();
    expect(sub.read().phase, ConfirmPhase.failed);
    expect(sub.read().errorText, isNot(CommonCopy.noConnection));
    expect(sub.read().errorText, WatchCopy.notFound);
    expect(sub.read().canRetry, isFalse);
  });

  test(
    'a watch stream error still shows No connection with Try again',
    () async {
      fakes.watches.failing = true;
      final args = (watchId: SampleData.tiresId, boardId: null);
      final sub = container.listen(
        confirmValueViewModelProvider(args),
        (_, _) {},
      );
      addTearDown(sub.close);
      await vm(args).load();
      expect(sub.read().phase, ConfirmPhase.failed);
      expect(sub.read().errorText, CommonCopy.noConnection);
      expect(sub.read().canRetry, isTrue);
    },
  );

  test('save after the watch was deleted while open shows not found, no '
      'retry', () async {
    final args = (watchId: SampleData.tiresId, boardId: null);
    final sub = container.listen(
      confirmValueViewModelProvider(args),
      (_, _) {},
    );
    addTearDown(sub.close);
    await vm(args).load();
    expect(sub.read().phase, ConfirmPhase.ready);
    await fakes.watches.delete(SampleData.tiresId);
    await vm(args).save();
    expect(sub.read().phase, ConfirmPhase.failed);
    expect(sub.read().errorText, WatchCopy.notFound);
    expect(sub.read().canRetry, isFalse);
  });

  test('save during an outage still shows No connection', () async {
    final args = (watchId: SampleData.tiresId, boardId: null);
    final sub = container.listen(
      confirmValueViewModelProvider(args),
      (_, _) {},
    );
    addTearDown(sub.close);
    await vm(args).load();
    fakes.watches.failing = true;
    await vm(args).save();
    expect(sub.read().phase, ConfirmPhase.ready);
    expect(sub.read().errorText, CommonCopy.noConnection);
  });

  group('load with a silent watch stream', () {
    ProviderContainer silent({required bool hang}) {
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakes.auth),
          clockProvider.overrideWithValue(() => fakes.now),
          checkRepositoryProvider.overrideWithValue(fakes.checks),
          sourceRepositoryProvider.overrideWithValue(source),
          watchRepositoryProvider.overrideWithValue(
            SilentWatchRepository(checks: fakes.checks, hang: hang),
          ),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    const args = (watchId: 'w1', boardId: null);

    test('a stream that closes without a value shows No connection', () async {
      final c = silent(hang: false);
      final sub = c.listen(confirmValueViewModelProvider(args), (_, _) {});
      addTearDown(sub.close);
      await c.read(confirmValueViewModelProvider(args).notifier).load();
      expect(sub.read().phase, ConfirmPhase.failed);
      expect(sub.read().errorText, CommonCopy.noConnection);
      expect(sub.read().canRetry, isTrue);
    });

    test('a stream that never emits times out to No connection', () {
      fakeAsync((async) {
        final c = silent(hang: true);
        final sub = c.listen(confirmValueViewModelProvider(args), (_, _) {});
        c.read(confirmValueViewModelProvider(args).notifier).load();
        async.elapse(const Duration(seconds: 16));
        expect(sub.read().phase, ConfirmPhase.failed);
        expect(sub.read().errorText, CommonCopy.noConnection);
        expect(sub.read().canRetry, isTrue);
        sub.close();
      });
    });
  });
}
