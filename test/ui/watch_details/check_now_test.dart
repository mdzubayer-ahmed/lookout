import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/models/source_read.dart';
import 'package:lookout/ui/watch_details/widgets/watch_details_screen.dart';

import '../../helpers/check_fakes.dart';

void main() {
  const id = SampleData.sonyId;

  Future<(CheckFakes, ProviderContainer)> open(WidgetTester tester) async {
    final fakes = CheckFakes();
    await tester.pumpWidget(
      ProviderScope(overrides: fakes.overrides, child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(LookoutApp)),
    );
    await tester.tap(find.text('Sony WH-1000XM5'));
    await tester.pumpAndSettle();
    return (fakes, container);
  }

  testWidgets('Check now saves a check even when checked an hour ago', (
    tester,
  ) async {
    final (fakes, _) = await open(tester);
    final before = fakes.checks.all.length;
    fakes.source.reads[id] = const ValueRead(value: 119.5);
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pumpAndSettle();
    expect(fakes.checks.all.length, before + 1);
    expect(find.text(r'$119.50'), findsWidgets);
  });

  testWidgets('shows a spinner and disables the button while checking', (
    tester,
  ) async {
    final (fakes, _) = await open(tester);
    final gate = fakes.source.gate = Completer<void>();
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.byKey(WatchDetailsScreen.checkNowKey),
    );
    expect(button.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Check now'), findsOneWidget);
  });

  testWidgets('a failed check says why in a snackbar', (tester) async {
    final (fakes, _) = await open(tester);
    fakes.source.reads[id] = const ValueLost(SourceFailure.timeout);
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pumpAndSettle();
    expect(find.text('Check failed: the page took too long'), findsOneWidget);
  });

  testWidgets('a lost value says Check failed with the reason', (tester) async {
    final (fakes, _) = await open(tester);
    fakes.source.reads[id] = const ValueLost(SourceFailure.locatorMissed);
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pumpAndSettle();
    expect(
      find.text('Check failed: the value is no longer on the page'),
      findsOneWidget,
    );
  });

  testWidgets('the spinner is labelled Checking', (tester) async {
    final (fakes, _) = await open(tester);
    fakes.source.gate = Completer<void>();
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pump();
    final p = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(p.semanticsLabel, 'Checking');
    fakes.source.gate!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('a second Check now within a minute does nothing', (
    tester,
  ) async {
    final (fakes, _) = await open(tester);
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pumpAndSettle();
    final after = fakes.checks.all.length;
    await tester.tap(find.byKey(WatchDetailsScreen.checkNowKey));
    await tester.pumpAndSettle();
    expect(fakes.checks.all.length, after);
  });

  testWidgets('Check now is disabled while the watch is paused', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(WatchDetailsScreen.pauseKey));
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(
      find.byKey(WatchDetailsScreen.checkNowKey),
    );
    expect(button.onPressed, isNull);
  });
}
