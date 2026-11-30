import 'dart:async';
import 'dart:math';

import 'package:characters/characters.dart';

import '../../domain/display_name.dart';
import '../../domain/join_code.dart';
import '../../domain/models/board.dart';
import '../../domain/models/board_check.dart';
import '../../domain/models/board_counts.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/candidate.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch_draft.dart';
import '../../domain/models/member.dart';
import 'board_repository.dart';
import 'sample_boards.dart';

/// The shared store behind one or more [FakeBoardRepository]s, so tests can
/// let a second user join the first user's board.
class FakeBoardData {
  FakeBoardData({
    Iterable<Board> boards = const [],
    Map<String, List<Member>> members = const {},
    Iterable<BoardTarget> targets = const [],
    Iterable<BoardCheck> checks = const [],
    int seed = 1,
  }) : random = Random(seed) {
    this.boards.addAll(boards);
    members.forEach((id, list) => this.members[id] = [...list]);
    this.targets.addAll(targets);
    this.checks.addAll(checks);
  }

  /// SPEC section 6 boards for [uid], relative to [now].
  factory FakeBoardData.seeded(String uid, DateTime now) {
    final s = SampleBoards(now, uid);
    return FakeBoardData(
      boards: s.boards,
      members: s.members,
      targets: s.targets,
      checks: s.checks,
    );
  }

  final Random random;
  final boards = <Board>[];
  final members = <String, List<Member>>{};
  final targets = <BoardTarget>[];
  final checks = <BoardCheck>[];
  final changes = StreamController<void>.broadcast();
  int nextId = 1;

  void notify() => changes.add(null);
}

/// In-memory [BoardRepository] acting as user [uid].
class FakeBoardRepository implements BoardRepository {
  FakeBoardRepository({
    required this.uid,
    FakeBoardData? data,
    DateTime Function()? clock,
  }) : data = data ?? FakeBoardData(),
       _clock = clock ?? DateTime.now;

  /// The SPEC section 6 boards for [uid].
  factory FakeBoardRepository.seeded({
    required String uid,
    required DateTime Function() clock,
  }) => FakeBoardRepository(
    uid: uid,
    data: FakeBoardData.seeded(uid, clock()),
    clock: clock,
  );

  final String uid;
  final FakeBoardData data;
  final DateTime Function() _clock;

  /// Another user of the same boards, for example one who joins by code.
  FakeBoardRepository asUser(String otherUid) =>
      FakeBoardRepository(uid: otherUid, data: data, clock: _clock);

  /// Every stored check, for tests.
  List<BoardCheck> get allChecks => List.unmodifiable(data.checks);

  // -- helpers -------------------------------------------------------------

  List<Member> _members(String bid) => data.members[bid] ?? const [];

  bool _isMember(String bid) => _members(bid).any((m) => m.uid == uid);

  Board? _find(String bid) {
    for (final b in data.boards) {
      if (b.id == bid) return b;
    }
    return null;
  }

  Board _asMember(String bid) {
    final board = _find(bid);
    if (board == null || !_isMember(bid)) {
      throw const BoardRepositoryException(BoardError.notMember);
    }
    return board;
  }

  Board _asOwner(String bid) {
    final board = _asMember(bid);
    if (board.ownerId != uid) {
      throw const BoardRepositoryException(BoardError.notOwner);
    }
    return board;
  }

  Stream<T> _live<T>(T Function() read) {
    StreamSubscription<void>? sub;
    late final StreamController<T> controller;
    void emit() {
      try {
        controller.add(read());
      } on Object catch (e) {
        controller.addError(e);
      }
    }

    controller = StreamController<T>(
      onListen: () {
        emit();
        sub = data.changes.stream.listen((_) => emit());
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  static String _boardName(String name) =>
      DisplayName.board(name) ??
      (throw ArgumentError.value(name, 'name', 'board names are 1-60 chars'));

  static String _memberName(String myName) =>
      DisplayName.member(myName) ??
      (throw ArgumentError.value(myName, 'myName', 'names are 1-30 chars'));

  bool _targetInBoard(String boardId, String targetId) =>
      data.targets.any((t) => t.id == targetId && t.boardId == boardId);

  // -- BoardRepository -----------------------------------------------------

  @override
  Stream<List<Board>> myBoards() => _live(
    () => [
      for (final b in data.boards)
        if (_isMember(b.id)) b,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  );

  @override
  Future<Board> createBoard(String name, String myName) async {
    final boardName = _boardName(name);
    final memberName = _memberName(myName);
    final taken = {for (final b in data.boards) b.joinCode};
    var code = JoinCode.generate(data.random);
    while (taken.contains(code)) {
      code = JoinCode.generate(data.random);
    }
    final now = _clock();
    final board = Board(
      id: 'b-new-${data.nextId++}',
      name: boardName,
      ownerId: uid,
      joinCode: code,
      createdAt: now,
    );
    data.boards.add(board);
    data.members[board.id] = [
      Member(
        uid: uid,
        name: memberName,
        role: MemberRole.owner,
        code: code,
        joinedAt: now,
      ),
    ];
    data.notify();
    return board;
  }

  @override
  Future<Board> joinWithCode(String code, String myName) async {
    final memberName = _memberName(myName);
    final normal = JoinCode.normalize(code);
    final matches = [
      for (final b in data.boards)
        if (b.joinCode == normal) b,
    ];
    if (matches.isEmpty) {
      throw const BoardRepositoryException(BoardError.codeNotFound);
    }
    final board = matches.single;
    if (_isMember(board.id)) {
      throw BoardRepositoryException(
        BoardError.alreadyMember,
        boardId: board.id,
      );
    }
    if (DisplayName.isTaken(
      memberName,
      _members(board.id).map((m) => m.name),
    )) {
      throw const BoardRepositoryException(BoardError.nameTaken);
    }
    data.members[board.id] = [
      ..._members(board.id),
      Member(
        uid: uid,
        name: memberName,
        role: MemberRole.member,
        code: board.joinCode,
        joinedAt: _clock(),
      ),
    ];
    data.notify();
    return board;
  }

  @override
  Future<void> leave(String boardId) async {
    final board = _asMember(boardId);
    if (board.ownerId == uid) {
      throw const BoardRepositoryException(BoardError.ownerCannotLeave);
    }
    data.members[boardId] = [
      for (final m in _members(boardId))
        if (m.uid != uid) m,
    ];
    data.notify();
  }

  @override
  Stream<Board?> board(String boardId) =>
      _live(() => _isMember(boardId) ? _find(boardId) : null);

  @override
  Stream<List<Member>> members(String boardId) => _live(
    () => _isMember(boardId) ? List.unmodifiable(_members(boardId)) : const [],
  );

  @override
  Future<void> removeMember(String boardId, String memberUid) async {
    final board = _asOwner(boardId);
    if (memberUid == board.ownerId) {
      throw const BoardRepositoryException(BoardError.ownerCannotLeave);
    }
    if (!_members(boardId).any((m) => m.uid == memberUid)) {
      throw const BoardRepositoryException(BoardError.notMember);
    }
    data.members[boardId] = [
      for (final m in _members(boardId))
        if (m.uid != memberUid) m,
    ];
    data.notify();
  }

  @override
  Stream<List<BoardTarget>> targets(String boardId) => _live(
    () => _isMember(boardId)
        ? [
            for (final t in data.targets)
              if (t.boardId == boardId) t,
          ]
        : const [],
  );

  @override
  Future<String> addTarget(
    String boardId,
    WatchDraft draft,
    Candidate candidate,
  ) async {
    _asOwner(boardId);
    if (draft.type == WatchType.page) {
      throw ArgumentError.value(draft.type, 'draft', 'not a page watch');
    }
    final title = draft.title.trim();
    if (title.isEmpty || title.characters.length > 80) {
      throw ArgumentError.value(draft.title, 'draft', 'title is 1-80 chars');
    }
    final target = BoardTarget(
      id: 't-new-${data.nextId++}',
      boardId: boardId,
      title: title,
      type: draft.type,
      sourceUrl: draft.sourceUrl,
      sourceKind: candidate.sourceKind,
      locator: candidate.locator,
      condition: draft.condition,
      createdAt: _clock(),
    );
    data.targets.add(target);
    data.notify();
    return target.id;
  }

  @override
  Future<void> removeTarget(String boardId, String targetId) async {
    _asOwner(boardId);
    if (!_targetInBoard(boardId, targetId)) {
      throw const BoardRepositoryException(BoardError.targetNotFound);
    }
    data.targets.removeWhere((t) => t.id == targetId && t.boardId == boardId);
    data.checks.removeWhere((c) => c.targetId == targetId);
    data.notify();
  }

  @override
  Stream<List<BoardCheck>> checks(
    String boardId,
    String targetId, {
    required DateTime since,
  }) => _live(
    () => _isMember(boardId) && _targetInBoard(boardId, targetId)
        ? ([
            for (final c in data.checks)
              if (c.targetId == targetId && !c.checkedAt.isBefore(since)) c,
          ]..sort((a, b) => a.checkedAt.compareTo(b.checkedAt)))
        : const [],
  );

  @override
  Future<void> addMyCheck(
    String boardId,
    String targetId, {
    double? value,
    required bool inStock,
  }) async {
    _asMember(boardId);
    if (!_targetInBoard(boardId, targetId)) {
      throw const BoardRepositoryException(BoardError.targetNotFound);
    }
    if (value != null && !(value.isFinite && value > 0 && value < 100000)) {
      throw ArgumentError.value(value, 'value', 'must be in (0, 100000)');
    }
    final now = _clock();
    final id = BoardCheck.idFor(uid, now);
    if (data.checks.any((c) => c.targetId == targetId && c.id == id)) {
      throw const BoardRepositoryException(BoardError.alreadyCheckedToday);
    }
    data.checks.add(
      BoardCheck(
        id: id,
        targetId: targetId,
        uid: uid,
        checkedAt: now,
        value: value,
        inStock: inStock,
      ),
    );
    data.notify();
  }

  @override
  Future<void> deleteCheck(
    String boardId,
    String targetId,
    String checkId,
  ) async {
    _asOwner(boardId);
    if (!_targetInBoard(boardId, targetId)) {
      throw const BoardRepositoryException(BoardError.targetNotFound);
    }
    data.checks.removeWhere((c) => c.targetId == targetId && c.id == checkId);
    data.notify();
  }

  @override
  Future<BoardCounts> counts(String boardId) async {
    _asMember(boardId);
    return (
      members: _members(boardId).length,
      targets: data.targets.where((t) => t.boardId == boardId).length,
    );
  }
}
