import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/services/background_dispatcher.dart';

void main() {
  test('a run checks the watches and always returns true', () async {
    final notes = FakeNotificationRepository();
    late ProviderContainer container;
    final ok = await runDailyTask(() async {
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
          notificationRepositoryProvider.overrideWithValue(notes),
        ],
      );
      return container;
    });
    expect(ok, isTrue);
    expect(
      () => container.read(clockProvider),
      throwsA(anything),
      reason: 'the run disposes its container',
    );
  });

  test('the boards run after the watches with the run start time', () async {
    final starts = <DateTime>[];
    final at = DateTime.utc(2026, 11, 29, 15);
    await runDailyTask(
      () async => ProviderContainer(
        overrides: [
          clockProvider.overrideWithValue(() => at),
          boardDailyRunProvider.overrideWithValue((started) async {
            starts.add(started);
          }),
        ],
      ),
    );
    expect(starts, [at]);
  });

  test('a container that cannot be built still returns true', () async {
    expect(
      await runDailyTask(() async => throw StateError('no prefs')),
      isTrue,
    );
  });
}
