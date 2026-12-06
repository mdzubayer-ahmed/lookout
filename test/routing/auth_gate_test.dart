import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/routing/routes.dart';
import 'package:lookout/routing/router.dart';
import 'package:lookout/ui/sign_in/widgets/sign_in_screen.dart';

void main() {
  const email = 'ana@mun.ca';
  const pass = 'test-pass-1';

  Finder appBarTitle(String title) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(title));
  Finder navTab(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    FakeAuthRepository auth,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(LookoutApp)));
  }

  testWidgets('signed out opens Sign in, even for a deep link', (tester) async {
    final container = await pumpApp(
      tester,
      FakeAuthRepository(accounts: {email: pass}),
    );
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    container.read(routerProvider).go(Routes.watch('sony'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(appBarTitle('Watch details'), findsNothing);
  });

  testWidgets('signed in opens Watches', (tester) async {
    await pumpApp(tester, FakeAuthRepository(signedInEmail: email));
    expect(appBarTitle('Watches'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
  });

  testWidgets('signing in on the screen opens Watches', (tester) async {
    await pumpApp(tester, FakeAuthRepository(accounts: {email: pass}));

    await tester.enterText(find.byKey(SignInScreen.emailKey), email);
    await tester.enterText(find.byKey(SignInScreen.passwordKey), pass);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(appBarTitle('Watches'), findsOneWidget);
  });

  testWidgets('a rate limit shows its line above Sign in', (tester) async {
    final auth = FakeAuthRepository(accounts: {email: pass})
      ..failWith = AuthFailureKind.tooManyRequests;
    await pumpApp(tester, auth);

    await tester.enterText(find.byKey(SignInScreen.emailKey), email);
    await tester.enterText(find.byKey(SignInScreen.passwordKey), pass);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    const copy = 'Too many tries. Wait a few minutes and try again.';
    expect(find.text(copy), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text(copy)).dy,
      lessThan(
        tester.getTopLeft(find.widgetWithText(FilledButton, 'Sign in')).dy,
      ),
    );
  });

  testWidgets('the rate-limit line fits at 412 wide and 200% text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final auth = FakeAuthRepository(accounts: {email: pass})
      ..failWith = AuthFailureKind.tooManyRequests;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            textScaler: TextScaler.linear(2.0),
          ),
          child: const LookoutApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(SignInScreen.emailKey), email);
    await tester.enterText(find.byKey(SignInScreen.passwordKey), pass);
    final button = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(
      find.text('Too many tries. Wait a few minutes and try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wrong password stays on Sign in with the SPEC error', (
    tester,
  ) async {
    await pumpApp(tester, FakeAuthRepository(accounts: {email: pass}));

    await tester.enterText(find.byKey(SignInScreen.emailKey), email);
    await tester.enterText(find.byKey(SignInScreen.passwordKey), 'wrong-1');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.text('Wrong email or password.'), findsOneWidget);
  });

  testWidgets('empty fields show the validation messages', (tester) async {
    await pumpApp(tester, FakeAuthRepository());

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Password must be at least 6 characters'), findsOneWidget);
  });

  testWidgets('a busy button shows a spinner and disables the form', (
    tester,
  ) async {
    await pumpApp(
      tester,
      FakeAuthRepository(
        accounts: {email: pass},
        latency: const Duration(seconds: 1),
      ),
    );

    await tester.enterText(find.byKey(SignInScreen.emailKey), email);
    await tester.enterText(find.byKey(SignInScreen.passwordKey), pass);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(SignInScreen.emailKey));
    expect(field.enabled, isFalse);

    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(appBarTitle('Watches'), findsOneWidget);
  });

  testWidgets('Sign out on Settings returns to Sign in', (tester) async {
    await pumpApp(tester, FakeAuthRepository(signedInEmail: email));

    await tester.tap(navTab('Settings'));
    await tester.pumpAndSettle();
    final signOut = find.widgetWithText(TextButton, 'Sign out');
    await tester.ensureVisible(signOut);
    expect(find.text(email), findsOneWidget);

    await tester.tap(signOut);
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('a failed sign out stays signed in and says why', (tester) async {
    final auth = FakeAuthRepository(signedInEmail: email);
    await pumpApp(tester, auth);
    await tester.tap(navTab('Settings'));
    await tester.pumpAndSettle();

    auth.offline = true;
    final signOut = find.widgetWithText(TextButton, 'Sign out');
    await tester.ensureVisible(signOut);
    await tester.tap(signOut);
    await tester.pumpAndSettle();

    expect(find.text('No connection. Try again.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
  });

  testWidgets('signed out, unknown and nested paths still open Sign in', (
    tester,
  ) async {
    final container = await pumpApp(
      tester,
      FakeAuthRepository(accounts: {email: pass}),
    );
    for (final location in ['/nope', '/watches/x/confirm']) {
      container.read(routerProvider).go(location);
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget, reason: location);
      expect(find.byType(NavigationBar), findsNothing, reason: location);
    }
  });
}
