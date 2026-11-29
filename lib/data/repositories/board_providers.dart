import 'package:flutter_riverpod/flutter_riverpod.dart';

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
