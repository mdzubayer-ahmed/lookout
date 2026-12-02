import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/ui/core/common_copy.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

// BUG: B75. SettingsViewModel.signOut (settings_view_model.dart:176) runs
// NoticeCleaner.cancel() (cancelAll: shown AND held/scheduled notices) before
// it tries to sign out. When sign-out then fails, the user stays signed in
// ("No connection. Try again.") but the alert held for the end of quiet hours
// is gone. AlertCenter already called markAlerted for it, so the repeat window
// (default 3 days) also suppresses a new alert: the user never hears about it.
void main() {
  test('a failed sign-out keeps the held quiet-hours notice', () async {
    final notices = FakeNotificationRepository();
    await notices.scheduleAt(
      const AlertNotice(
        kind: NoticeKind.watchAlert,
        title: 'Sony WH-1000XM5',
        body: r'$279.99, lowest in 60 days',
        route: '/watches/w1',
      ),
      DateTime.utc(2026, 12, 3, 11, 30),
    );
    final auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca');
    final container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
        aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
        notificationRepositoryProvider.overrideWithValue(notices),
        authRepositoryProvider.overrideWithValue(auth),
      ],
    );
    addTearDown(container.dispose);
    container.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();

    auth.offline = true;
    final error = await container
        .read(settingsViewModelProvider.notifier)
        .signOut();

    expect(error, CommonCopy.noConnection);
    expect(auth.currentUser, isNotNull); // still signed in
    expect(
      notices.scheduled,
      hasLength(1),
    ); // fails: 0, the notice was cancelled
  });
}
