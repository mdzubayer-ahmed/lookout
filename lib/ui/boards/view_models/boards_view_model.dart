import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/board_providers.dart';
import '../../../data/repositories/board_repository.dart';
import '../../../data/repositories/first_value.dart';
import '../../../domain/display_name.dart';
import '../../../domain/join_code.dart';
import '../../../domain/models/board_counts.dart';
import '../../core/common_copy.dart';
import '../board_copy.dart';

/// What Boards shows.
enum BoardsPhase { loading, ready, error }

/// One board card: name and "8 members · 3 targets" (computed counts).
class BoardCardData {
  const BoardCardData({
    required this.id,
    required this.name,
    required this.members,
    required this.targets,
  });

  final String id;
  final String name;
  final int members;
  final int targets;

  String get subtitle =>
      '${BoardCopy.members(members)} · ${BoardCopy.targetsCount(targets)}';

  String get semanticsLabel =>
      '$name, ${BoardCopy.members(members)}, '
      '${BoardCopy.targetsCount(targets)}. Opens board.';
}

/// The user's boards with their counts, live.
final boardCardsProvider = StreamProvider.autoDispose<List<BoardCardData>>((
  ref,
) {
  final repo = ref.watch(boardRepositoryProvider);
  return repo.myBoards().asyncMap((boards) async {
    final cards = <BoardCardData>[];
    for (final b in boards) {
      final BoardCounts counts;
      try {
        counts = await repo.counts(b.id);
      } on BoardRepositoryException catch (e) {
        // Left or removed while the list was being built: the next emission
        // no longer has this board.
        if (e.error == BoardError.notMember) continue;
        rethrow;
      }
      cards.add(
        BoardCardData(
          id: b.id,
          name: b.name,
          members: counts.members,
          targets: counts.targets,
        ),
      );
    }
    return cards;
  });
});

/// State of Boards (SPEC screen 7).
class BoardsState {
  const BoardsState({
    required this.phase,
    this.cards = const [],
    this.joinError,
    this.createError,
  });

  final BoardsPhase phase;
  final List<BoardCardData> cards;

  /// Shown in the Join dialog; also the "already on this board" notice
  /// (the board still opens).
  final String? joinError;
  final String? createError;

  BoardsState copyWith({
    String? Function()? joinError,
    String? Function()? createError,
  }) => BoardsState(
    phase: phase,
    cards: cards,
    joinError: joinError == null ? this.joinError : joinError(),
    createError: createError == null ? this.createError : createError(),
  );
}

/// Boards view model: the list, Join with code and Create board.
class BoardsViewModel extends Notifier<BoardsState> {
  // Kept on the instance: build() runs again on every boards emission and
  // must not wipe a dialog's error.
  String? _joinError;
  String? _createError;

  @override
  BoardsState build() {
    final cards = ref.watch(boardCardsProvider);
    if (cards.hasError && !cards.hasValue) {
      return BoardsState(
        phase: BoardsPhase.error,
        joinError: _joinError,
        createError: _createError,
      );
    }
    final list = cards.value;
    if (list == null) {
      return BoardsState(
        phase: BoardsPhase.loading,
        joinError: _joinError,
        createError: _createError,
      );
    }
    return BoardsState(
      phase: BoardsPhase.ready,
      cards: list,
      joinError: _joinError,
      createError: _createError,
    );
  }

  void _setJoinError(String? text) {
    _joinError = text;
    state = state.copyWith(joinError: () => text);
  }

  void _setCreateError(String? text) {
    _createError = text;
    state = state.copyWith(createError: () => text);
  }

  /// A dialog opens: forget the previous error.
  void clearErrors() {
    _setJoinError(null);
    _setCreateError(null);
  }

  /// Join by [code] under [name]. Returns the board id to open, or null with
  /// [BoardsState.joinError] set. "Already on this board" returns the id and
  /// also sets the notice.
  Future<String?> join(String code, String name) async {
    final normal = JoinCode.normalize(code);
    if (normal == null) return _joinFailed(BoardCopy.invalidCode);
    final myName = DisplayName.member(name);
    if (myName == null) {
      // Already on this board: open it, no name needed (SPEC 2.7).
      final mine = await _boardIdIfMember(normal);
      if (mine != null) {
        _setJoinError(BoardCopy.alreadyMember);
        return mine;
      }
      return _joinFailed(BoardCopy.nameRequired);
    }
    _setJoinError(null);
    try {
      final board = await ref
          .read(boardRepositoryProvider)
          .joinWithCode(normal, myName);
      return board.id;
    } on BoardRepositoryException catch (e) {
      if (e.error == BoardError.alreadyMember && e.boardId != null) {
        _setJoinError(BoardCopy.alreadyMember);
        return e.boardId;
      }
      return _joinFailed(switch (e.error) {
        BoardError.codeNotFound => BoardCopy.codeNotFound,
        BoardError.nameTaken => BoardCopy.nameTaken,
        _ => CommonCopy.noConnection,
      });
    }
  }

  Future<String?> _boardIdIfMember(String normalCode) async {
    try {
      final mine = await firstValue(
        ref.read(boardRepositoryProvider).myBoards(),
        within: firstValueTimeout,
      );
      for (final b in mine) {
        if (JoinCode.normalize(b.joinCode) == normalCode) return b.id;
      }
    } on Object {
      // Fall through to the name error.
    }
    return null;
  }

  String? _joinFailed(String text) {
    _setJoinError(text);
    return null;
  }

  /// Create a board. Returns its id to open, or null with
  /// [BoardsState.createError] set.
  Future<String?> create(String name, String myName) async {
    final board = DisplayName.board(name);
    final mine = DisplayName.member(myName);
    String? error;
    if (board == null) {
      error = BoardCopy.boardNameRequired;
    } else if (mine == null) {
      error = BoardCopy.nameRequired;
    }
    if (board == null || mine == null) {
      _setCreateError(error);
      return null;
    }
    _setCreateError(null);
    try {
      return (await ref.read(boardRepositoryProvider).createBoard(board, mine))
          .id;
    } on BoardRepositoryException {
      _setCreateError(CommonCopy.noConnection);
      return null;
    }
  }

  /// Retry after a load error.
  void retry() => ref.invalidate(boardCardsProvider);
}

final boardsViewModelProvider =
    NotifierProvider.autoDispose<BoardsViewModel, BoardsState>(
      BoardsViewModel.new,
    );
