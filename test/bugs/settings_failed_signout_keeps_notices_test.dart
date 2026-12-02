import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/fake_settings_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/repositories/notice_cleaner.dart';
import 'package:lookout/data/services/notice_cancel_flag.dart';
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

  sharedFlagTests();
}

// B77 (low): the cancel is marked as owed before sign-out starts.
class _Flag implements NoticeCancelFlag {
  bool value = false;
  @override
  Future<bool> isSet() async => value;
  @override
  Future<void> set() async => value = true;
  @override
  Future<void> clear() async => value = false;
}

class _SignsOutThenThrowsAuth extends FakeAuthRepository {
  _SignsOutThenThrowsAuth() : super(signedInEmail: 'ana@mun.ca');
  @override
  Future<void> signOut() async {
    await super.signOut();
    throw const AuthFailure(AuthFailureKind.network);
  }
}

class _HangingSignOutAuth extends FakeAuthRepository {
  _HangingSignOutAuth() : super(signedInEmail: 'ana@mun.ca');
  @override
  Future<void> signOut() => Completer<void>().future; // the process dies here
}

ProviderContainer _settingsContainer(
  FakeNotificationRepository notices,
  FakeAuthRepository auth,
  _Flag flag,
) {
  final c = ProviderContainer(
    overrides: [
      settingsRepositoryProvider.overrideWithValue(FakeSettingsRepository()),
      aiRepositoryProvider.overrideWithValue(FakeAiRepository()),
      notificationRepositoryProvider.overrideWithValue(notices),
      authRepositoryProvider.overrideWithValue(auth),
      noticeCancelFlagProvider.overrideWithValue(flag),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void _held(FakeNotificationRepository notices) => notices.scheduleAt(
  const AlertNotice(
    kind: NoticeKind.watchAlert,
    title: 'Sony WH-1000XM5',
    body: r'$279.99, lowest in 60 days',
    route: '/watches/w1',
  ),
  DateTime.utc(2026, 12, 3, 11, 30),
);

void sharedFlagTests() {
  test('process death during sign-out: the next start cancels', () async {
    final notices = FakeNotificationRepository();
    _held(notices);
    final flag = _Flag();
    final c = _settingsContainer(notices, _HangingSignOutAuth(), flag);
    c.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();

    unawaited(c.read(settingsViewModelProvider.notifier).signOut());
    await pumpEventQueue();
    expect(flag.value, isTrue, reason: 'owed before sign-out resolves');
    expect(notices.scheduled, hasLength(1)); // process dies here

    await NoticeCleaner(notices, flag: flag).retryPending(); // next start
    expect(notices.scheduled, isEmpty);
    expect(flag.value, isFalse);
  });

  test('a failed sign-out clears the mark it set', () async {
    final notices = FakeNotificationRepository();
    _held(notices);
    final flag = _Flag();
    final auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca')
      ..offline = true;
    final c = _settingsContainer(notices, auth, flag);
    c.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();

    await c.read(settingsViewModelProvider.notifier).signOut();
    expect(flag.value, isFalse);
    await NoticeCleaner(notices, flag: flag).retryPending();
    expect(notices.scheduled, hasLength(1));
  });

  test('a cancel already owed stays owed after a failed sign-out', () async {
    final notices = FakeNotificationRepository();
    _held(notices);
    final flag = _Flag()..value = true;
    final auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca')
      ..offline = true;
    final c = _settingsContainer(notices, auth, flag);
    c.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();

    await c.read(settingsViewModelProvider.notifier).signOut();
    expect(flag.value, isTrue);
    await NoticeCleaner(notices, flag: flag).retryPending();
    expect(notices.scheduled, isEmpty);
    expect(flag.value, isFalse);
  });

  test(
    'a sign-out that threw after succeeding keeps the cancel owed',
    () async {
      final notices = FakeNotificationRepository();
      _held(notices);
      final flag = _Flag();
      final c = _settingsContainer(notices, _SignsOutThenThrowsAuth(), flag);
      c.listen(settingsViewModelProvider, (_, _) {});
      await pumpEventQueue();

      await c.read(settingsViewModelProvider.notifier).signOut();
      expect(
        flag.value,
        isTrue,
        reason: 'signed out: the cancel is still owed',
      );
      await NoticeCleaner(notices, flag: flag).retryPending();
      expect(notices.scheduled, isEmpty);
    },
  );

  test('an unreadable flag is treated as owed; undo keeps the mark', () async {
    final flag = _UnreadableFlag();
    final cleaner = NoticeCleaner(FakeNotificationRepository(), flag: flag);
    final undo = await cleaner.beginSignOut();
    expect(flag.value, isTrue);
    await undo();
    expect(flag.value, isTrue);
  });
}

class _UnreadableFlag extends _Flag {
  @override
  Future<bool> isSet() async => throw StateError('prefs down');
}
