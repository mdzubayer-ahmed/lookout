import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/data/repositories/firestore_board_repository.dart';
import 'package:lookout/data/repositories/firestore_check_repository.dart';
import 'package:lookout/data/repositories/firestore_watch_repository.dart';
import 'package:lookout/data/repositories/watch_repository.dart';
import 'package:lookout/data/services/firestore_writer.dart';

import '../../helpers/recording_firestore.dart';
import 'repository_contract.dart';

Set<String> paths(List<RecordedWrite> b, String kind) => {
  for (final w in b)
    if (w.kind == kind) w.path,
};

void main() {
  late RecordingFirestore fs;
  late FirestoreBoardRepository ana;

  setUp(() {
    fs = RecordingFirestore();
    ana = FirestoreBoardRepository(firestore: fs, uid: 'ana');
  });

  test(
    'createBoard is one batch: board, join code, owner member, name',
    () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      expect(fs.batches, hasLength(1));
      final b = fs.batches.single;
      expect(paths(b, 'set'), {
        'boards/${board.id}',
        'joinCodes/${board.joinCode}',
        'boards/${board.id}/members/ana',
        'boards/${board.id}/names/ana',
      });
      final member = b.firstWhere((w) => w.path.endsWith('/members/ana')).data!;
      expect(member['nameKey'], 'ana');
      expect(member['role'], 'owner');
      expect(member['code'], board.joinCode);
      final doc = b.firstWhere((w) => w.path == 'boards/${board.id}').data!;
      expect(doc['createdAt'], isA<FieldValue>());
      expect(doc['ownerId'], 'ana');
    },
  );

  test('join writes the member and its name in one batch', () async {
    final board = await ana.createBoard('Textbooks', 'Ana');
    fs.batches.clear();
    final ben = FirestoreBoardRepository(firestore: fs, uid: 'ben');
    await ben.joinWithCode(board.joinCode, 'Ben Q');
    final b = fs.batches.single;
    expect(paths(b, 'set'), {
      'boards/${board.id}/members/ben',
      'boards/${board.id}/names/ben q',
    });
    expect(b.first.data!['nameKey'], 'ben q');
    expect(b.first.data!['role'], 'member');
  });

  test(
    'leave and removeMember delete the member and free its name together',
    () async {
      final board = await ana.createBoard('Textbooks', 'Ana');
      final ben = FirestoreBoardRepository(firestore: fs, uid: 'ben');
      final cy = FirestoreBoardRepository(firestore: fs, uid: 'cy');
      await ben.joinWithCode(board.joinCode, 'Ben');
      await cy.joinWithCode(board.joinCode, 'Cy');
      fs.batches.clear();
      await ben.leave(board.id);
      expect(fs.batches.single.map((w) => '${w.kind} ${w.path}').toSet(), {
        'delete boards/${board.id}/members/ben',
        'delete boards/${board.id}/names/ben',
      });
      fs.batches.clear();
      await ana.removeMember(board.id, 'cy');
      expect(fs.batches.single.map((w) => '${w.kind} ${w.path}').toSet(), {
        'delete boards/${board.id}/members/cy',
        'delete boards/${board.id}/names/cy',
      });
    },
  );

  test('a target is written with a server createdAt', () async {
    final board = await ana.createBoard('Concerts', 'Ana');
    fs.batches.clear();
    await ana.addTarget(board.id, draft, candidate);
    final data = fs.batches.single.single.data!;
    expect(data['createdAt'], isA<FieldValue>());
    expect(data.keys.toSet(), {
      'title',
      'type',
      'sourceUrl',
      'sourceKind',
      'locator',
      'condition',
      'createdAt',
    });
  });

  test('a refused join with a valid code is nameTaken', () async {
    final board = await ana.createBoard('Textbooks', 'Ana');
    final ben = FirestoreBoardRepository(
      firestore: fs,
      uid: 'ben',
      writer: FirestoreWriter(
        commit: (_) => Future.error(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        ),
      ),
    );
    await expectLater(
      ben.joinWithCode(board.joinCode, 'Ana'),
      throwsA(
        isA<BoardRepositoryException>().having(
          (e) => e.error,
          'error',
          BoardError.nameTaken,
        ),
      ),
    );
  });

  test(
    'removeTarget deletes checks in batches of at most 500, target last',
    () async {
      final board = await ana.createBoard('Concerts', 'Ana');
      final tid = await ana.addTarget(board.id, draft, candidate);
      final col = fs.inner.collection('boards/${board.id}/targets/$tid/checks');
      for (var i = 0; i < 1203; i++) {
        await col.doc('u${i}_2026-01-01').set({
          'checkedAt': Timestamp.fromDate(DateTime.utc(2026)),
          'inStock': true,
          'value': 5,
        });
      }
      fs.batches.clear();
      await ana.removeTarget(board.id, tid);
      expect(fs.batches.map((b) => b.length), [500, 500, 204]);
      expect(fs.batches.last.last.path, 'boards/${board.id}/targets/$tid');
      expect((await col.get()).docs, isEmpty);
    },
  );

  group('offline', () {
    test('a commit that never completes does not hang a write', () async {
      final never = FirestoreWriter(
        timeout: const Duration(milliseconds: 50),
        commit: (_) => Completer<void>().future,
      );
      final board = await ana.createBoard('Concerts', 'Ana');
      final repo = FirestoreBoardRepository(
        firestore: fs,
        uid: 'ana',
        writer: never,
      );
      final tid = await repo.addTarget(board.id, draft, candidate);
      expect(tid, isNotEmpty);
      final watches = FirestoreWatchRepository(
        firestore: fs,
        uid: 'ana',
        checks: FirestoreCheckRepository(
          firestore: fs,
          uid: 'ana',
          writer: never,
        ),
        writer: never,
      );
      expect(await watches.create(draft, candidate), isNotEmpty);
    });

    test('a denial before the timeout still surfaces', () async {
      final denied = FirestoreWriter(
        commit: (_) => Future.error(
          FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
          ),
        ),
      );
      final watches = FirestoreWatchRepository(
        firestore: fs,
        uid: 'ana',
        checks: FirestoreCheckRepository(firestore: fs, uid: 'ana'),
        writer: denied,
      );
      await expectLater(
        watches.create(draft, candidate),
        throwsA(isA<WatchRepositoryException>()),
      );
      final boards = FirestoreBoardRepository(
        firestore: fs,
        uid: 'ana',
        writer: denied,
      );
      await expectLater(
        boards.createBoard('X', 'Ana'),
        throwsA(isA<BoardRepositoryException>()),
      );
    });

    test(
      'joining while the server is unreachable is a network error',
      () async {
        final repo = FirestoreBoardRepository(
          firestore: _Unreachable(fs),
          uid: 'ben',
        );
        await expectLater(
          repo.joinWithCode('K7P-29Q', 'Ben'),
          throwsA(
            isA<BoardRepositoryException>().having(
              (e) => e.error,
              'error',
              BoardError.network,
            ),
          ),
        );
      },
    );
  });
}

/// Every read of a join code fails as offline.
class _Unreachable extends RecordingFirestore {
  _Unreachable(RecordingFirestore other) : super(other.inner);

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (path == 'joinCodes')
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    return super.collection(path);
  }
}
