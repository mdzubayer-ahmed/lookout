import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/ui/core/theme/app_theme.dart';
import 'package:lookout/ui/new_watch/view_models/new_watch_view_model.dart';
import 'package:lookout/ui/new_watch/widgets/new_watch_screen.dart';

// BUG: B27 - _EditFields._parse (lib/ui/new_watch/widgets/new_watch_screen.dart:476)
// turns every "," into ".", so a thousands separator becomes a decimal point:
// "1,299" is saved as 1.299 and "1,299.99" is rejected.
void main() {
  Future<NewWatchState Function()> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [aiRepositoryProvider.overrideWithValue(FakeAiRepository())],
        child: MaterialApp(theme: AppTheme.light, home: const NewWatchScreen()),
      ),
    );
    final c = ProviderScope.containerOf(
      tester.element(find.byType(NewWatchScreen)),
    );
    await tester.enterText(
      find.byKey(NewWatchScreen.requestKey),
      'laptop under \$150',
    );
    await tester.enterText(
      find.byKey(NewWatchScreen.linkKey),
      'https://x.ca/acer-laptop',
    );
    await tester.pump();
    await tester.tap(find.byKey(NewWatchScreen.createKey));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(NewWatchScreen.editKey));
    await tester.tap(find.byKey(NewWatchScreen.editKey));
    await tester.pumpAndSettle();
    return () => c.read(newWatchViewModelProvider((boardId: null, link: null)));
  }

  Finder target() => find.descendant(
    of: find.byKey(NewWatchScreen.cardKey),
    matching: find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Target value',
      description: 'target field',
    ),
  );

  testWidgets('B27 typing "1,299" in the target gives 1299, not 1.299', (
    tester,
  ) async {
    final read = await open(tester);
    expect(read().card.threshold, 150);
    await tester.enterText(target(), '1,299');
    await tester.pump();
    expect(read().card.threshold, 1299);
  });

  testWidgets('B27 typing "1,299.99" in the target gives 1299.99', (
    tester,
  ) async {
    final read = await open(tester);
    await tester.enterText(target(), '1,299.99');
    await tester.pump();
    expect(read().card.threshold, 1299.99);
  });
}
