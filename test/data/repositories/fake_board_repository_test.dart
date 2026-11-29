import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/sample_boards.dart';
import 'package:lookout/domain/join_code.dart';
import 'package:lookout/domain/models/board_check.dart';
import 'package:lookout/domain/models/member.dart';

void main() {
  var now = DateTime.utc(2026, 11, 29, 12);
  late FakeBoardRepository me;
  late FakeBoardRepository other;

  setUp(() {
    now = DateTime.utc(2026, 11, 29, 12);
    me = FakeBoardRepository.seeded(uid: 'me', clock: () => now);
    other = me.asUser('u-other');
  });

  Future<BoardError?> failure(Future<void> Function() run) async {
    try {
      await run();
    } on BoardRepositoryException catch (e) {
      return e.error;
    }
    return null;
  }

  test('seeded with the three SPEC boards and their counts', () async {
    final boards = await me.myBoards().first;
    expect(boards.map((b) => b.name), [
      "Concerts in St. John's",
      'Winter gear deals',
      'Textbooks, Winter 2027',
    ]);
    expect(await me.counts(SampleBoards.concertsId), (members: 8, targets: 3));
    expect(await me.counts(SampleBoards.winterId), (members: 12, targets: 5));
    expect(await me.counts(SampleBoards.textbooksId), (
      members: 21,
      targets: 9,
    ));
    expect(boards.first.joinCode, 'K7P-29Q');
    expect(boards.first.ownerId, 'me');
    for (final b in boards) {
      expect(JoinCode.isValid(b.joinCode), isTrue);
    }
  });

  test('createBoard makes a valid code and an owner member', () async {
    final board = await me.createBoard('  Bikes  ', 'Ana');
    expect(board.name, 'Bikes');
    expect(JoinCode.isValid(board.joinCode), isTrue);
    final members = await me.members(board.id).first;
    expect(members.single.role, MemberRole.owner);
    expect(members.single.uid, 'me');
    expect(await me.myBoards().first, contains(board));
  });

  test('joinWithCode adds a member; a wrong code and a repeat fail', () async {
    expect(await other.myBoards().first, isEmpty);
    await other.joinWithCode('k7p29q', 'Sam');
    expect((await other.myBoards().first).single.id, SampleBoards.concertsId);
    expect(await me.counts(SampleBoards.concertsId), (members: 9, targets: 3));

    expect(
      await failure(() => other.joinWithCode('ZZZ-ZZZ', 'Sam')),
      BoardError.codeNotFound,
    );
    try {
      await other.joinWithCode('K7P-29Q', 'Sam');
      fail('expected alreadyMember');
    } on BoardRepositoryException catch (e) {
      expect(e.error, BoardError.alreadyMember);
      expect(e.boardId, SampleBoards.concertsId);
    }
  });

  test('a non-member sees nothing; members see the board', () async {
    expect(await other.board(SampleBoards.concertsId).first, isNull);
    expect(await other.targets(SampleBoards.concertsId).first, isEmpty);
    expect(await me.board(SampleBoards.concertsId).first, isNotNull);
  });

  test('addMyCheck is one per member per UTC day', () async {
    await other.joinWithCode('K7P-29Q', 'Sam');
    await other.addMyCheck(
      SampleBoards.concertsId,
      SampleBoards.jazzId,
      value: 79,
      inStock: true,
    );
    expect(
      other.allChecks.where((c) => c.id == 'u-other_2026-11-29'),
      hasLength(1),
    );
    expect(
      await failure(
        () => other.addMyCheck(
          SampleBoards.concertsId,
          SampleBoards.jazzId,
          value: 78,
          inStock: true,
        ),
      ),
      BoardError.alreadyCheckedToday,
    );
    // Next UTC day it works again.
    now = DateTime.utc(2026, 11, 30, 0, 1);
    await other.addMyCheck(
      SampleBoards.concertsId,
      SampleBoards.jazzId,
      value: 78,
      inStock: true,
    );
  });

  test('addMyCheck rejects non-members and bad values', () async {
    expect(
      await failure(
        () => other.addMyCheck(
          SampleBoards.concertsId,
          SampleBoards.jazzId,
          value: 5,
          inStock: true,
        ),
      ),
      BoardError.notMember,
    );
    expect(
      () => me.addMyCheck(
        SampleBoards.concertsId,
        SampleBoards.jazzId,
        value: 0,
        inStock: true,
      ),
      throwsArgumentError,
    );
  });

  test('owner-only operations refuse a member', () async {
    await other.joinWithCode('K7P-29Q', 'Sam');
    expect(
      await failure(() => other.removeMember(SampleBoards.concertsId, 'me')),
      BoardError.notOwner,
    );
    expect(
      await failure(
        () => other.removeTarget(SampleBoards.concertsId, SampleBoards.jazzId),
      ),
      BoardError.notOwner,
    );
    expect(
      await failure(
        () => other.deleteCheck(
          SampleBoards.concertsId,
          SampleBoards.jazzId,
          'x',
        ),
      ),
      BoardError.notOwner,
    );
  });

  test(
    'removeTarget removes its checks; removeMember keeps past checks',
    () async {
      final id = SampleBoards.concertsId;
      final before = me.allChecks.length;
      final jazz = me.allChecks.where((c) => c.targetId == 't-jazz').length;
      await me.removeMember(id, 'u-maya');
      expect(await me.counts(id), (members: 7, targets: 3));
      expect(me.allChecks.length, before);

      await me.removeTarget(id, SampleBoards.jazzId);
      expect(await me.counts(id), (members: 7, targets: 2));
      expect(me.allChecks.length, before - jazz);
    },
  );

  test('leave: a member leaves, the owner cannot', () async {
    await other.joinWithCode('K7P-29Q', 'Sam');
    await other.leave(SampleBoards.concertsId);
    expect(await other.myBoards().first, isEmpty);
    expect(
      await failure(() => me.leave(SampleBoards.concertsId)),
      BoardError.ownerCannotLeave,
    );
  });

  test('deleteCheck removes one check', () async {
    final id = BoardCheck.idFor('u-maya', now);
    await me.deleteCheck(SampleBoards.concertsId, SampleBoards.jazzId, id);
    expect(
      me.allChecks.where((c) => c.id == id && c.targetId == 't-jazz'),
      isEmpty,
    );
  });

  test('streams re-emit after a change', () async {
    final seen = <int>[];
    final sub = me.myBoards().listen((l) => seen.add(l.length));
    await Future<void>.delayed(Duration.zero);
    await me.createBoard('Bikes', 'Ana');
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(seen, [3, 4]);
  });

  test('addMyCheck on a missing target is targetNotFound', () async {
    expect(
      await failure(
        () => me.addMyCheck(SampleBoards.concertsId, 'gone', inStock: true),
      ),
      BoardError.targetNotFound,
    );
  });

  test('counts is refused for a non-member', () async {
    expect(
      await failure(() => other.counts(SampleBoards.concertsId)),
      BoardError.notMember,
    );
    expect(await me.counts(SampleBoards.concertsId), (members: 8, targets: 3));
  });
}
