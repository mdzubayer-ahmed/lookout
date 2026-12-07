import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/ui/core/watch_presentation.dart';
import 'package:lookout/ui/watches/widgets/watch_card.dart';
import 'package:lookout/ui/watches/widgets/watches_screen.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  Finder appBarTitle(String title) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(title));

  Future<(WatchFakes, ProviderContainer)> pumpApp(
    WidgetTester tester, {
    WatchFakes? fakes,
  }) async {
    final f = fakes ?? WatchFakes();
    await tester.pumpWidget(
      ProviderScope(overrides: f.overrides, child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    return (
      f,
      ProviderScope.containerOf(tester.element(find.byType(LookoutApp))),
    );
  }

  testWidgets('shows the chips, the four wireframe cards and + Ask', (
    tester,
  ) async {
    await pumpApp(tester);

    expect(appBarTitle('Watches'), findsOneWidget);
    for (final chip in ['All', 'Deals', 'Needs attention']) {
      expect(find.widgetWithText(FilterChip, chip), findsOneWidget);
    }
    expect(find.byType(WatchCard), findsNWidgets(4));
    expect(find.text('Sony WH-1000XM5'), findsOneWidget);
    expect(find.text(r'$129.99 · Good deal'), findsOneWidget);
    expect(find.text(r'From $79 · On sale'), findsOneWidget);
    expect(find.text('No change · 6 h ago'), findsOneWidget);
    expect(find.text('Needs attention'), findsWidgets);
    expect(find.text(WatchCopy.ask), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        r'Sony WH-1000XM5, $129.99, Good deal. Opens details.',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Filter: Deals'), findsOneWidget);
  });

  testWidgets('Needs attention chip filters to Winter tires', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Needs attention'));
    await tester.pumpAndSettle();
    expect(find.byType(WatchCard), findsOneWidget);
    expect(find.text('Winter tires 205/55R16'), findsOneWidget);
  });

  testWidgets('Deals shows Sony only', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Deals'));
    await tester.pumpAndSettle();
    expect(find.byType(WatchCard), findsOneWidget);
    expect(find.text('Sony WH-1000XM5'), findsOneWidget);
  });

  testWidgets('no watches shows the SPEC empty text', (tester) async {
    await pumpApp(tester, fakes: WatchFakes(seeded: false));
    expect(find.text(WatchCopy.emptyAll), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'Deals'));
    await tester.pumpAndSettle();
    expect(find.text(WatchCopy.emptyDeals), findsOneWidget);
  });

  testWidgets('+ Ask opens the Ask Lookout chat', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(WatchesScreen.askKey));
    await tester.pumpAndSettle();
    expect(appBarTitle('Ask Lookout'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('tapping a card opens its details', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Sony WH-1000XM5'));
    await tester.pumpAndSettle();
    expect(appBarTitle('Sony WH-1000XM5'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text(r'$129.99'), findsOneWidget);
  });

  testWidgets('no overflow at 1.3x text scale', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpApp(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(WatchCard), findsWidgets);
  });
}
