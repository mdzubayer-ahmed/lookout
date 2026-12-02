import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/repositories/notice_cleaner.dart';
import 'data/repositories/repository_providers.dart';
import 'routing/router.dart';
import 'ui/core/theme/app_theme.dart';

/// Root widget: theme from the design tokens, navigation from go_router.
///
/// Until the first sign-in state is known (Firebase restores the saved user
/// asynchronously) it shows a plain splash, so a signed-in user never sees
/// Sign in flash by.
class LookoutApp extends ConsumerWidget {
  const LookoutApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(noticeCleanupProvider);
    final auth = ref.watch(authStateProvider);
    if (auth.isLoading && !auth.hasValue) {
      return MaterialApp(
        title: 'Lookout',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        home: const Scaffold(
          body: Center(
            child: CircularProgressIndicator(key: LookoutApp.splashKey),
          ),
        ),
      );
    }
    return MaterialApp.router(
      title: 'Lookout',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      routerConfig: ref.watch(routerProvider),
    );
  }

  static const splashKey = Key('startup-splash');
}

/// Shown instead of the app when the chosen backend cannot start. [message]
/// is plain text from `BootstrapException`, never Firebase internals.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lookout',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(message, textAlign: TextAlign.center),
          ),
        ),
      ),
    );
  }
}
