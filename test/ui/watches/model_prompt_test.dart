// Owner request 2026-12-07: right after sign-in, Lookout asks to download
// the on-device model when none is installed.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/domain/models/model_status.dart';
import 'package:lookout/ui/watches/view_models/model_prompt_view_model.dart';
import 'package:lookout/ui/watches/widgets/watches_screen.dart';

import '../../helpers/check_fakes.dart';

void main() {
  Future<(CheckFakes, FakeAiRepository)> pump(
    WidgetTester tester, {
    ModelStatus status = const ModelStatus(ModelState.notInstalled),
  }) async {
    final fakes = CheckFakes();
    fakes.notifications.isEnabled = true;
    final ai = FakeAiRepository(status: status);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakes.overrides,
          aiRepositoryProvider.overrideWithValue(ai),
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    return (fakes, ai);
  }

  testWidgets('no model: the first screen asks to download it', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text(ModelPromptCopy.title), findsOneWidget);
    expect(find.byKey(WatchesScreen.modelDownloadKey), findsOneWidget);
  });

  testWidgets('Download now starts the download with the Wi-Fi switch', (
    tester,
  ) async {
    final (fakes, ai) = await pump(tester);
    ai.downloadResult = const ModelStatus(ModelState.ready);
    await tester.tap(find.byKey(WatchesScreen.modelDownloadKey));
    await tester.pumpAndSettle();
    expect(ai.downloadCalls, [await fakes.settings.modelWifiOnly()]);
    expect(find.text(ModelPromptCopy.title), findsNothing);
    expect(find.text(ModelPromptCopy.ready), findsOneWidget);
  });

  testWidgets('a Wi-Fi refusal says how to continue', (tester) async {
    final (_, ai) = await pump(tester);
    ai.downloadResult = const ModelStatus(
      ModelState.notInstalled,
      issue: ModelIssue.needsWifi,
    );
    await tester.tap(find.byKey(WatchesScreen.modelDownloadKey));
    await tester.pumpAndSettle();
    expect(find.text(ModelPromptCopy.needsWifi), findsOneWidget);
  });

  testWidgets('Not now closes it and it is not asked again this sign-in', (
    tester,
  ) async {
    final (_, ai) = await pump(tester);
    await tester.tap(find.byKey(WatchesScreen.modelLaterKey));
    await tester.pumpAndSettle();
    expect(find.text(ModelPromptCopy.title), findsNothing);
    expect(ai.downloadCalls, isEmpty);

    // Back on the list from another screen: no second question.
    await tester.tap(find.byKey(WatchesScreen.askKey));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text(ModelPromptCopy.title), findsNothing);
  });

  testWidgets('a ready model is never asked about', (tester) async {
    await pump(tester, status: const ModelStatus(ModelState.ready));
    expect(find.text(ModelPromptCopy.title), findsNothing);
  });

  testWidgets('a phone that cannot run the model is never asked', (
    tester,
  ) async {
    await pump(tester, status: const ModelStatus(ModelState.unsupported));
    expect(find.byType(AlertDialog), findsNothing);
  });
}
