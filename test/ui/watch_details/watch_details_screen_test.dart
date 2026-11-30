import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/routing/router.dart';
import 'package:lookout/routing/routes.dart';
import 'package:lookout/ui/core/watch_presentation.dart';
import 'package:lookout/ui/watch_details/widgets/edit_watch_sheet.dart';
import 'package:lookout/ui/watch_details/widgets/watch_details_screen.dart';
import 'package:lookout/ui/watches/widgets/watch_card.dart';

import '../../helpers/watch_fakes.dart';

void main() {
  Finder appBarTitle(String title) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(title));

  Future<WatchFakes> pumpAt(WidgetTester tester, String id) async {
    final fakes = WatchFakes();
    await tester.pumpWidget(
      ProviderScope(overrides: fakes.overrides, child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LookoutApp)),
    );
    container.read(routerProvider).push(Routes.watch(id));
    await tester.pumpAndSettle();
    return fakes;
  }

  testWidgets('Sony shows price, chip, chart and SPEC lines', (tester) async {
    await pumpAt(tester, SampleData.sonyId);

    expect(appBarTitle('Sony WH-1000XM5'), findsOneWidget);
    expect(find.text(r'$129.99'), findsOneWidget);
    expect(find.text(WatchCopy.goodDeal), findsOneWidget);
    expect(find.bySemanticsLabel('Status: Good deal'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        r'Price history, 46 checks. Now $129.99, median $169, target $150.',
      ),
      findsOneWidget,
    );
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final lines = chart.data.extraLinesData.horizontalLines;
    expect(lines.map((l) => l.label.labelResolver(l)), [
      r'median $169',
      r'target $150',
    ]);
    expect(
      find.text(
        'Why: lowest price in 41 days and 23% below the 60-day median.',
      ),
      findsOneWidget,
    );
    expect(find.text('Last check: today 8:12 a.m.'), findsOneWidget);
    expect(find.text('Source: product data · 46 checks'), findsOneWidget);
    expect(find.text(WatchCopy.checkNow), findsOneWidget);
  });

  testWidgets('Pause toggles to Resume and back', (tester) async {
    await pumpAt(tester, SampleData.sonyId);
    expect(find.text(WatchCopy.pause), findsOneWidget);

    await tester.tap(find.byKey(WatchDetailsScreen.pauseKey));
    await tester.pumpAndSettle();
    expect(find.text(WatchCopy.resume), findsOneWidget);
    expect(find.text(WatchCopy.paused), findsOneWidget);

    await tester.tap(find.byKey(WatchDetailsScreen.pauseKey));
    await tester.pumpAndSettle();
    expect(find.text(WatchCopy.pause), findsOneWidget);
  });

  testWidgets('Winter tires shows the needs-attention banner', (tester) async {
    await pumpAt(tester, SampleData.tiresId);
    expect(find.text(WatchCopy.needsAttentionBanner), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, WatchCopy.confirmValue));
    await tester.pumpAndSettle();
    expect(appBarTitle('Confirm value'), findsOneWidget);
    expect(find.text('Is this the price you mean?'), findsOneWidget);
    expect(find.text(r'$129.99'), findsOneWidget);
  });

  testWidgets('an unknown id says the watch no longer exists', (tester) async {
    await pumpAt(tester, 'gone');
    expect(find.text(WatchCopy.notFound), findsOneWidget);
    await tester.tap(find.text(WatchCopy.backToWatches));
    await tester.pumpAndSettle();
    expect(appBarTitle('Watches'), findsOneWidget);
  });

  testWidgets('Edit sheet saves a new title', (tester) async {
    await pumpAt(tester, SampleData.sonyId);
    await tester.tap(find.byKey(WatchDetailsScreen.editKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(EditWatchSheet.titleKey), 'Headphones');
    await tester.tap(find.byKey(EditWatchSheet.saveKey));
    await tester.pumpAndSettle();
    expect(appBarTitle('Headphones'), findsOneWidget);
  });

  testWidgets('Delete watch confirms, then returns to Watches', (tester) async {
    final fakes = await pumpAt(tester, SampleData.sonyId);
    await tester.tap(find.byKey(WatchDetailsScreen.editKey));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(EditWatchSheet.deleteKey));
    await tester.tap(find.byKey(EditWatchSheet.deleteKey));
    await tester.pumpAndSettle();
    expect(find.text(WatchCopy.deleteConfirm), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(appBarTitle('Watches'), findsOneWidget);
    expect(find.byType(WatchCard), findsNWidgets(3));
    expect(
      fakes.checks.all.where((c) => c.watchId == SampleData.sonyId),
      isEmpty,
    );
  });

  testWidgets('no overflow at 1.3x text scale', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpAt(tester, SampleData.sonyId);
    expect(tester.takeException(), isNull);
  });
}
