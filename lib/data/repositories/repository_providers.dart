import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/auth_user.dart';
import 'auth_repository.dart';
import 'check_repository.dart';
import 'fake_auth_repository.dart';
import 'fake_check_repository.dart';
import 'fake_watch_repository.dart';
import 'sample_data.dart';
import 'watch_repository.dart';

/// The app's [AuthRepository]. The in-memory fake until the Firebase slice
/// (T12); tests override it with a seeded [FakeAuthRepository].
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final repository = FakeAuthRepository(
    latency: const Duration(milliseconds: 400),
  );
  ref.onDispose(repository.dispose);
  return repository;
});

/// The signed-in user, or null when signed out.
final authStateProvider = StreamProvider<AuthUser?>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges(),
);

/// The signed-in uid, or null. Rebuilds on every auth change but only
/// notifies when the uid itself changes, so user-scoped providers that
/// watch it are rebuilt (and never leak one user's data to the next) exactly
/// when the account changes.
final currentUidProvider = Provider<String?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(authRepositoryProvider).currentUser?.uid;
});

/// The clock view models and fakes read. Tests override it with a fixed time.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The signed-in user's checks. Keyed on the uid: a different account gets a
/// fresh repository. The fake is seeded with SPEC section 6 for any user;
/// the Firestore one (T12) will read `users/{uid}/watches/*/checks`.
final checkRepositoryProvider = Provider<CheckRepository>((ref) {
  final uid = ref.watch(currentUidProvider);
  final repository = FakeCheckRepository(
    checks: uid == null
        ? const []
        : SampleData(ref.read(clockProvider)()).checks,
  );
  ref.onDispose(repository.dispose);
  return repository;
});

/// The signed-in user's watches, keyed on the uid like
/// [checkRepositoryProvider]. Signed out, it is empty.
final watchRepositoryProvider = Provider<WatchRepository>((ref) {
  final uid = ref.watch(currentUidProvider);
  final repository = FakeWatchRepository(
    checks: ref.watch(checkRepositoryProvider),
    clock: ref.read(clockProvider),
    watches: uid == null
        ? const []
        : SampleData(ref.read(clockProvider)()).watches,
  );
  ref.onDispose(repository.dispose);
  return repository;
});
