import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/board_providers.dart';
import '../../../data/repositories/board_repository.dart';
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
  @override
  BoardsState build() {
    final cards = ref.watch(boardCardsProvider);
    if (cards.hasError && !cards.hasValue) {
      return const BoardsState(phase: BoardsPhase.error);
    }
    final list = cards.value;
    if (list == null) return const BoardsState(phase: BoardsPhase.loading);
    return BoardsState(phase: BoardsPhase.ready, cards: list);
  }

  /// A dialog opens: forget the previous error.
  void clearErrors() =>
      state = state.copyWith(joinError: () => null, createError: () => null);

  /// Join by [code] under [name]. Returns the board id to open, or null with
  /// [BoardsState.joinError] set. "Already on this board" returns the id and
  /// also sets the notice.
  Future<String?> join(String code, String name) async {
    final normal = JoinCode.normalize(code);
    if (normal == null) return _joinFailed(BoardCopy.invalidCode);
    final myName = DisplayName.member(name);
    if (myName == null) {
      return _joinFailed(BoardCopy.nameRequired);
    }
    state = state.copyWith(joinError: () => null);
    try {
      final board = await ref
          .read(boardRepositoryProvider)
          .joinWithCode(normal, myName);
      return board.id;
    } on BoardRepositoryException catch (e) {
      if (e.error == BoardError.alreadyMember && e.boardId != null) {
        state = state.copyWith(joinError: () => BoardCopy.alreadyMember);
        return e.boardId;
      }
      return _joinFailed(switch (e.error) {
        BoardError.codeNotFound => BoardCopy.codeNotFound,
        BoardError.nameTaken => BoardCopy.nameTaken,
        _ => CommonCopy.noConnection,
      });
    }
  }

  String? _joinFailed(String text) {
    state = state.copyWith(joinError: () => text);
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
      state = state.copyWith(createError: () => error);
      return null;
    }
    state = state.copyWith(createError: () => null);
    try {
      return (await ref.read(boardRepositoryProvider).createBoard(board, mine))
          .id;
    } on BoardRepositoryException {
      state = state.copyWith(createError: () => CommonCopy.noConnection);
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
