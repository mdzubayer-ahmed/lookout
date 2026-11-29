import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';

import '../data/repositories/auth_repository.dart';
import 'routes.dart';

/// Picks the start screen from the sign-in state (SPEC section 2): signed
/// out -> Sign in, signed in -> the shell starting on Watches.
///
/// It is the router's `refreshListenable`, so every auth change re-runs
/// [redirect] and the user lands on the right screen without the view
/// models navigating.
class AuthGate extends ChangeNotifier {
  AuthGate(this._auth) {
    _subscription = _auth.authStateChanges().listen((_) => notifyListeners());
  }

  final AuthRepository _auth;
  late final StreamSubscription<Object?> _subscription;

  bool get signedIn => _auth.currentUser != null;

  /// go_router redirect: null keeps the requested location.
  String? redirect(GoRouterState state) {
    final path = state.uri.path;
    final atSignIn = path == Routes.signIn;
    if (!signedIn) return atSignIn ? null : Routes.signIn;
    // Signed in: Sign in and the bare root both open Watches.
    if (atSignIn || path == '/') return Routes.watches;
    return null;
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
