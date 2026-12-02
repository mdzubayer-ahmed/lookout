import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/ui/settings/view_models/settings_view_model.dart';

class _ThrowingNotifications extends FakeNotificationRepository {
  @override
  Future<void> cancelAll() async => throw StateError('plugin down');
}

void main() {
  test('sign out succeeds even when cancelling notices throws', () async {
    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(
          _ThrowingNotifications(),
        ),
        authRepositoryProvider.overrideWithValue(
          FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(settingsViewModelProvider, (_, _) {});
    final error = await container
        .read(settingsViewModelProvider.notifier)
        .signOut();
    expect(error, isNull);
    expect(container.read(authRepositoryProvider).currentUser, isNull);
  });
}
