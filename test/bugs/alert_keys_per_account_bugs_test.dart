// BUG: B78. Last-alert keys (Repeat alert after and the board target-day
// dedupe key) live in phone-wide settings with no account in the key, and
// nothing clears them when the account changes. A second account on the same
// phone inherits the first account's keys, so its own legitimate alert is
// Suppressed (board shared by both accounts; fake build, where every account
// gets the same sample watch ids).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/sample_data.dart';
import 'package:lookout/domain/alert_policy.dart';
import 'package:lookout/domain/board_alert_policy.dart';
import 'package:lookout/domain/models/alert_notice.dart';

final _noon = DateTime.utc(2030, 1, 1, 15);

void main() {
  late FakeAuthRepository auth;
  late FakeNotificationRepository notifications;
  late ProviderContainer container;

  setUp(() {
    auth = FakeAuthRepository(
      accounts: {'bo@mun.ca': 'secret1'},
      signedInEmail: 'ana@mun.ca',
    );
    notifications = FakeNotificationRepository();
    container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(auth),
        // One phone: the same settings store for every account (main.dart).
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
        notificationRepositoryProvider.overrideWithValue(notifications),
        clockProvider.overrideWithValue(() => _noon),
      ],
    );
    addTearDown(container.dispose);
    // Like LookoutApp, which watches the auth state for the whole session.
    final sub = container.listen(authStateProvider, (_, _) {});
    addTearDown(sub.close);
  });

  Future<void> switchToBo() async {
    await auth.signOut();
    await auth.signIn('bo@mun.ca', 'secret1');
    await pumpEventQueue();
  }

  test(
    'B78 shared board: Bo gets the target-day alert Ana already got',
    () async {
      final AlertNotice notice = AlertPolicy.boardAlert(
        BoardAlert(
          boardId: 'b1',
          targetId: 't1',
          day: DateTime.utc(2030, 1, 1),
          reason: 'Lowest in 60 days',
          seenBy: 2,
        ),
        'Textbooks',
      );
      final ana = container.read(alertCenterProvider);
      expect(await ana.deliver(notice), isA<Delivered>());

      await switchToBo();
      final bo = container.read(alertCenterProvider);
      expect(bo.ownerUid, isNot(ana.ownerUid));
      // Bo never saw this alert on any phone.
      expect(await bo.alreadyAlerted(notice.dedupeKey!), isFalse);
      expect(await bo.deliver(notice), isA<Delivered>());
    },
  );

  test('B78 fake build: Bo\'s sample watch alert after Ana\'s', () async {
    const notice = AlertNotice(
      kind: NoticeKind.watchAlert,
      title: 'Sony WH-1000XM5: \$129.99',
      body: 'Below your target',
      route: '/watches/${SampleData.sonyId}',
      repeatKey: 'watch:${SampleData.sonyId}',
    );
    expect(
      await container.read(alertCenterProvider).deliver(notice),
      isA<Delivered>(),
    );
    await switchToBo();
    expect(
      await container.read(alertCenterProvider).deliver(notice),
      isA<Delivered>(),
    );
  });

  test('B78 same account keeps its repeat window across sign-out/in', () async {
    const notice = AlertNotice(
      kind: NoticeKind.watchAlert,
      title: 'Sony',
      body: 'Below your target',
      route: '/watches/${SampleData.sonyId}',
      repeatKey: 'watch:${SampleData.sonyId}',
    );
    expect(
      await container.read(alertCenterProvider).deliver(notice),
      isA<Delivered>(),
    );
    await switchToBo();
    await auth.signOut();
    await auth.signIn('ana@mun.ca', '');
    await pumpEventQueue();
    expect(
      await container.read(alertCenterProvider).deliver(notice),
      isA<Suppressed>(),
    );
  });
}
