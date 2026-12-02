import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/auth_user.dart';
import '../services/app_config.dart';
import '../services/auth_service.dart';
import '../services/firebase_bootstrap.dart';
import 'auth_repository.dart';
import 'check_repository.dart';
import 'fake_auth_repository.dart';
import 'fake_check_repository.dart';
import 'fake_watch_repository.dart';
import 'firebase_auth_repository.dart';
import 'firestore_check_repository.dart';
import 'firestore_watch_repository.dart';
import '../services/firestore_wipe.dart';
import 'sample_data.dart';
import 'watch_repository.dart';

/// The build-time switches. Tests override it to pick a backend.
final appConfigProvider = Provider<AppConfig>(
  (ref) => AppConfig.fromEnvironment(),
);

/// The app's [AuthRepository]: the in-memory fake (the default backend) or
/// Firebase Auth. Tests override it with a seeded [FakeAuthRepository].
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (ref.watch(appConfigProvider).usesFirebase) {
    final handles = ref.watch(firebaseHandlesProvider);
    return FirebaseAuthRepository(
      FirebaseAuthService(
        handles.auth,
        wiper: FirestoreWiper(handles.firestore),
      ),
    );
  }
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
///
/// Sign-out isolation relies on this: the user-scoped repositories are built
/// from this uid, so when it changes they are rebuilt, and every provider
/// that streams from them `ref.watch`es the repository provider, so it is
/// rebuilt too. That cancels its old stream subscription, and the
/// subscription's cancel closes the Firestore snapshot listener. The
/// repositories themselves hold no listeners. Never keep a long-lived
/// repository stream subscription obtained with `ref.read`; subscribe with
/// `ref.watch`, or cancel it yourself in `ref.onDispose`.
final currentUidProvider = Provider<String?>((ref) {
  ref.watch(authStateProvider);
  return ref.watch(authRepositoryProvider).currentUser?.uid;
});

/// The clock view models and fakes read. Tests override it with a fixed time.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The signed-in user's checks. Keyed on the uid: a different account gets a
/// fresh repository. The fake is seeded with SPEC section 6 for any user;
/// the Firestore one reads `users/{uid}/watches/*/checks`.
final checkRepositoryProvider = Provider<CheckRepository>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (ref.watch(appConfigProvider).usesFirebase) {
    return FirestoreCheckRepository(
      firestore: ref.watch(firebaseHandlesProvider).firestore,
      uid: uid ?? '',
    );
  }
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
  if (ref.watch(appConfigProvider).usesFirebase) {
    return FirestoreWatchRepository(
      firestore: ref.watch(firebaseHandlesProvider).firestore,
      uid: uid ?? '',
      checks: ref.watch(checkRepositoryProvider),
    );
  }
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
