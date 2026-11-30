import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/routing/router.dart';
import 'package:lookout/routing/routes.dart';
import 'package:lookout/ui/settings/widgets/settings_screen.dart';

// BUG: B32. SettingsScreen._pickRepeat pops with the screen's BuildContext
// (`Navigator.pop(context, d)`) instead of the dialog's. In the real app
// Settings lives in a StatefulShellBranch (nested navigator) while showDialog
// uses the root navigator, so the pop targets the branch navigator: the
// dialog stays open and the choice is never saved. The existing widget test
// passes only because it mounts SettingsScreen in a plain MaterialApp.
void main() {
  testWidgets('repeat choice is saved when Settings is inside the app shell', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = FakeSettingsRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(settings),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LookoutApp)),
    );
    container.read(routerProvider).go(Routes.settings);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(SettingsScreen.repeatRowKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(SimpleDialog), findsNothing);
    expect((await settings.alertSettings()).repeatAfterDays, 7);
  });
}
