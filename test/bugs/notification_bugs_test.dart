import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/alert_settings.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

void main() {
  // BUG: B59. A notice raised inside quiet hours is handed to
  // NotificationRepository.scheduleAt (alert_center.dart:85) and delivered by
  // Android at the end of quiet hours. Sign out
  // (settings_view_model.dart:172-179, auth_service.dart:57-70) wipes the
  // Firestore cache "so the next account on the phone cannot read the last
  // user's cached data" (docs/features/T14.md), but nothing cancels the
  // pending notifications: NotificationRepository/NotificationService have no
  // cancel at all. Repro: at 11 p.m. a watch alert "Jazz night: $79" is held
  // until 8 a.m.; the user signs out (or hands the phone to someone who
  // creates another account); at 8 a.m. the signed-out user's alert, with
  // its title and price, still appears.
  // Expected: signing out cancels held (scheduled) notices.
  test(
    'B59 sign out cancels notices held for the end of quiet hours',
    () async {
      final notifications = FakeNotificationRepository();
      final container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(
            FakeSettingsRepository(
              // Quiet all day except 23:59, so the notice is held in any zone.
              settings: const AlertSettings(
                quietStartMinute: 0,
                quietEndMinute: 23 * 60 + 59,
              ),
            ),
          ),
          notificationRepositoryProvider.overrideWithValue(notifications),
          aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
          clockProvider.overrideWithValue(() => DateTime(2026, 11, 29, 12)),
        ],
      );
      addTearDown(container.dispose);
      container.listen(settingsViewModelProvider, (_, _) {});

      final result = await container
          .read(alertCenterProvider)
          .deliver(
            const AlertNotice(
              kind: NoticeKind.watchAlert,
              title: 'Jazz night: \$79',
              body: 'Below your target of \$80',
              route: '/watches/w1',
              repeatKey: 'watch:w1',
            ),
          );
      expect(result, isA<Deferred>());
      expect(notifications.scheduled, hasLength(1));

      final error = await container
          .read(settingsViewModelProvider.notifier)
          .signOut();
      expect(error, isNull);
      expect(container.read(authRepositoryProvider).currentUser, isNull);
      expect(
        notifications.scheduled,
        isEmpty,
        reason: 'the signed-out user\'s held alert still fires at quiet end',
      );
    },
  );
}
