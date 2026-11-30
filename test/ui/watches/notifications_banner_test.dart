import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/ui/watches/widgets/watches_screen.dart';

import '../../helpers/check_fakes.dart';

void main() {
  Future<CheckFakes> pump(WidgetTester tester, {required bool enabled}) async {
    final fakes = CheckFakes();
    fakes.notifications.isEnabled = enabled;
    await tester.pumpWidget(
      ProviderScope(overrides: fakes.overrides, child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    return fakes;
  }

  testWidgets('banner shows only while notifications are denied', (
    tester,
  ) async {
    await pump(tester, enabled: true);
    expect(find.byKey(WatchesScreen.notificationsBannerKey), findsNothing);
  });

  testWidgets('Turn on asks again and hides the banner when granted', (
    tester,
  ) async {
    final fakes = await pump(tester, enabled: false);
    expect(
      find.text('Notifications are off, so Lookout cannot alert you.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(fakes.notifications.permissionRequests, 1);
    expect(find.byKey(WatchesScreen.notificationsBannerKey), findsNothing);
  });

  testWidgets('Turn on denied keeps the banner', (tester) async {
    final fakes = CheckFakes();
    fakes.notifications
      ..isEnabled = false
      ..grantsOnAsk = false;
    await tester.pumpWidget(
      ProviderScope(overrides: fakes.overrides, child: const LookoutApp()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.byKey(WatchesScreen.notificationsBannerKey), findsOneWidget);
    // Android will not ask again: the app's notification settings open.
    expect(fakes.notifications.settingsOpened, 1);
  });

  testWidgets('Turn on granted does not open settings', (tester) async {
    final fakes = await pump(tester, enabled: false);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(fakes.notifications.settingsOpened, 0);
  });
}
