import '../../domain/models/board.dart';
import '../../domain/models/candidate.dart';
import '../../domain/models/watch_draft.dart';
import '../../domain/models/board_check.dart';
import '../../domain/models/board_counts.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/member.dart';

/// Why a board operation failed. View models map these to SPEC copy.
enum BoardError {
  codeNotFound,
  alreadyMember,
  notMember,
  notOwner,
  ownerCannotLeave,
  alreadyCheckedToday,
  targetNotFound,
  nameTaken,
  network,
}

/// Thrown by a [BoardRepository]. [boardId] is set for
/// [BoardError.alreadyMember], so the app can open that board.
class BoardRepositoryException implements Exception {
  const BoardRepositoryException(this.error, {this.boardId});

  final BoardError error;
  final String? boardId;

  @override
  String toString() => 'BoardRepositoryException(${error.name})';
}

/// The signed-in user's shared boards (PLAN Slice 8). Fake in
/// fake_board_repository.dart; the Firestore one arrives with T12. Owner-only
/// operations throw [BoardError.notOwner] for anyone else (Firestore rules
/// enforce the same in T13).
abstract class BoardRepository {
  /// Boards the user is a member of, newest first; emits on every change.
  Stream<List<Board>> myBoards();

  /// Creates a board with a fresh join code; the creator is owner and member.
  Future<Board> createBoard(String name, String myName);

  /// Joins by code ("K7P-29Q"). Throws [BoardError.codeNotFound] for an
  /// unknown or malformed code and [BoardError.alreadyMember] (with the
  /// board id) when already on the board.
  Future<Board> joinWithCode(String code, String myName);

  /// Leaves a board. The owner cannot ([BoardError.ownerCannotLeave]).
  Future<void> leave(String boardId);

  /// The board, or null when it does not exist or the user is not a member.
  Stream<Board?> board(String boardId);

  Stream<List<Member>> members(String boardId);

  /// Owner only. Past checks of the removed member stay.
  Future<void> removeMember(String boardId, String uid);

  Stream<List<BoardTarget>> targets(String boardId);

  /// Owner only ([BoardError.notOwner] otherwise). Stores the card and the
  /// confirmed candidate's source and locator as a target (never a page
  /// watch) and returns its id. Page text of the candidate is not stored.
  Future<String> addTarget(
    String boardId,
    WatchDraft draft,
    Candidate candidate,
  );

  /// Owner only. Removes the target's checks with it.
  Future<void> removeTarget(String boardId, String targetId);

  /// Checks of one target at or after [since], oldest first.
  Stream<List<BoardCheck>> checks(
    String boardId,
    String targetId, {
    required DateTime since,
  });

  /// One per member per target per UTC day (id `<uid>_<yyyy-MM-dd>`);
  /// a second one that day throws [BoardError.alreadyCheckedToday]. [value]
  /// is null only when not on sale / out of stock.
  Future<void> addMyCheck(
    String boardId,
    String targetId, {
    double? value,
    required bool inStock,
  });

  /// Owner only.
  Future<void> deleteCheck(String boardId, String targetId, String checkId);

  /// Computed from the member and target records. [myBoards] emits again
  /// whenever a member or a target changes, so callers re-read this then.
  Future<BoardCounts> counts(String boardId);
}
