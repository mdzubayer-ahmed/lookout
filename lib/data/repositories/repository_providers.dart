import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/auth_user.dart';
import 'auth_repository.dart';
import 'fake_auth_repository.dart';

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
