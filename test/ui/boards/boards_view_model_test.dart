import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/sample_boards.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/member.dart';
import 'package:lookout/domain/models/watch_draft.dart';
import 'package:lookout/ui/boards/board_copy.dart';
import 'package:lookout/ui/boards/view_models/boards_view_model.dart';

import '../../helpers/board_fakes.dart';

void main() {
  late BoardFakes fakes;
  late ProviderContainer container;

  /// A second user, who starts on no board.
  ProviderContainer containerFor(BoardFakes f, {String as = 'u-new'}) {
    final c = ProviderContainer(overrides: f.overrides(as: f.repo.asUser(as)));
    addTearDown(c.dispose);
    return c;
  }

  Future<BoardsViewModel> vmOf(ProviderContainer c) async {
    c.listen(boardsViewModelProvider, (_, _) {});
    await c.read(boardCardsProvider.future);
    return c.read(boardsViewModelProvider.notifier);
  }

  setUp(() {
    fakes = BoardFakes();
    container = ProviderContainer(overrides: fakes.overrides());
    addTearDown(container.dispose);
  });

  test('loads the three SPEC boards with computed counts', () async {
    await vmOf(container);
    final state = container.read(boardsViewModelProvider);
    expect(state.phase, BoardsPhase.ready);
    expect(state.cards.map((c) => c.name), [
      "Concerts in St. John's",
      'Winter gear deals',
      'Textbooks, Winter 2027',
    ]);
    expect(state.cards.map((c) => c.subtitle), [
      '8 members · 3 targets',
      '12 members · 5 targets',
      '21 members · 9 targets',
    ]);
  });

  test('a join error survives a boards emission', () async {
    final vm = await vmOf(container);
    expect(await vm.join('ZZZ-ZZZ', 'Sam'), isNull);
    const text = 'That code does not match a board.';
    expect(container.read(boardsViewModelProvider).joinError, text);
    // Someone joins a board: the list emits again and rebuilds the model.
    await fakes.repo.asUser('u-z').joinWithCode('K7P-29Q', 'Zed');
    await container.read(boardCardsProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(boardsViewModelProvider).joinError, text);
    expect(vm.runtimeType, BoardsViewModel);
  });

  test('card counts refresh when a member or a target is added', () async {
    await vmOf(container);
    String subtitle() => container
        .read(boardsViewModelProvider)
        .cards
        .firstWhere((c) => c.id == SampleBoards.concertsId)
        .subtitle;
    expect(subtitle(), '8 members · 3 targets');
    await fakes.repo.asUser('u-z').joinWithCode('K7P-29Q', 'Zed');
    await pumpEventQueue();
    expect(subtitle(), '9 members · 3 targets');
    await fakes.repo.addTarget(
      SampleBoards.concertsId,
      const WatchDraft(
        type: WatchType.tickets,
        title: 'Comedy',
        sourceUrl: 'https://t.example/c',
        condition: Condition(kind: ConditionKind.onSale),
      ),
      FakeSourceRepository.sony.first,
    );
    await pumpEventQueue();
    expect(subtitle(), '9 members · 4 targets');
  });

  test('is loading before the first emission', () {
    container.listen(boardsViewModelProvider, (_, _) {});
    expect(container.read(boardsViewModelProvider).phase, BoardsPhase.loading);
  });

  group('join', () {
    test('a valid code returns the board id and adds the member', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      final id = await vm.join('k7p29q', '  Sam ');
      expect(id, SampleBoards.concertsId);
      expect(c.read(boardsViewModelProvider).joinError, isNull);
      final members = await fakes.repo.members(id!).first;
      expect(
        members.where((m) => m.uid == 'u-new').single,
        isA<Member>().having((m) => m.name, 'name', 'Sam'),
      );
    });

    test('a well-formed code that matches nothing', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      expect(await vm.join('ZZZ-ZZZ', 'Sam'), isNull);
      expect(
        c.read(boardsViewModelProvider).joinError,
        'That code does not match a board.',
      );
    });

    test('a badly formatted code is refused before any lookup', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      for (final bad in ['K7P', 'K7P-29I', '', 'K7P-29Q9']) {
        expect(await vm.join(bad, 'Sam'), isNull);
        expect(
          c.read(boardsViewModelProvider).joinError,
          BoardCopy.invalidCode,
        );
      }
      expect(await fakes.repo.counts(SampleBoards.concertsId), (
        members: 8,
        targets: 3,
      ));
    });

    test('an existing member opens the board without typing a name', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      expect(await vm.join('K7P-29Q', 'Sam'), SampleBoards.concertsId);
      expect(await vm.join('k7p-29q', '  '), SampleBoards.concertsId);
      expect(
        c.read(boardsViewModelProvider).joinError,
        BoardCopy.alreadyMember,
      );
      // A genuine join still needs a name; a bad code is still a bad code.
      expect(await vm.join('ZZZ-ZZZ', ''), isNull);
      expect(c.read(boardsViewModelProvider).joinError, BoardCopy.nameRequired);
      expect(await vm.join('nope', ''), isNull);
      expect(c.read(boardsViewModelProvider).joinError, BoardCopy.invalidCode);
    });

    test('a missing or too long name is refused', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      expect(await vm.join('K7P-29Q', '   '), isNull);
      expect(c.read(boardsViewModelProvider).joinError, 'Enter your name');
      expect(await vm.join('K7P-29Q', 'x' * 31), isNull);
    });

    test('an invisible-only name is refused; a dirty one is cleaned', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      expect(await vm.join('K7P-29Q', '\u200B\u202E'), isNull);
      expect(c.read(boardsViewModelProvider).joinError, 'Enter your name');
      expect(await vm.join('K7P-29Q', ' S\u200Bam\n  Lee '), isNotNull);
      final members = await fakes.repo.members(SampleBoards.concertsId).first;
      expect(members.map((m) => m.name), contains('Sam Lee'));
    });

    test('a name already used on the board is refused', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      expect(await vm.join('K7P-29Q', 'MAYA'), isNull);
      expect(
        c.read(boardsViewModelProvider).joinError,
        'That name is taken on this board.',
      );
    });

    test('already a member: opens the board with a notice', () async {
      final vm = await vmOf(container);
      final id = await vm.join('K7P-29Q', 'Ana');
      expect(id, SampleBoards.concertsId);
      expect(
        container.read(boardsViewModelProvider).joinError,
        'You are already on this board.',
      );
      expect(await fakes.repo.counts(SampleBoards.concertsId), (
        members: 8,
        targets: 3,
      ));
    });

    test('clearErrors forgets the previous error', () async {
      final vm = await vmOf(container);
      await vm.join('nope', 'Ana');
      vm.clearErrors();
      expect(container.read(boardsViewModelProvider).joinError, isNull);
    });
  });

  group('create', () {
    test('returns the new board id; the creator is the owner', () async {
      final vm = await vmOf(container);
      final id = await vm.create('Bikes', 'Ana');
      expect(id, isNotNull);
      final board = await fakes.repo.board(id!).first;
      expect(board!.ownerId, 'me');
      expect(
        RegExp(r'^[A-Z2-9]{3}-[A-Z2-9]{3}$').hasMatch(board.joinCode),
        isTrue,
      );
      final members = await fakes.repo.members(id).first;
      expect(members.single.role, MemberRole.owner);
      await container.read(boardCardsProvider.future);
      expect(container.read(boardsViewModelProvider).cards.first.name, 'Bikes');
    });

    test('validates the board name (1-60) and my name (1-30)', () async {
      final vm = await vmOf(container);
      expect(await vm.create('  ', 'Ana'), isNull);
      expect(
        container.read(boardsViewModelProvider).createError,
        BoardCopy.boardNameRequired,
      );
      expect(await vm.create('x' * 61, 'Ana'), isNull);
      expect(await vm.create('Bikes', ''), isNull);
      expect(
        container.read(boardsViewModelProvider).createError,
        'Enter your name',
      );
      expect(await vm.create('x' * 60, 'y' * 30), isNotNull);
    });
  });

  group('the shared fake store (real providers)', () {
    ProviderContainer containerWith(FakeAuthRepository auth) {
      final c = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 29, 12)),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('the demo account owns Concerts; a second account sees nothing, '
        'joins with K7P-29Q and is a plain member', () async {
      final auth = FakeAuthRepository(
        accounts: {'ana@mun.ca': 'pw', 'sam@mun.ca': 'pw'},
      );
      final c = containerWith(auth);
      await auth.signIn('ana@mun.ca', 'pw');
      expect(c.read(currentUidProvider), SampleBoards.demoUid);
      var vm = await vmOf(c);
      var state = c.read(boardsViewModelProvider);
      expect(state.cards.length, 3);
      final concerts = await c
          .read(boardRepositoryProvider)
          .board(SampleBoards.concertsId)
          .first;
      expect(concerts!.ownerId, SampleBoards.demoUid);

      await auth.signOut();
      await auth.signIn('sam@mun.ca', 'pw');
      await Future<void>.delayed(Duration.zero);
      expect(c.read(currentUidProvider), isNot(SampleBoards.demoUid));
      vm = await vmOf(c);
      state = c.read(boardsViewModelProvider);
      expect(state.cards, isEmpty);

      expect(await vm.join('K7P-29Q', 'Sam'), SampleBoards.concertsId);
      final repo = c.read(boardRepositoryProvider);
      final board = await repo.board(SampleBoards.concertsId).first;
      expect(board!.ownerId, SampleBoards.demoUid);
      final me = (await repo.members(SampleBoards.concertsId).first).firstWhere(
        (m) => m.uid == c.read(currentUidProvider),
      );
      expect(me.role, MemberRole.member);
      expect(await repo.myBoards().first, hasLength(1));
    });
  });

  group('names count user-perceived characters (B-T10-5)', () {
    final sixteenEmoji = '\u{1F600}' * 16; // 32 UTF-16 units
    final thirtyOneEmoji = '\u{1F600}' * 31;

    test('join accepts a 16-emoji name and refuses 31 characters', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      expect(await vm.join('K7P-29Q', thirtyOneEmoji), isNull);
      expect(c.read(boardsViewModelProvider).joinError, BoardCopy.nameRequired);
      expect(await vm.join('K7P-29Q', sixteenEmoji), SampleBoards.concertsId);
      expect(c.read(boardsViewModelProvider).joinError, isNull);
    });

    test('create accepts 30 emoji names and 60 emoji board names', () async {
      final c = containerFor(fakes);
      final vm = await vmOf(c);
      final id = await vm.create('\u{1F600}' * 60, '\u{1F600}' * 30);
      expect(id, isNotNull);
      expect(c.read(boardsViewModelProvider).createError, isNull);
    });
  });
}
