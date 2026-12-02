import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/board_check.dart';
import '../../domain/models/board_target.dart';
import '../../domain/models/source_read.dart';
import '../services/firebase_bootstrap.dart';
import '../services/share_service.dart';
import 'board_repository.dart';
import 'check_runner_providers.dart';
import 'fake_board_repository.dart';
import 'firestore_board_repository.dart';
import 'repository_providers.dart';
import 'sample_boards.dart';

/// The one in-memory board store every fake account shares, seeded once
/// with SPEC section 6: the demo account ([SampleBoards.demoUid]) owns
/// Concerts and is a member of the other two. A second account sees nothing
/// until it joins with a code (K7P-29Q), and is then a plain member. The
/// Firestore backend does not use it.
final fakeBoardDataProvider = Provider<FakeBoardData>((ref) {
  final data = FakeBoardData.seeded(
    SampleBoards.demoUid,
    ref.read(clockProvider)(),
  );
  ref.onDispose(data.changes.close);
  return data;
});

/// The signed-in user's view of the shared boards. Signed out, it is empty.
final boardRepositoryProvider = Provider<BoardRepository>((ref) {
  final uid = ref.watch(currentUidProvider);
  final clock = ref.read(clockProvider);
  if (ref.watch(appConfigProvider).usesFirebase) {
    return FirestoreBoardRepository(
      firestore: ref.watch(firebaseHandlesProvider).firestore,
      uid: uid ?? '',
      clock: clock,
    );
  }
  if (uid == null) return FakeBoardRepository(uid: '', clock: clock);
  return FakeBoardRepository(
    uid: uid,
    data: ref.watch(fakeBoardDataProvider),
    clock: clock,
  );
});

/// How a join code is handed to other people. The clipboard until the owner
/// decides on `share_plus` (D8).
final shareServiceProvider = Provider<ShareService>(
  (ref) => const ClipboardShareService(),
);

/// What "Add my check" records for a target.
typedef BoardReading = ({double? value, bool inStock});

/// Reads a target's current value for the user's own check. [checks] are the
/// target's checks so far.
typedef BoardValueReader = Future<BoardReading> Function(
  BoardTarget target,
  List<BoardCheck> checks,
);

/// The target's value could not be read today (the page changed, or the
/// network failed). Nothing is saved.
class BoardValueLost implements Exception {
  const BoardValueLost();

  @override
  String toString() => 'BoardValueLost';
}

/// "Add my check" reads the target with the member's own phone, through
/// [SourceRepository.read] and the same source as the daily run (SPEC 4.4): no other member's value is used.
/// Throws [BoardValueLost] when it cannot be read.
final boardValueReaderProvider = Provider<BoardValueReader>(
  (ref) => (target, checks) async {
    final read = await ref.read(runnerSourceProvider).read(target.asWatch());
    switch (read) {
      case ValueRead(:final value, :final inStock):
        // D9: a board check has no value only when it is out of stock, so an
        // in-stock reading without a price cannot be saved.
        if (value == null && inStock == true) throw const BoardValueLost();
        return (value: value, inStock: inStock ?? value != null);
      case ValueLost():
        throw const BoardValueLost();
    }
  },
);
