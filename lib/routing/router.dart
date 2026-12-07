import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/repositories/check_runner_providers.dart';
import '../data/repositories/repository_providers.dart';
import '../ui/board_details/widgets/board_details_screen.dart';
import '../ui/boards/widgets/boards_screen.dart';
import '../ui/chat/widgets/chat_screen.dart';
import '../ui/confirm_value/widgets/confirm_value_screen.dart';
import '../ui/core/widgets/app_shell.dart';
import '../ui/new_watch/widgets/new_watch_screen.dart';
import '../ui/settings/widgets/settings_screen.dart';
import '../ui/sign_in/widgets/sign_in_screen.dart';
import '../ui/watch_details/widgets/watch_details_screen.dart';
import '../ui/watches/widgets/watches_screen.dart';
import 'auth_gate.dart';
import 'deep_link.dart';
import 'routes.dart';

/// The app router. Screens 2, 7 and 9 live in the bottom-nav shell; screens
/// 3, 4, 5 and 8 are pushed on the root navigator so they cover the nav bar.
/// Signed-out users only ever see Sign in ([AuthGate]).
final routerProvider = Provider<GoRouter>((ref) {
  final gate = AuthGate(ref.watch(authRepositoryProvider));
  final router = createRouter(gate: gate);
  // Notification taps: warm (stream) and cold (the launching notification).
  final notifications = ref.watch(notificationRepositoryProvider);
  var disposed = false;
  final taps = notifications.openedRoutes.listen(
    (payload) => router.go(routeForPayload(payload)),
  );
  notifications.launchRoute().then((payload) {
    if (payload != null && !disposed) router.go(routeForPayload(payload));
  }, onError: (Object _) {});
  ref.onDispose(() {
    disposed = true;
    taps.cancel();
    router.dispose();
    gate.dispose();
  });
  return router;
});

/// Builds the route table. [gate] decides where signed-out and signed-in
/// users may go; the caller owns it and disposes it after the router.
GoRouter createRouter({
  required AuthGate gate,
  String initialLocation = Routes.watches,
}) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    refreshListenable: gate,
    // SPEC screen 6: unknown deep links and the bare root open Watches
    // (signed in); signed out, everything opens Sign in first.
    redirect: (context, state) => gate.redirect(state),
    errorBuilder: (context, state) => const WatchesScreen(),
    routes: [
      GoRoute(
        path: Routes.signIn,
        builder: (context, state) => const SignInScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.watches,
                builder: (context, state) => const WatchesScreen(),
                routes: [
                  // Declared before ':id' so "ask" and "new" are never ids.
                  GoRoute(
                    path: 'ask',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => const ChatScreen(),
                  ),
                  GoRoute(
                    path: 'new',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => NewWatchScreen(
                      boardId: state.uri.queryParameters['board'],
                      link: state.uri.queryParameters['link'],
                    ),
                    routes: [
                      GoRoute(
                        path: 'confirm',
                        parentNavigatorKey: rootKey,
                        builder: (context, state) => ConfirmValueScreen(
                          watchId: state.uri.queryParameters['watch'],
                          boardId: state.uri.queryParameters['board'],
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => WatchDetailsScreen(
                      watchId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.boards,
                builder: (context, state) => const BoardsScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => BoardDetailsScreen(
                      boardId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
