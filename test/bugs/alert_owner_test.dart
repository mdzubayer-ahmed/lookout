// B77: a notice must not be shown or held for an account that is no longer
// signed in (foreground sign-out, background run, account switch).
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/alert_settings.dart';

/// Holds `enabled()` open, like a delivery still in flight.
class _GatedNotifications extends FakeNotificationRepository {
  final gate = Completer<void>();
  @override
  Future<bool> enabled() async {
    await gate.future;
    return super.enabled();
  }
}

const _notice = AlertNotice(
  kind: NoticeKind.watchAlert,
  title: 'Jazz night: \$79',
  body: 'Below your target',
  route: '/watches/w1',
  repeatKey: 'watch:w1',
);

final _noon = DateTime.utc(2030, 1, 1, 15);

void main() {
  late FakeAuthRepository auth;
  late _GatedNotifications notifications;
  late FakeSettingsRepository settings;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuthRepository(
      accounts: {'bo@mun.ca': 'secret1'},
      signedInEmail: 'ana@mun.ca',
    );
    notifications = _GatedNotifications();
    settings = FakeSettingsRepository();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        settingsRepositoryProvider.overrideWithValue(settings),
        notificationRepositoryProvider.overrideWithValue(notifications),
        clockProvider.overrideWithValue(() => _noon),
      ],
    );
    addTearDown(container.dispose);
  });

  test(
    'foreground: sign-out while a delivery is in flight shows nothing',
    () async {
      final center = container.read(alertCenterProvider);
      final result = center.deliver(_notice);
      await pumpEventQueue();
      await auth.signOut();
      notifications.gate.complete();
      expect(await result, isA<Suppressed>());
      expect(notifications.shown, isEmpty);
      expect(notifications.scheduled, isEmpty);
      expect(settings.alerts, isEmpty, reason: 'not marked alerted');
    },
  );

  test('background: auth turning null mid-run suppresses delivery', () async {
    // The background container reads the auth the run started with.
    final center = container.read(alertCenterProvider);
    final first = center.deliver(_notice);
    await pumpEventQueue();
    await auth.signOut();
    notifications.gate.complete();
    expect(await first, isA<Suppressed>());
    // Later notices in the same run are suppressed too.
    expect(
      await center.deliver(
        const AlertNotice(
          kind: NoticeKind.watchAlert,
          title: 'Other',
          body: 'Below your target',
          route: '/watches/w2',
          repeatKey: 'watch:w2',
        ),
      ),
      isA<Suppressed>(),
    );
    expect(notifications.shown, isEmpty);
    expect(notifications.scheduled, isEmpty);
  });

  test('account switch A -> B mid-delivery never shows A notice', () async {
    final center = container.read(alertCenterProvider);
    final result = center.deliver(_notice);
    await pumpEventQueue();
    await auth.signOut();
    await auth.signIn('bo@mun.ca', 'secret1');
    notifications.gate.complete();
    expect(await result, isA<Suppressed>());
    expect(notifications.shown, isEmpty);
    expect(notifications.scheduled, isEmpty);
    expect(settings.alerts, isEmpty);
  });

  test('signed in the whole time: Delivered', () async {
    notifications.gate.complete();
    final center = container.read(alertCenterProvider);
    expect(await center.deliver(_notice), isA<Delivered>());
    expect(notifications.shown, hasLength(1));
    expect(settings.alerts.keys, contains('u.fake-uid-2.watch:w1'));
  });

  test('signed in the whole time: quiet hours still Deferred', () async {
    notifications.gate.complete();
    final quiet = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        settingsRepositoryProvider.overrideWithValue(
          FakeSettingsRepository(
            settings: const AlertSettings(
              quietStartMinute: 0,
              quietEndMinute: 1439,
            ),
          ),
        ),
        notificationRepositoryProvider.overrideWithValue(notifications),
        clockProvider.overrideWithValue(() => _noon),
      ],
    );
    addTearDown(quiet.dispose);
    final result = await quiet.read(alertCenterProvider).deliver(_notice);
    expect(result, isA<Deferred>());
    expect(notifications.scheduled, hasLength(1));
  });
}
