import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/routing/auth_gate.dart';
import 'package:lookout/routing/router.dart';
import 'package:lookout/routing/routes.dart';
import 'package:lookout/ui/new_watch/widgets/new_watch_screen.dart';

void main() {
  late GoRouter router;

  // Route-table tests run signed in; auth_gate_test covers signed out.
  Future<void> pumpAt(
    WidgetTester tester,
    String location, {
    bool signedIn = true,
  }) async {
    final auth = FakeAuthRepository(
      signedInEmail: signedIn ? 'ana@mun.ca' : null,
    );
    final gate = AuthGate(auth);
    addTearDown(gate.dispose);
    router = createRouter(gate: gate, initialLocation: location);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder appBarTitle(String title) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(title));

  testWidgets('/watches/new is New watch, not a watch id', (tester) async {
    await pumpAt(tester, Routes.newWatch);
    expect(appBarTitle('New watch'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/watches/new?link= fills the Link field', (tester) async {
    await pumpAt(
      tester,
      '${Routes.newWatch}?link=${Uri.encodeComponent('https://shop.example/a')}',
    );
    final field = tester.widget<TextField>(find.byKey(NewWatchScreen.linkKey));
    expect(field.controller!.text, 'https://shop.example/a');
  });

  testWidgets('/watches/new?board= is New target', (tester) async {
    await pumpAt(tester, '${Routes.newWatch}?board=b1');
    expect(appBarTitle('New target'), findsOneWidget);
  });

  testWidgets('/watches/new/confirm reads its query parameters', (
    tester,
  ) async {
    await pumpAt(tester, '${Routes.confirmValue}?watch=sony');
    expect(appBarTitle('Confirm value'), findsOneWidget);
    expect(find.text('Is this the price you mean?'), findsOneWidget);
    expect(find.text('Yes, use this value'), findsOneWidget);
  });

  testWidgets('full-screen routes hide the nav bar and show a back arrow', (
    tester,
  ) async {
    // The fake watch repository is seeded with SPEC section 6.
    await pumpAt(tester, Routes.watch('sony'));
    expect(appBarTitle('Sony WH-1000XM5'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);

    router.go(Routes.board('b7'));
    await tester.pumpAndSettle();
    // Boards are real now: an unknown id is "not a member".
    expect(find.text('You are not a member of this board.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/sign-in opens Sign in without the nav bar when signed out', (
    tester,
  ) async {
    await pumpAt(tester, Routes.signIn, signedIn: false);
    expect(find.text('Lookout'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/sign-in opens Watches when already signed in', (tester) async {
    await pumpAt(tester, Routes.signIn);
    expect(appBarTitle('Watches'), findsOneWidget);
  });

  testWidgets('the bare root redirects to Watches', (tester) async {
    await pumpAt(tester, '/');
    expect(appBarTitle('Watches'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, Routes.watches);
  });

  testWidgets('an unknown deep link shows Watches', (tester) async {
    await pumpAt(tester, '/no-such-screen');
    expect(appBarTitle('Watches'), findsOneWidget);
  });
}
