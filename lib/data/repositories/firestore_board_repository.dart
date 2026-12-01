import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/display_name.dart';
import '../../domain/join_code.dart';
import '../../domain/models/board.dart';
import '../../domain/models/board_check.dart';
import '../../domain/models/board_counts.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/member.dart';
import '../../domain/models/watch_draft.dart';
import '../services/firestore_writer.dart';
import 'board_repository.dart';
import 'firestore_mappers.dart';

typedef _Doc = DocumentSnapshot<Map<String, dynamic>>;

/// [BoardRepository] on `boards/**`, `joinCodes/*` and the `names/*`
/// reservation docs (PLAN section 2, firestore.rules). Every write is one
/// batch that matches what the rules check across documents: board creation
/// writes board + join code + owner member + name; join writes member + name;
/// leave and removal delete the member and free its name together.
class FirestoreBoardRepository implements BoardRepository {
  FirestoreBoardRepository({
    required this.firestore,
    required this.uid,
    DateTime Function()? clock,
    FirestoreWriter? writer,
    Random? random,
    Future<int> Function(Query<Map<String, dynamic>> query)? countOf,
  }) : _countOf = countOf ?? _serverCount,
       _clock = clock ?? DateTime.now,
       _writer = writer ?? FirestoreWriter(),
       _random = random ?? Random.secure();

  final FirebaseFirestore firestore;
  final String uid;
  final DateTime Function() _clock;
  final FirestoreWriter _writer;
  final Random _random;
  final Future<int> Function(Query<Map<String, dynamic>> query) _countOf;

  static Future<int> _serverCount(Query<Map<String, dynamic>> query) async =>
      (await query.count().get()).count ?? 0;

  bool get _signedOut => uid.isEmpty;

  CollectionReference<Map<String, dynamic>> get _boards =>
      firestore.collection('boards');
  DocumentReference<Map<String, dynamic>> _joinCode(String code) =>
      firestore.collection('joinCodes').doc(code);
  CollectionReference<Map<String, dynamic>> _members(String bid) =>
      _boards.doc(bid).collection('members');
  CollectionReference<Map<String, dynamic>> _names(String bid) =>
      _boards.doc(bid).collection('names');
  CollectionReference<Map<String, dynamic>> _targets(String bid) =>
      _boards.doc(bid).collection('targets');
  CollectionReference<Map<String, dynamic>> _checks(String bid, String tid) =>
      _targets(bid).doc(tid).collection('checks');

  static BoardRepositoryException _error(BoardError e, {String? boardId}) =>
      BoardRepositoryException(e, boardId: boardId);

  /// Runs [op]; any Firebase failure becomes a [BoardError] (never the SDK's
  /// own message).
  Future<T> _guard<T>(
    Future<T> Function() op, {
    BoardError onDenied = BoardError.notMember,
  }) async {
    try {
      return await op();
    } on BoardRepositoryException {
      rethrow;
    } on FirebaseException catch (e) {
      throw _error(isPermissionDenied(e) ? onDenied : BoardError.network);
    }
  }

  /// A read that answers "not a member" instead of throwing when the rules
  /// deny it.
  Future<_Doc?> _tryGet(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      return await ref.get();
    } on FirebaseException catch (e) {
      if (isPermissionDenied(e)) return null;
      throw _error(BoardError.network);
    }
  }

  Future<Board> _asMember(String bid) async {
    if (_signedOut) throw _error(BoardError.notMember);
    final doc = await _tryGet(_boards.doc(bid));
    if (doc == null || !doc.exists) throw _error(BoardError.notMember);
    return FirestoreMappers.boardFromMap(doc.id, doc.data()!, _clock());
  }

  Future<Board> _asOwner(String bid) async {
    final board = await _asMember(bid);
    if (board.ownerId != uid) throw _error(BoardError.notOwner);
    return board;
  }

  Future<void> _requireTarget(String bid, String tid) async {
    final doc = await _tryGet(_targets(bid).doc(tid));
    if (doc == null || !doc.exists) throw _error(BoardError.targetNotFound);
  }

  /// Snapshots mapped with [map]; a rules denial (the user left or was
  /// removed) emits [whenDenied], any other error a network [BoardError].
  Stream<T> _stream<S, T>(Stream<S> source, T Function(S) map, T whenDenied) {
    return source
        .map(map)
        .transform(
          StreamTransformer.fromHandlers(
            handleError: (e, st, sink) {
              if (isPermissionDenied(e)) {
                sink.add(whenDenied);
              } else {
                sink.addError(_error(BoardError.network), st);
              }
            },
          ),
        );
  }

  // -- boards -----------------------------------------------------------------

  @override
  Stream<List<Board>> myBoards() {
    if (_signedOut) return Stream.value(const []);
    final cache = <String, Board>{};
    final sub = <String, List<StreamSubscription<Object?>>>{};
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? group;
    var ids = <String>[];
    var emitting = false;
    var again = false;
    late final StreamController<List<Board>> out;

    Future<void> emit() async {
      if (emitting) {
        again = true;
        return;
      }
      emitting = true;
      try {
        do {
          again = false;
          final current = [...ids];
          for (final id in current) {
            if (cache.containsKey(id)) continue;
            final doc = await _tryGet(_boards.doc(id));
            if (doc != null && doc.exists) {
              cache[id] = FirestoreMappers.boardFromMap(
                id,
                doc.data()!,
                _clock(),
              );
            }
          }
          if (out.isClosed) return;
          out.add(
            [
              for (final id in current)
                if (cache[id] != null) cache[id]!,
            ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
          );
        } while (again);
      } on Object catch (e, st) {
        if (!out.isClosed) out.addError(e, st);
      } finally {
        emitting = false;
      }
    }

    void watchBoard(String id) {
      // Counts change with members and targets: re-emit on every change after
      // the first snapshot of each.
      List<StreamSubscription<Object?>> subs = [];
      for (final col in [_members(id), _targets(id)]) {
        var first = true;
        subs.add(
          col.snapshots().listen((_) {
            if (first) {
              first = false;
              return;
            }
            unawaited(emit());
          }, onError: (Object _) {}),
        );
      }
      sub[id] = subs;
    }

    out = StreamController<List<Board>>(
      onListen: () {
        group = firestore
            .collectionGroup('members')
            .where('uid', isEqualTo: uid)
            .snapshots()
            .listen(
              (snap) {
                ids = [
                  for (final d in snap.docs)
                    if (d.reference.parent.parent != null)
                      d.reference.parent.parent!.id,
                ];
                for (final id in sub.keys.toList()) {
                  if (!ids.contains(id)) {
                    for (final s in sub.remove(id)!) {
                      s.cancel();
                    }
                    cache.remove(id);
                  }
                }
                for (final id in ids) {
                  if (!sub.containsKey(id)) watchBoard(id);
                }
                unawaited(emit());
              },
              onError: (Object e, StackTrace st) {
                out.addError(_error(BoardError.network), st);
              },
            );
      },
      onCancel: () async {
        await group?.cancel();
        for (final list in sub.values) {
          for (final s in list) {
            await s.cancel();
          }
        }
        sub.clear();
      },
    );
    return out.stream;
  }

  /// Whether [ref] exists on the server (false when it cannot be read).
  Future<bool> _serverExists(
    DocumentReference<Map<String, dynamic>> ref,
  ) async {
    try {
      return (await ref.get(const GetOptions(source: Source.server))).exists;
    } on FirebaseException {
      return false;
    }
  }

  Future<bool> _codeTaken(String code) async {
    try {
      return (await _joinCode(code).get()).exists;
    } on FirebaseException {
      return false;
    }
  }

  static String _boardName(String name) =>
      DisplayName.board(name) ??
      (throw ArgumentError.value(name, 'name', 'board names are 1-60 chars'));

  static String _memberName(String myName) =>
      DisplayName.member(myName) ??
      (throw ArgumentError.value(myName, 'myName', 'names are 1-30 chars'));

  /// The `names/{key}` document id for [name] ([DisplayName.member] already
  /// refuses names whose key cannot be one).
  static String _nameKey(String name) {
    final key = DisplayName.key(name);
    if (!DisplayName.isValidKey(key)) {
      throw ArgumentError.value(name, 'myName', 'name cannot be a key');
    }
    return key;
  }

  @override
  Future<Board> createBoard(String name, String myName) async {
    final boardName = _boardName(name);
    final memberName = _memberName(myName);
    if (_signedOut) throw _error(BoardError.notMember);
    return _guard(() async {
      var code = JoinCode.generate(_random);
      for (var i = 0; i < 8 && await _codeTaken(code); i++) {
        code = JoinCode.generate(_random);
      }
      final ref = _boards.doc();
      final key = _nameKey(memberName);
      final batch = firestore.batch()
        ..set(
          ref,
          FirestoreMappers.boardCreate(
            name: boardName,
            ownerId: uid,
            joinCode: code,
          ),
        )
        ..set(_joinCode(code), {'boardId': ref.id})
        ..set(
          _members(ref.id).doc(uid),
          FirestoreMappers.memberCreate(
            uid: uid,
            name: memberName,
            nameKey: key,
            role: MemberRole.owner,
            code: code,
          ),
        )
        ..set(_names(ref.id).doc(key), {'uid': uid});
      await _writer.commit(batch);
      return Board(
        id: ref.id,
        name: boardName,
        ownerId: uid,
        joinCode: code,
        createdAt: _clock(),
      );
    });
  }

  @override
  Future<Board> joinWithCode(String code, String myName) async {
    final memberName = _memberName(myName);
    final normal = JoinCode.normalize(code);
    if (normal == null) throw _error(BoardError.codeNotFound);
    if (_signedOut) throw _error(BoardError.notMember);
    // The code and the membership are read from the server: offline this is
    // a clear network error instead of a hung join.
    final codeDoc = await _guard(
      () => _joinCode(normal).get(const GetOptions(source: Source.server)),
      onDenied: BoardError.codeNotFound,
    );
    final boardId = codeDoc.data()?['boardId'];
    if (!codeDoc.exists || boardId is! String) {
      throw _error(BoardError.codeNotFound);
    }
    final mine = await _guard(() => _members(boardId).doc(uid).get());
    if (mine.exists) {
      throw _error(BoardError.alreadyMember, boardId: boardId);
    }
    final key = _nameKey(memberName);
    final batch = firestore.batch()
      ..set(
        _members(boardId).doc(uid),
        FirestoreMappers.memberCreate(
          uid: uid,
          name: memberName,
          nameKey: key,
          role: MemberRole.member,
          code: normal,
        ),
      )
      ..set(_names(boardId).doc(key), {'uid': uid});
    try {
      await _writer.commit(batch);
    } on FirebaseException catch (e) {
      if (!isPermissionDenied(e)) throw _error(BoardError.network);
      // The name doc cannot be read (rules). With the code still valid and no
      // membership yet, the only reason left for a valid join to be refused
      // is the name being taken; anything else is a generic failure.
      final stillValid = await _serverExists(_joinCode(normal));
      final nowMember = await _serverExists(_members(boardId).doc(uid));
      throw _error(
        stillValid && !nowMember ? BoardError.nameTaken : BoardError.network,
      );
    }
    try {
      return await _asMember(boardId);
    } on BoardRepositoryException {
      // Joined, but the board document is not readable yet (offline).
      return Board(
        id: boardId,
        name: '',
        ownerId: '',
        joinCode: normal,
        createdAt: _clock(),
      );
    }
  }

  /// Deletes member [memberUid] of [boardId] and frees its name in the same
  /// batch (the rules require both).
  Future<void> _removeMemberDoc(String boardId, String memberUid) async {
    final doc = await _tryGet(_members(boardId).doc(memberUid));
    if (doc == null || !doc.exists) throw _error(BoardError.notMember);
    final data = doc.data()!;
    final name = data['name'];
    final key = data['nameKey'] is String
        ? data['nameKey']! as String
        : DisplayName.key(name is String ? name : '');
    final batch = firestore.batch()
      ..delete(_members(boardId).doc(memberUid))
      ..delete(_names(boardId).doc(key));
    await _writer.commit(batch);
  }

  @override
  Future<void> leave(String boardId) => _guard(() async {
    final board = await _asMember(boardId);
    if (board.ownerId == uid) throw _error(BoardError.ownerCannotLeave);
    await _removeMemberDoc(boardId, uid);
  });

  @override
  Stream<Board?> board(String boardId) {
    if (_signedOut) return Stream.value(null);
    return _stream(
      _boards.doc(boardId).snapshots(),
      (doc) => doc.exists
          ? FirestoreMappers.boardFromMap(doc.id, doc.data()!, _clock())
          : null,
      null,
    );
  }

  @override
  Stream<List<Member>> members(String boardId) {
    if (_signedOut) return Stream.value(const []);
    return _stream(_members(boardId).snapshots(), (snap) {
      final now = _clock();
      return [
        for (final d in snap.docs)
          FirestoreMappers.memberFromMap(d.id, d.data(), now),
      ]..sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    }, const <Member>[]);
  }

  @override
  Future<void> removeMember(String boardId, String memberUid) =>
      _guard(() async {
        final board = await _asOwner(boardId);
        if (memberUid == board.ownerId) {
          throw _error(BoardError.ownerCannotLeave);
        }
        await _removeMemberDoc(boardId, memberUid);
      });

  // -- targets ----------------------------------------------------------------

  @override
  Stream<List<BoardTarget>> targets(String boardId) {
    if (_signedOut) return Stream.value(const []);
    return _stream(_targets(boardId).snapshots(), (snap) {
      final now = _clock();
      return [
        for (final d in snap.docs)
          FirestoreMappers.targetFromMap(d.id, boardId, d.data(), now),
      ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }, const <BoardTarget>[]);
  }

  @override
  Future<String> addTarget(
    String boardId,
    WatchDraft draft,
    Candidate candidate,
  ) => _guard(() async {
    await _asOwner(boardId);
    if (draft.type == WatchType.page) {
      throw ArgumentError.value(draft.type, 'draft', 'not a page watch');
    }
    final title = DisplayName.sanitise(draft.title, maxLength: 80);
    if (title == null) {
      throw ArgumentError.value(draft.title, 'draft', 'title is 1-80 chars');
    }
    final ref = _targets(boardId).doc();
    final batch = firestore.batch()
      ..set(ref, FirestoreMappers.targetCreate(draft, candidate, title));
    await _writer.commit(batch);
    return ref.id;
  });

  @override
  Future<void> removeTarget(String boardId, String targetId) =>
      _guard(() async {
        await _asOwner(boardId);
        await _requireTarget(boardId, targetId);
        final checks = await _checks(boardId, targetId).get();
        // Checks first, the target last, at most 500 deletes per batch.
        await _writer.deleteAll(firestore, [
          for (final d in checks.docs) d.reference,
          _targets(boardId).doc(targetId),
        ]);
      });

  @override
  Stream<List<BoardCheck>> checks(
    String boardId,
    String targetId, {
    required DateTime since,
  }) {
    if (_signedOut) return Stream.value(const []);
    return _stream(
      _checks(boardId, targetId)
          .where('checkedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(since))
          .orderBy('checkedAt')
          .snapshots(),
      (snap) {
        final now = _clock();
        return [
          for (final d in snap.docs)
            FirestoreMappers.boardCheckFromMap(d.id, targetId, d.data(), now),
        ];
      },
      const <BoardCheck>[],
    );
  }

  @override
  Future<void> addMyCheck(
    String boardId,
    String targetId, {
    double? value,
    required bool inStock,
  }) => _guard(() async {
    if (_signedOut) throw _error(BoardError.notMember);
    if (value != null && !(value.isFinite && value > 0 && value < 100000)) {
      throw ArgumentError.value(value, 'value', 'must be in (0, 100000)');
    }
    await _asMember(boardId);
    await _requireTarget(boardId, targetId);
    final ref = _checks(boardId, targetId).doc(BoardCheck.idFor(uid, _clock()));
    try {
      if ((await ref.get()).exists) {
        throw _error(BoardError.alreadyCheckedToday);
      }
    } on FirebaseException catch (e) {
      // Offline and not cached: write anyway, the server decides.
      if (!isUnreachable(e)) rethrow;
    }
    final batch = firestore.batch()
      ..set(
        ref,
        FirestoreMappers.boardCheckCreate(value: value, inStock: inStock),
      );
    try {
      await _writer.commit(batch);
    } on FirebaseException catch (e) {
      if (!isPermissionDenied(e)) throw _error(BoardError.network);
      // Refused: "already checked today" only when that check really exists
      // on the server (a skewed clock or a lost membership is not).
      throw _error(
        await _serverExists(ref)
            ? BoardError.alreadyCheckedToday
            : BoardError.network,
      );
    }
  });

  @override
  Future<void> deleteCheck(String boardId, String targetId, String checkId) =>
      _guard(() async {
        await _asOwner(boardId);
        await _requireTarget(boardId, targetId);
        final batch = firestore.batch()
          ..delete(_checks(boardId, targetId).doc(checkId));
        await _writer.commit(batch);
      });

  @override
  Future<BoardCounts> counts(String boardId) => _guard(() async {
    await _asMember(boardId);
    Future<int> size(CollectionReference<Map<String, dynamic>> col) async {
      try {
        return await _countOf(col);
      } on FirebaseException catch (e) {
        if (!isUnreachable(e)) rethrow;
        // Offline: the cached member and target lists.
        final cached = await col.get(const GetOptions(source: Source.cache));
        return cached.docs.length;
      }
    }

    return (
      members: await size(_members(boardId)),
      targets: await size(_targets(boardId)),
    );
  });
}
