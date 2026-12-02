import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/firestore_board_repository.dart';
import 'package:lookout/data/repositories/firestore_check_repository.dart';
import 'package:lookout/data/services/firestore_writer.dart';
import 'package:lookout/domain/display_name.dart';
import 'package:lookout/domain/models/check.dart';

import 'repository_contract.dart';

FirebaseException unavailable() =>
    FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');

Matcher boardError(BoardError e) =>
    throwsA(isA<BoardRepositoryException>().having((x) => x.error, 'error', e));

void main() {
  late FakeFirebaseFirestore fs;
  setUp(() => fs = FakeFirebaseFirestore());

  FirestoreWriter denying([void Function()? beforeDeny]) => FirestoreWriter(
    commit: (_) async {
      beforeDeny?.call();
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    },
  );

  group('offline counts', () {
    test(
      'board counts fall back to the cached member and target lists',
      () async {
        final ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
        final board = await ana.createBoard('Concerts', 'Ana');
        await ana.addTarget(board.id, draft, candidate);
        final offline = FirestoreBoardRepository(
          firestore: fs,
          uid: 'ana',
          countOf: (_) => Future.error(unavailable()),
        );
        expect(await offline.counts(board.id), (members: 1, targets: 1));
      },
    );

    test('a count error that is not offline is a network error', () async {
      final ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
      final board = await ana.createBoard('Concerts', 'Ana');
      final broken = FirestoreBoardRepository(
        firestore: fs,
        uid: 'ana',
        countOf: (_) => Future.error(
          FirebaseException(plugin: 'cloud_firestore', code: 'internal'),
        ),
      );
      await expectLater(
        broken.counts(board.id),
        boardError(BoardError.network),
      );
    });

    test('check count falls back to the cache offline', () async {
      final base = FirestoreCheckRepository(firestore: fs, uid: 'u');
      for (var i = 0; i < 3; i++) {
        await base.add(
          Check(id: 'c$i', watchId: 'w', checkedAt: DateTime.now(), value: 1),
        );
      }
      final offline = FirestoreCheckRepository(
        firestore: fs,
        uid: 'u',
        countOf: (_) => Future.error(unavailable()),
      );
      expect(await offline.count('w', since: DateTime.utc(2000)), 3);
      expect(await base.count('w', since: DateTime.utc(2000)), 3);
    });
  });

  group('addMyCheck denial', () {
    Future<(FirestoreBoardRepository, String, String)> setup(
      FirestoreWriter writer,
    ) async {
      final ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
      final board = await ana.createBoard('Concerts', 'Ana');
      final tid = await ana.addTarget(board.id, draft, candidate);
      return (
        FirestoreBoardRepository(firestore: fs, uid: 'ana', writer: writer),
        board.id,
        tid,
      );
    }

    test(
      'denied while the check exists on the server is alreadyCheckedToday',
      () async {
        late String bid;
        late String tid;
        final today = todaysCheckId();
        final (repo, b, t) = await setup(
          denying(
            () => fs.doc('boards/$bid/targets/$tid/checks/$today').set({
              'inStock': true,
              'value': 1,
            }),
          ),
        );
        bid = b;
        tid = t;
        await expectLater(
          repo.addMyCheck(bid, tid, value: 5, inStock: true),
          boardError(BoardError.alreadyCheckedToday),
        );
      },
    );

    test(
      'denied with no such check is a generic error, not alreadyCheckedToday',
      () async {
        final (repo, bid, tid) = await setup(denying());
        await expectLater(
          repo.addMyCheck(bid, tid, value: 5, inStock: true),
          boardError(BoardError.network),
        );
      },
    );
  });

  group('join denial', () {
    test('denied with the code valid is nameTaken', () async {
      final ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
      final board = await ana.createBoard('Textbooks', 'Ana');
      final ben = FirestoreBoardRepository(
        firestore: fs,
        uid: 'ben',
        writer: denying(),
      );
      await expectLater(
        ben.joinWithCode(board.joinCode, 'Ana'),
        boardError(BoardError.nameTaken),
      );
    });

    test('denied after the code vanished is a generic error', () async {
      final ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
      final board = await ana.createBoard('Textbooks', 'Ana');
      final ben = FirestoreBoardRepository(
        firestore: fs,
        uid: 'ben',
        writer: denying(() => fs.doc('joinCodes/${board.joinCode}').delete()),
      );
      await expectLater(
        ben.joinWithCode(board.joinCode, 'Ben'),
        boardError(BoardError.network),
      );
    });
  });

  group('names that cannot be document ids', () {
    for (final bad in ['a/b', '/', '..', '__x__', 'x' * 10 + '/y']) {
      test('"$bad" is not a member name', () async {
        expect(DisplayName.member(bad), isNull);
        final repo = FirestoreBoardRepository(firestore: fs, uid: 'ana');
        await expectLater(repo.createBoard('Board', bad), throwsArgumentError);
      });
    }

    test('a key longer than 120 code points is refused', () {
      // NFKD expands U+FDFA to 18 characters.
      final long = 'ﷺ' * 8;
      expect(DisplayName.key(long).runes.length, greaterThan(120));
      expect(DisplayName.member(long), isNull);
    });

    test('ordinary names still work', () {
      expect(DisplayName.member('José 2'), 'José 2');
    });
  });
}

String todaysCheckId() {
  final u = DateTime.now().toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return 'ana_${u.year}-${two(u.month)}-${two(u.day)}';
}
