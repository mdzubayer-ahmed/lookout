import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/board_repository.dart';
import 'package:lookout/domain/models/board.dart';
import 'package:lookout/data/repositories/fake_board_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';

import 'fake_share_service.dart';

/// Seeded boards for the signed-in user (uid [uid]) plus the overrides that
/// install them. [asUser] gives a second user of the same boards.
class BoardFakes {
  BoardFakes({DateTime? now, this.uid = 'me'})
    : now = now ?? DateTime.utc(2026, 11, 29, 12) {
    repo = FakeBoardRepository.seeded(uid: uid, clock: () => this.now);
  }

  final String uid;
  DateTime now;
  late final FakeBoardRepository repo;
  final share = FakeShareService();
  final auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca');

  /// Overrides for the signed-in user [uid]. A second user passes
  /// [as] (their own repository over the same data).
  List<Override> overrides({FakeBoardRepository? as}) => [
    authRepositoryProvider.overrideWithValue(auth),
    clockProvider.overrideWithValue(() => now),
    currentUidProvider.overrideWithValue((as ?? repo).uid),
    // The fake auth user has its own uid; the alert center must agree with
    // the acting board user.
    alertCenterProvider.overrideWith(
      (ref) => AlertCenter(
        settings: ref.watch(settingsRepositoryProvider),
        notifications: ref.watch(notificationRepositoryProvider),
        clock: ref.watch(clockProvider),
        ownerUid: (as ?? repo).uid,
        currentUid: () => (as ?? repo).uid,
      ),
    ),
    boardRepositoryProvider.overrideWithValue(as ?? repo),
    shareServiceProvider.overrideWithValue(share),
  ];
}

/// A repository that fails: every read ([onlyWrites] false) or every write.
class FailingBoardRepository extends FakeBoardRepository {
  FailingBoardRepository(FakeBoardRepository base, {this.onlyWrites = false})
    : super(uid: base.uid, data: base.data);

  final bool onlyWrites;

  static const _down = BoardRepositoryException(BoardError.network);

  @override
  Stream<Board?> board(String boardId) =>
      onlyWrites ? super.board(boardId) : Stream.error(_down);

  @override
  Future<void> removeTarget(String boardId, String targetId) =>
      Future.error(_down);
}

/// board() fails while [online] is false (an outage that has ended by the
/// time the user taps Retry). [calls] counts subscriptions.
class FlakyOnceBoardRepository extends FakeBoardRepository {
  FlakyOnceBoardRepository(FakeBoardRepository base)
    : super(uid: base.uid, data: base.data);

  int calls = 0;
  bool online = false;

  @override
  Stream<Board?> board(String boardId) {
    calls++;
    if (!online) {
      return Stream.error(const BoardRepositoryException(BoardError.network));
    }
    return super.board(boardId);
  }
}
