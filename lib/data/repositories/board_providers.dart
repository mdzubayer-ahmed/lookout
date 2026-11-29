import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/board_check.dart';
import '../../domain/models/board_target.dart';
import '../services/share_service.dart';
import 'board_repository.dart';
import 'fake_board_repository.dart';
import 'repository_providers.dart';

/// The signed-in user's boards. Keyed on the uid like the watch repository:
/// a different account gets a fresh store. The fake is seeded with SPEC
/// section 6; the Firestore one (T12) replaces it. Signed out, it is empty.
final boardRepositoryProvider = Provider<BoardRepository>((ref) {
  final uid = ref.watch(currentUidProvider);
  final clock = ref.read(clockProvider);
  final repository = uid == null
      ? FakeBoardRepository(uid: '', clock: clock)
      : FakeBoardRepository.seeded(uid: uid, clock: clock);
  ref.onDispose(repository.dispose);
  return repository;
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

/// Until the watch engine (T06 SourceRepository.read) is wired for boards,
/// "Add my check" records the fake source's value: the latest value members
/// saw, or "not on sale" when there is none.
final boardValueReaderProvider = Provider<BoardValueReader>(
  (ref) => (target, checks) async {
    final valued = [
      for (final c in checks)
        if (c.value != null) c,
    ];
    if (valued.isEmpty) return (value: null, inStock: false);
    final latest = valued.reduce(
      (a, b) => b.checkedAt.isAfter(a.checkedAt) ? b : a,
    );
    return (value: latest.value, inStock: true);
  },
);
