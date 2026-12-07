import 'package:lookout/domain/models/alert_settings.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lookout/data/services/firebase_bootstrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/alert_center.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/services/app_config.dart';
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

  group('background container', () {
    final firebase = const AppConfig(backend: Backend.firebase);

    test('the fake backend keeps mirroring the signed-in fake user', () async {
      final container = await buildBackgroundContainer(
        config: const AppConfig(),
        makeNotifications: (_) async => FakeNotificationRepository(),
        makeSettings: FakeSettingsRepository.new,
      );
      addTearDown(container.dispose);
      expect(
        container.read(authRepositoryProvider).currentUser?.email,
        'ana@mun.ca',
      );
    });

    test('a signed-out Firebase run is skipped and builds no check-run repositories', () async {
      var started = false;
      final ok = await runDailyTask(
        () => buildBackgroundContainer(
          config: firebase,
          session: (_) async => (auth: FakeAuthRepository(), firebase: null),
          cancelHeldNotices: () async {},
          makeNotifications: (_) async {
            started = true;
            return FakeNotificationRepository();
          },
        ),
      );
      expect(ok, isTrue);
      expect(started, isFalse, reason: 'nothing is started when signed out');
      await expectLater(
        buildBackgroundContainer(
          config: firebase,
          session: (_) async => (auth: FakeAuthRepository(), firebase: null),
          cancelHeldNotices: () async {},
        ),
        throwsA(isA<BackgroundSignedOut>()),
      );
    });

    test(
      'a signed-out run cancels held notices, even if that throws',
      () async {
        var cancels = 0;
        for (final fail in [false, true]) {
          await expectLater(
            buildBackgroundContainer(
              config: firebase,
              session: (_) async =>
                  (auth: FakeAuthRepository(), firebase: null),
              cancelHeldNotices: () async {
                cancels++;
                if (fail) throw StateError('plugin down');
              },
            ),
            throwsA(isA<BackgroundSignedOut>()),
          );
        }
        expect(cancels, 2);
      },
    );

    test(
      'a built container delivers while signed in, not after sign-out',
      () async {
        final auth = FakeAuthRepository(signedInEmail: 'bo@mun.ca');
        final notes = FakeNotificationRepository();
        final container = await buildBackgroundContainer(
          config: const AppConfig(),
          session: (_) async => (auth: auth, firebase: null),
          makeNotifications: (_) async => notes,
          // No quiet hours: the default 22:00-08:00 window made this test
          // fail whenever the suite ran at night (wall clock).
          makeSettings: () => FakeSettingsRepository(
            settings: const AlertSettings(
              quietStartMinute: 0,
              quietEndMinute: 0,
            ),
          ),
        );
        addTearDown(container.dispose);
        const notice = AlertNotice(
          kind: NoticeKind.watchAlert,
          title: 'Jazz night: \$79',
          body: 'Below your target',
          route: '/watches/w1',
        );
        final center = container.read(alertCenterProvider);
        expect(await center.deliver(notice), isA<Delivered>());
        expect(notes.shown, hasLength(1));

        await auth.signOut();
        expect(
          await center.deliver(
            const AlertNotice(
              kind: NoticeKind.watchAlert,
              title: 'Other',
              body: 'Below your target',
              route: '/watches/w2',
            ),
          ),
          isA<Suppressed>(),
        );
        expect(notes.shown, hasLength(1));
      },
    );

    test('a signed-in Firebase run builds a container on that user', () async {
      final auth = FakeAuthRepository(signedInEmail: 'bo@mun.ca');
      final AuthRepository chosen = auth;
      final container = await buildBackgroundContainer(
        config: const AppConfig(),
        session: (_) async => (auth: chosen, firebase: null),
        makeNotifications: (_) async => FakeNotificationRepository(),
        makeSettings: FakeSettingsRepository.new,
      );
      addTearDown(container.dispose);
      expect(container.read(currentUidProvider), isNotNull);
    });
  });

  test('a Firebase run never terminates the shared Firestore', () async {
    final firestore = _CountingFirestore();
    final ok = await runDailyTask(
      () async => ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            const AppConfig(backend: Backend.firebase),
          ),
          firebaseHandlesProvider.overrideWithValue(_Handles(firestore)),
          authRepositoryProvider.overrideWithValue(
            FakeAuthRepository(signedInEmail: 'ana@mun.ca'),
          ),
          notificationRepositoryProvider.overrideWithValue(
            FakeNotificationRepository(),
          ),
          boardDailyRunProvider.overrideWithValue((_) async {}),
        ],
      ),
    );
    expect(ok, isTrue);
    expect(firestore.terminated, 0);
  });
}

class _CountingFirestore implements FirebaseFirestore {
  int terminated = 0;

  @override
  Future<void> terminate() async => terminated++;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Handles implements FirebaseHandles {
  _Handles(this.counting);

  final _CountingFirestore counting;

  @override
  FirebaseFirestore get firestore => counting;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
