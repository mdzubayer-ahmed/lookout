import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:lookout/routing/router.dart';
import 'package:lookout/routing/routes.dart';

void main() {
  late GoRouter router;

  Future<void> pumpAt(WidgetTester tester, String location) async {
    router = createRouter(initialLocation: location);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  Finder appBarTitle(String title) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(title));

  testWidgets('/watches/new is New watch, not a watch id', (tester) async {
    await pumpAt(tester, Routes.newWatch);
    expect(appBarTitle('New watch'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/watches/new/confirm reads its query parameters', (
    tester,
  ) async {
    await pumpAt(tester, '${Routes.confirmValue}?watch=w1&board=b1');
    expect(appBarTitle('Confirm value'), findsOneWidget);
    expect(find.text('watch: w1'), findsOneWidget);
    expect(find.text('board: b1'), findsOneWidget);
  });

  testWidgets('full-screen routes hide the nav bar and show a back arrow', (
    tester,
  ) async {
    await pumpAt(tester, Routes.watch('sony'));
    expect(appBarTitle('Watch details'), findsOneWidget);
    expect(find.text('id: sony'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(BackButton), findsOneWidget);

    router.go(Routes.board('b7'));
    await tester.pumpAndSettle();
    expect(appBarTitle('Board details'), findsOneWidget);
    expect(find.text('id: b7'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('/sign-in opens Sign in without the nav bar', (tester) async {
    await pumpAt(tester, Routes.signIn);
    expect(appBarTitle('Sign in'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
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
