import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/ui/core/theme/app_theme.dart';
import 'package:lookout/ui/settings/settings_copy.dart';
import 'package:lookout/ui/settings/widgets/settings_screen.dart';

class _ThrowingSettings extends FakeSettingsRepository {
  @override
  Future<void> saveAlertSettings(AlertSettings settings) async =>
      throw StateError('disk');
}

void main() {
  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(_ThrowingSettings()),
          aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a failed repeat save shows the error and keeps 3 days', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.repeatRowKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(find.text(SettingsCopy.saveFailed), findsOneWidget);
    expect(find.text('3 days'), findsOneWidget);
  });

  testWidgets('a failed quiet-hours save shows the error', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(SettingsScreen.quietRowKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text(SettingsCopy.saveFailed), findsOneWidget);
    expect(find.text('10 p.m. to 8 a.m.'), findsOneWidget);
  });
}
