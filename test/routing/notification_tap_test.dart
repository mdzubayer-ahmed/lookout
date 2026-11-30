import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';

import '../helpers/watch_fakes.dart';

void main() {
  Future<FakeNotificationRepository> pump(
    WidgetTester tester, {
    String? launch,
  }) async {
    final notes = FakeNotificationRepository()..launch = launch;
    final fakes = WatchFakes();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...fakes.overrides,
          notificationRepositoryProvider.overrideWithValue(notes),
        ],
        child: const LookoutApp(),
      ),
    );
    await tester.pumpAndSettle();
    return notes;
  }

  testWidgets('a tap while the app runs opens the watch', (tester) async {
    final notes = await pump(tester);
    notes.tap('/watches/sony');
    await tester.pumpAndSettle();
    expect(find.text('Check now'), findsOneWidget);
  });

  testWidgets('a notification that started the app opens the watch', (
    tester,
  ) async {
    await pump(tester, launch: '/watches/sony');
    expect(find.text('Check now'), findsOneWidget);
  });

  testWidgets('a bad payload opens Watches', (tester) async {
    final notes = await pump(tester);
    notes.tap('/settings');
    await tester.pumpAndSettle();
    expect(find.text('Check now'), findsNothing);
    expect(find.text('Watches'), findsWidgets);
  });
}
