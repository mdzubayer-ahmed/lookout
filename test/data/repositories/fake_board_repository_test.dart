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

  group('cross-board isolation', () {
    // Checks and targets of the Winter board, probed through the Concerts
    // board id.
    late String winterTarget;
    setUp(() async {
      winterTarget = me.data.targets
          .firstWhere((t) => t.boardId == SampleBoards.winterId)
          .id;
      await me.addMyCheck(
        SampleBoards.winterId,
        winterTarget,
        value: 50,
        inStock: true,
      );
    });

    final since = DateTime.utc(2020);

    test('a member of A only cannot read B\'s checks through A', () async {
      await other.joinWithCode(SampleBoards.concertsCode, 'Zed');
      expect(
        await other
            .checks(SampleBoards.concertsId, winterTarget, since: since)
            .first,
        isEmpty,
      );
      expect(
        await other
            .checks(SampleBoards.winterId, winterTarget, since: since)
            .first,
        isEmpty,
      );
      expect(
        await me
            .checks(SampleBoards.winterId, winterTarget, since: since)
            .first,
        isNotEmpty,
      );
    });

    test('the owner of A cannot remove B\'s target checks via A', () async {
      final before = me.allChecks.length;
      expect(
        await failure(
          () => me.removeTarget(SampleBoards.concertsId, winterTarget),
        ),
        BoardError.targetNotFound,
      );
      expect(me.allChecks.length, before);
      expect(me.data.targets.any((t) => t.id == winterTarget), isTrue);
    });

    test('the owner of A cannot delete B\'s check via A', () async {
      final victim = me.allChecks.firstWhere((c) => c.targetId == winterTarget);
      expect(
        await failure(
          () =>
              me.deleteCheck(SampleBoards.concertsId, winterTarget, victim.id),
        ),
        BoardError.targetNotFound,
      );
      expect(me.allChecks, contains(victim));
    });
  });

  group('check values', () {
    for (final bad in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
      0.0,
      100000.0,
      -1.0,
    ]) {
      test('$bad is refused', () async {
        await expectLater(
          me.addMyCheck(
            SampleBoards.concertsId,
            SampleBoards.jazzId,
            value: bad,
            inStock: true,
          ),
          throwsArgumentError,
        );
      });
    }

    test('99999.99 and null are accepted', () async {
      await me.addMyCheck(
        SampleBoards.concertsId,
        SampleBoards.jazzId,
        value: 99999.99,
        inStock: true,
      );
      now = now.add(const Duration(days: 1));
      await me.addMyCheck(
        SampleBoards.concertsId,
        SampleBoards.jazzId,
        inStock: false,
      );
    });
  });

  group('names', () {
    test('board and member names are cleaned', () async {
      final b = await me.createBoard(' Bi\u200Bkes\u202E  club ', 'A\u0000na');
      expect(b.name, 'Bikes club');
      expect((await me.members(b.id).first).single.name, 'Ana');
    });

    test('invisible-only names are refused', () async {
      expect(() => me.createBoard('\u200B', 'Ana'), throwsArgumentError);
      expect(() => me.createBoard('Bikes', '\u202E'), throwsArgumentError);
      expect(
        () => other.joinWithCode(SampleBoards.concertsCode, '\uFEFF'),
        throwsArgumentError,
      );
    });

    test('a member name equal to another member\'s is refused', () async {
      expect(
        await failure(
          () => other.joinWithCode(SampleBoards.concertsCode, ' ANA '),
        ),
        BoardError.nameTaken,
      );
      expect(
        await failure(
          () => other.joinWithCode(SampleBoards.concertsCode, 'maya'),
        ),
        BoardError.nameTaken,
      );
      await other.joinWithCode(SampleBoards.concertsCode, 'Zed');
    });

    test(
      'a seeded name with hidden characters collides with its clean form',
      () async {
        me.data.members[SampleBoards.concertsId]!.add(
          Member(
            uid: 'u-dirty',
            name: ' Zo\u200B\u0301e \t ',
            role: MemberRole.member,
            code: SampleBoards.concertsCode,
            joinedAt: now,
          ),
        );
        expect(
          await failure(
            () => other.joinWithCode(SampleBoards.concertsCode, 'zoe'),
          ),
          BoardError.nameTaken,
        );
      },
    );
  });
}
