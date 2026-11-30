import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/model_status.dart';
import 'package:lookout/ui/core/theme/app_theme.dart';
import 'package:lookout/ui/settings/widgets/settings_screen.dart';

void main() {
  late FakeSettingsRepository settings;
  late FakeAiRepository ai;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    settings = FakeSettingsRepository();
    ai = FakeAiRepository(
      status: const ModelStatus(
        ModelState.notInstalled,
        modelName: 'Qwen3 0.6B',
        sizeBytes: 600000000,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(settings),
          aiRepositoryProvider.overrideWithValue(ai),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the four sections and default values', (tester) async {
    await pump(tester);
    for (final t in [
      'Alerts',
      'Quiet hours',
      '10 p.m. to 8 a.m.',
      'Repeat alert after',
      '3 days',
      'On-device AI',
      'Qwen3 0.6B, Download (600 MB)',
      'Download on Wi-Fi only',
      'Sources',
      'Ticketmaster key',
      'Not set',
      'Account',
      'ana@mun.ca',
      'Sign out',
    ]) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
  });

  testWidgets('repeat choice is saved', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.repeatRowKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(find.text('7 days'), findsOneWidget);
    expect((await settings.alertSettings()).repeatAfterDays, 7);
  });

  testWidgets('Download passes the switch value', (tester) async {
    await pump(tester);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Download'));
    await tester.pumpAndSettle();
    expect(ai.downloadCalls, [false]);
  });

  testWidgets('Wi-Fi refusal shows the D27 line', (tester) async {
    await pump(tester);
    ai.status = const ModelStatus(
      ModelState.notInstalled,
      modelName: 'Qwen3 0.6B',
      issue: ModelIssue.needsWifi,
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Connect to Wi-Fi to download, or turn off Wi-Fi only.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('Remove key is disabled with no key', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    final remove = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'Remove key'),
    );
    expect(remove.onPressed, isNull);
  });

  testWidgets('download progress ring has a label', (tester) async {
    await pump(tester);
    ai.status = const ModelStatus(
      ModelState.downloading,
      modelName: 'Qwen3 0.6B',
      progress: 0.5,
    );
    await tester.pumpAndSettle();
    final ring = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.semanticsLabel, 'Downloading 50%');
  });

  testWidgets('model buttons are 48 dp with a model label', (tester) async {
    await pump(tester);
    final size = tester.getSize(find.widgetWithText(TextButton, 'Download'));
    expect(size.width >= 48 && size.height >= 48, isTrue);
    expect(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Download model',
      ),
      findsOneWidget,
    );
  });

  testWidgets('screen readers can activate the model button', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester);
    expect(
      tester.getSemantics(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == 'Download model',
        ),
      ),
      isSemantics(label: 'Download model', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  testWidgets('error shows Retry', (tester) async {
    await pump(tester);
    ai.status = const ModelStatus(ModelState.error, modelName: 'Qwen3 0.6B');
    await tester.pumpAndSettle();
    expect(find.text('Qwen3 0.6B, error'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
  });

  testWidgets('key dialog: obscured, Save, cleared, Remove key', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(SettingsScreen.keyFieldKey),
    );
    expect(field.obscureText, isTrue);

    await tester.enterText(find.byKey(SettingsScreen.keyFieldKey), 'nope');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('That key does not look right.'), findsOneWidget);

    await tester.enterText(find.byKey(SettingsScreen.keyFieldKey), 'ab12' * 3);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Saved securely'), findsOneWidget);
    expect(find.text('ab12' * 3), findsNothing);

    await tester.tap(find.byKey(SettingsScreen.keyRowKey));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(SettingsScreen.keyFieldKey))
          .controller!
          .text,
      isEmpty,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Remove key'));
    await tester.pumpAndSettle();
    expect(find.text('Not set'), findsOneWidget);
    expect(await settings.hasTicketmasterKey(), isFalse);
  });
}
