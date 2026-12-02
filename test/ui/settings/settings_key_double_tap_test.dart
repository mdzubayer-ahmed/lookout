import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/ui/core/theme/app_theme.dart';
import 'package:lookout/ui/settings/widgets/settings_screen.dart';

/// Secure storage takes a moment on a real phone (Keystore): every write
/// and delete waits for [gate].
class _SlowSettings extends FakeSettingsRepository {
  Completer<void> gate = Completer<void>();
  int writes = 0;
  int deletes = 0;

  @override
  Future<void> setTicketmasterKey(String key) async {
    writes++;
    await gate.future;
    await super.setTicketmasterKey(key);
  }

  @override
  Future<void> clearTicketmasterKey() async {
    deletes++;
    await gate.future;
    await super.clearTicketmasterKey();
  }
}

void main() {
  late _SlowSettings settings;

  /// Settings opened over a first page, as the shell's tab sits over the
  /// app: an extra pop shows that page instead of Settings.
  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settings = _SlowSettings();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(settings),
          aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SettingsScreen(),
                  ),
                ),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);
  }

  // BUG: B67 - a double tap on Save in the Ticketmaster key dialog runs two
  // saves; both pop when storage answers, and the second pop closes Settings.
  testWidgets('double tap on Save closes only the key dialog', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(SettingsScreen.keyFieldKey), 'ab12' * 3);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();
    settings.gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(settings.writes, 1);
    expect(find.text('Saved securely'), findsOneWidget);
  });

  // BUG: B67 - Cancel, the barrier or system back during a slow save must not
  // pop twice (the dialog stays mounted while it animates out).
  testWidgets('Cancel and back during a save keep Settings open', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(SettingsScreen.keyFieldKey), 'ab12' * 3);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pump();

    await tester.tap(
      find.widgetWithText(TextButton, 'Cancel'),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(AlertDialog), findsOneWidget);

    settings.gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(settings.writes, 1);
  });

  // BUG: B67 - the same double pop on Remove key.
  testWidgets('double tap on Remove key closes only the key dialog', (
    tester,
  ) async {
    await pump(tester);
    settings.gate.complete();
    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(SettingsScreen.keyFieldKey), 'ab12' * 3);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Saved securely'), findsOneWidget);

    settings.gate = Completer<void>();
    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Remove key'));
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'Remove key'));
    await tester.pump();
    settings.gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(settings.deletes, 1);
    expect(find.text('Not set'), findsOneWidget);
  });
}
