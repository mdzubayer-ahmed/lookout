import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/sample_boards.dart';
import 'package:lookout/ui/board_details/view_models/board_details_view_model.dart';
import 'package:lookout/ui/boards/board_copy.dart';
import 'package:lookout/ui/core/common_copy.dart';

import '../../helpers/board_fakes.dart';

const bid = SampleBoards.concertsId;

void main() {
  late BoardFakes fakes;

  /// A container acting as [repo]'s user, with the view model ready.
  Future<(ProviderContainer, BoardDetailsViewModel)> open(
    FakeBoardRepository repo, {
    String id = bid,
  }) async {
    final c = ProviderContainer(overrides: fakes.overrides(as: repo));
    addTearDown(c.dispose);
    c.listen(boardDetailsViewModelProvider(id), (_, _) {});
    for (var i = 0; i < 50; i++) {
      final phase = c.read(boardDetailsViewModelProvider(id)).phase;
      if (phase != BoardDetailsPhase.loading) break;
      await Future<void>.delayed(Duration.zero);
    }
    return (c, c.read(boardDetailsViewModelProvider(id).notifier));
  }

  BoardDetailsState stateOf(ProviderContainer c, [String id = bid]) =>
      c.read(boardDetailsViewModelProvider(id));

  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// A second user who joined Concerts with the code from the wireframe.
  Future<FakeBoardRepository> joinedMember() async {
    final repo = fakes.repo.asUser('u-new');
    await repo.joinWithCode('K7P-29Q', 'Sam');
    return repo;
  }

  setUp(() => fakes = BoardFakes());

  group('owner', () {
    test('sees the wireframe 8 board with computed target lines', () async {
      final (c, _) = await open(fakes.repo);
      final s = stateOf(c);
      expect(s.phase, BoardDetailsPhase.ready);
      expect(s.isOwner, isTrue);
      expect(s.board!.joinCode, 'K7P-29Q');
      expect(s.members, hasLength(8));
      expect(s.targets.map((t) => t.line), [
        r'From $79 · seen by 3 today',
        'Not on sale yet · seen by 2',
        r'From $52 · seen by 1 today',
      ]);
      expect(
        s.targets.first.semanticsLabel,
        "Jazz night, Mary Brown's Ctr, From \$79, seen by 3 today. "
        'Opens shared history.',
      );
    });

    test('the jazz target alerts: 3 members on sale today', () async {
      final (c, vm) = await open(fakes.repo);
      final alerts = stateOf(c).alerts;
      expect(alerts.single.reason, 'Jazz night on sale. Seen by 3 members.');
      expect(alerts.single.dedupeKey, startsWith('board:b-concerts:t-jazz:'));
      expect(vm.evaluateAlerts(alerted: {alerts.single.dedupeKey}), isEmpty);
    });

    test('the chart is the median of each day\'s member values', () async {
      final (c, _) = await open(fakes.repo);
      final jazz = stateOf(c).target(SampleBoards.jazzId)!;
      expect(jazz.chart!.points.map((p) => p.value), [89, 85, 79, 79]);
      expect(jazz.chart!.summary, startsWith('Shared history, 4 days.'));
      // Comedy never had a value: no chart.
      expect(stateOf(c).target(SampleBoards.comedyId)!.chart, isNull);
    });

    test(
      'owner commands: delete check, remove target, remove member',
      () async {
        final (c, vm) = await open(fakes.repo);
        final row = stateOf(c).target('t-jazz')!.rows.first;
        expect(await vm.deleteCheck('t-jazz', row.check.id), isNull);
        await settle();
        expect(stateOf(c).target('t-jazz')!.rows, hasLength(7));

        final before = fakes.repo.allChecks.length;
        final comedyChecks = fakes.repo.allChecks
            .where((x) => x.targetId == 't-comedy')
            .length;
        expect(await vm.removeTarget('t-comedy'), isNull);
        await settle();
        expect(stateOf(c).targets, hasLength(2));
        expect(fakes.repo.allChecks.length, before - comedyChecks);

        final checksBefore = fakes.repo.allChecks.length;
        expect(await vm.removeMember('u-maya'), isNull);
        await settle();
        expect(stateOf(c).members, hasLength(7));
        expect(fakes.repo.allChecks.length, checksBefore); // past checks stay
        // Checks of the removed member now show a neutral name.
        final names = stateOf(c).target('t-jazz')!.rows.map((r) => r.name);
        expect(names, contains(BoardCopy.formerMember));
      },
    );

    test('the owner cannot leave', () async {
      final (c, vm) = await open(fakes.repo);
      expect(await vm.leave(), BoardCopy.ownerCannotLeave);
      expect(stateOf(c).phase, BoardDetailsPhase.ready);
    });

    test('share copies the exact SPEC text', () async {
      final (_, vm) = await open(fakes.repo);
      await vm.share();
      expect(fakes.share.shared, [
        'Join my Lookout board "Concerts in St. John\'s" with code K7P-29Q.',
      ]);
    });
  });

  group('member who joined with K7P-29Q', () {
    test('is not the owner and may not use owner actions', () async {
      final (c, vm) = await open(await joinedMember());
      expect(stateOf(c).isOwner, isFalse);
      expect(stateOf(c).members, hasLength(9));
      expect(await vm.removeMember('u-maya'), BoardCopy.notAllowed);
      expect(await vm.removeTarget('t-jazz'), BoardCopy.notAllowed);
      expect(await vm.deleteCheck('t-jazz', 'x'), BoardCopy.notAllowed);
      await settle();
      expect(stateOf(c).members, hasLength(9));
      expect(stateOf(c).targets, hasLength(3));
    });

    test('Add my check once per UTC day, id uid_yyyy-MM-dd', () async {
      final (c, vm) = await open(await joinedMember());
      expect(stateOf(c).target('t-jazz')!.checkedToday, isFalse);
      expect(await vm.addMyCheck('t-jazz'), isNull);
      await settle();
      final jazz = stateOf(c).target('t-jazz')!;
      expect(jazz.checkedToday, isTrue);
      expect(jazz.seenToday, 4);
      expect(
        fakes.repo.allChecks.where((x) => x.id == 'u-new_2026-11-29'),
        hasLength(1),
      );

      // The second call the same day is refused and writes nothing.
      expect(await vm.addMyCheck('t-jazz'), BoardCopy.checkedToday);
      expect(fakes.repo.allChecks.where((x) => x.uid == 'u-new'), hasLength(1));
    });

    test('23:59 in St. John\'s counts as the next UTC day', () async {
      final repo = await joinedMember();
      await repo.addMyCheck(bid, 't-jazz', value: 79, inStock: true);
      // 23:59 NST on 29 Nov is 03:29 UTC on 30 Nov: a new check is allowed.
      fakes.now = DateTime.utc(2026, 11, 30, 3, 29);
      final (c, vm) = await open(repo);
      expect(stateOf(c).target('t-jazz')!.checkedToday, isFalse);
      expect(await vm.addMyCheck('t-jazz'), isNull);
      expect(
        fakes.repo.allChecks.where((x) => x.id == 'u-new_2026-11-30'),
        hasLength(1),
      );
    });

    test('leave removes the member; the board is then not theirs', () async {
      final repo = await joinedMember();
      final (c, vm) = await open(repo);
      expect(await vm.leave(), isNull);
      await settle();
      expect(stateOf(c).phase, BoardDetailsPhase.notMember);
    });
  });

  test('a user who is not on the board gets notMember', () async {
    final (c, _) = await open(fakes.repo.asUser('stranger'));
    expect(stateOf(c).phase, BoardDetailsPhase.notMember);
  });

  test('an unknown board id is notMember too', () async {
    final (c, _) = await open(fakes.repo, id: 'nope');
    expect(stateOf(c, 'nope').phase, BoardDetailsPhase.notMember);
  });

  test('a failing repository maps to the error phase', () async {
    final (c, _) = await open(FailingBoardRepository(fakes.repo));
    expect(stateOf(c).phase, BoardDetailsPhase.error);
  });

  test('the dropped-connection text is the shared one', () async {
    final repo = FailingBoardRepository(fakes.repo, onlyWrites: true);
    final (c, vm) = await open(repo);
    expect(stateOf(c).phase, BoardDetailsPhase.ready);
    expect(await vm.removeTarget('t-jazz'), CommonCopy.noConnection);
  });

  // Regression for B-T10-1: Retry used to invalidate only the view model,
  // which re-read the providers that still held the error.
  test('retry reloads the board providers and reaches ready', () async {
    final flaky = FlakyOnceBoardRepository(fakes.repo);
    final c = ProviderContainer(
      overrides: fakes.overrides(as: flaky),
      // Automatic retries already used up: the user sees the error.
      retry: (_, _) => null,
    );
    addTearDown(c.dispose);
    c.listen(boardDetailsViewModelProvider(bid), (_, _) {});
    await settle();
    expect(stateOf(c).phase, BoardDetailsPhase.error);

    flaky.online = true;
    final before = flaky.calls;
    c.read(boardDetailsViewModelProvider(bid).notifier).retry();
    await settle();

    expect(flaky.calls, greaterThan(before));
    expect(stateOf(c).phase, BoardDetailsPhase.ready);
  });

  group('addMyCheck failures', () {
    test('a value reader that throws maps to the no-connection text', () async {
      final c = ProviderContainer(
        overrides: [
          ...fakes.overrides(),
          boardValueReaderProvider.overrideWithValue(
            (t, checks) async => throw StateError('page unreadable'),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.listen(boardDetailsViewModelProvider(bid), (_, _) {});
      await settle();
      final vm = c.read(boardDetailsViewModelProvider(bid).notifier);
      expect(await vm.addMyCheck(SampleBoards.jazzId), CommonCopy.noConnection);
    });

    test('a rejected value (ArgumentError) maps to no-connection', () async {
      final c = ProviderContainer(
        overrides: [
          ...fakes.overrides(),
          boardValueReaderProvider.overrideWithValue(
            (t, checks) async => (value: -5.0, inStock: true),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.listen(boardDetailsViewModelProvider(bid), (_, _) {});
      await settle();
      final vm = c.read(boardDetailsViewModelProvider(bid).notifier);
      expect(await vm.addMyCheck(SampleBoards.jazzId), CommonCopy.noConnection);
    });

    test('a target removed meanwhile says so', () async {
      final (_, vm) = await open(_TargetGoneRepository(fakes.repo));
      expect(await vm.addMyCheck(SampleBoards.jazzId), BoardCopy.targetRemoved);
    });
  });

  group('Add my check timing', () {
    // Regression for B-T10-2: the day was frozen at the last rebuild.
    test('works again after the UTC day rolls over', () async {
      fakes.now = DateTime.utc(2026, 11, 29, 23, 59); // 20:29 St. John's
      final (c, vm) = await open(fakes.repo);
      expect(await vm.addMyCheck(SampleBoards.jazzId), isNull);
      await settle();
      expect(stateOf(c).target(SampleBoards.jazzId)!.checkedToday, isTrue);

      fakes.now = DateTime.utc(2026, 11, 30, 0, 1); // new UTC day
      expect(await vm.addMyCheck(SampleBoards.jazzId), isNull);
    });

    test('the "seen by k today" lines refresh at the next UTC midnight', () {
      // Virtual time: the rollover timer is 1.5 s (0.5 s to midnight + 1 s).
      fakeAsync((async) {
        fakes.now = DateTime.utc(2026, 11, 29, 23, 59, 59, 500);
        final c = ProviderContainer(overrides: fakes.overrides());
        c.listen(boardDetailsViewModelProvider(bid), (_, _) {});
        async.elapse(const Duration(milliseconds: 10));
        String? line() => stateOf(c).target(SampleBoards.jazzId)?.line;
        expect(line(), r'From $79 · seen by 3 today');

        fakes.now = DateTime.utc(2026, 11, 30, 0, 0, 1);
        async.elapse(const Duration(milliseconds: 1400));
        expect(line(), r'From $79 · seen by 3 today', reason: 'before timer');
        async.elapse(const Duration(milliseconds: 200));
        expect(line(), BoardCopy.noChecksToday);
        c.dispose();
      });
    });

    test(
      'the same UTC day is still refused with the Checked today text',
      () async {
        final (_, vm) = await open(fakes.repo);
        expect(await vm.addMyCheck(SampleBoards.jazzId), isNull);
        await settle();
        expect(
          await vm.addMyCheck(SampleBoards.jazzId),
          BoardCopy.checkedToday,
        );
      },
    );

    // Regression for B-T10-3: a double tap ran the reader twice.
    test('a double tap reads once and reports no error', () async {
      var reads = 0;
      final gate = Completer<void>();
      final c = ProviderContainer(
        overrides: [
          ...fakes.overrides(),
          boardValueReaderProvider.overrideWithValue((t, checks) async {
            reads++;
            await gate.future;
            return (value: 70.0, inStock: true);
          }),
        ],
      );
      addTearDown(c.dispose);
      c.listen(boardDetailsViewModelProvider(bid), (_, _) {});
      await settle();
      final vm = c.read(boardDetailsViewModelProvider(bid).notifier);
      final key = (boardId: bid, targetId: SampleBoards.jazzId);
      c.listen(boardCheckInProgressProvider(key), (_, _) {});

      final first = vm.addMyCheck(SampleBoards.jazzId);
      final second = vm.addMyCheck(SampleBoards.jazzId);
      expect(c.read(boardCheckInProgressProvider(key)), isTrue);
      gate.complete();
      final results = await Future.wait([first, second]);

      expect(reads, 1);
      expect(results, [null, null]);
      expect(c.read(boardCheckInProgressProvider(key)), isFalse);
    });
  });
}

/// The target was removed after the screen loaded.
class _TargetGoneRepository extends FakeBoardRepository {
  _TargetGoneRepository(FakeBoardRepository base)
    : super(uid: base.uid, data: base.data);

  @override
  Future<void> addMyCheck(
    String boardId,
    String targetId, {
    double? value,
    required bool inStock,
  }) => Future.error(const BoardRepositoryException(BoardError.targetNotFound));
}
