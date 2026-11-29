import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';

Finder appBarTitle(String title) =>
    find.descendant(of: find.byType(AppBar), matching: find.text(title));

void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    // The shell is only reachable signed in.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shell shows the three tabs and starts on Watches', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    for (final label in ['Watches', 'Boards', 'Settings']) {
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    expect(appBarTitle('Watches'), findsOneWidget);
  });

  testWidgets('tapping a tab shows its screen', (tester) async {
    await pumpApp(tester);

    Future<void> tapTab(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    await tapTab('Boards');
    expect(appBarTitle('Boards'), findsOneWidget);
    expect(appBarTitle('Watches'), findsNothing);

    await tapTab('Settings');
    expect(appBarTitle('Settings'), findsOneWidget);
    expect(appBarTitle('Boards'), findsNothing);

    await tapTab('Watches');
    expect(appBarTitle('Watches'), findsOneWidget);
    expect(appBarTitle('Settings'), findsNothing);
  });
}
