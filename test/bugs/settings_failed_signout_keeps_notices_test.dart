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

// B75. SettingsViewModel.signOut used to cancel all notices (shown and held)
// before signing out, so a failed sign-out lost the alert held for the end of
// quiet hours (and the repeat window then blocked a new one). It now signs out
// first and cancels only after success.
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
    expect(notices.scheduled, hasLength(1));
  });
}
