import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../ui/board_details/widgets/board_details_screen.dart';
import '../ui/boards/widgets/boards_screen.dart';
import '../ui/confirm_value/widgets/confirm_value_screen.dart';
import '../ui/core/widgets/app_shell.dart';
import '../ui/new_watch/widgets/new_watch_screen.dart';
import '../ui/settings/widgets/settings_screen.dart';
import '../ui/sign_in/widgets/sign_in_screen.dart';
import '../ui/watch_details/widgets/watch_details_screen.dart';
import '../ui/watches/widgets/watches_screen.dart';
import 'routes.dart';

/// The app router. Screens 2, 7 and 9 live in the bottom-nav shell; screens
/// 3, 4, 5 and 8 are pushed on the root navigator so they cover the nav bar.
final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter();
  ref.onDispose(router.dispose);
  return router;
});

GoRouter createRouter({String initialLocation = Routes.watches}) {
  final rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootKey,
    initialLocation: initialLocation,
    // SPEC screen 6: unknown deep links and the bare root open Watches.
    redirect: (context, state) => state.uri.path == '/' ? Routes.watches : null,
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
                  // Declared before ':id' so "new" is never read as an id.
                  GoRoute(
                    path: 'new',
                    parentNavigatorKey: rootKey,
                    builder: (context, state) => NewWatchScreen(
                      boardId: state.uri.queryParameters['board'],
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
