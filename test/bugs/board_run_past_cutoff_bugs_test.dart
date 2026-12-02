// BUG: B80. When the watches use up the daily budget, boardDailyRunProvider
// still calls BoardCheckRunner.runDaily and BoardAlertRunner.runAll. Both read
// before they look at the shared cutoff: myBoards() and then targets() for
// every board, each read allowed up to 15 s (firstValueTimeout). A run that
// is already past the 7.5 min cutoff (watches can end at about 8.5 min) can
// spend 15 s x (2 + boards) on reads whose result is thrown away, which
// pushes it past WorkManager's 10 minute limit.
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_check_runner.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/domain/models/board.dart';
import 'package:lookout/domain/models/board_target.dart';

class _CountingBoards extends FakeBoardRepository {
  _CountingBoards(DateTime now)
    : super(
        uid: 'u1',
        data: FakeBoardData.seeded('u1', now),
        clock: () => now,
      );
  int myBoardsReads = 0;
  int targetReads = 0;

  @override
  Stream<List<Board>> myBoards() {
    myBoardsReads++;
    return super.myBoards();
  }

  @override
  Stream<List<BoardTarget>> targets(String boardId) {
    targetReads++;
    return super.targets(boardId);
  }
}

void main() {
  test('B80 a board run started past the cutoff reads no boards', () async {
    final now = DateTime.utc(2030, 1, 1, 15);
    final boards = _CountingBoards(now);
    // The watches ended 8 minutes into the run.
    final started = now.subtract(const Duration(minutes: 8));
    final report = await BoardCheckRunner(
      boards: boards,
      source: FakeSourceRepository(),
      uid: 'u1',
      clock: () => now,
    ).runDaily(started);
    expect(report.stoppedEarly, isTrue);
    expect(boards.myBoardsReads, 0);
    expect(boards.targetReads, 0);
  });
}
