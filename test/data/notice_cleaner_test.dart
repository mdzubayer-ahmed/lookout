import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_auth_repository.dart';
import 'package:lookout/data/repositories/fake_notification_repository.dart';
import 'package:lookout/data/repositories/notice_cleaner.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/services/notice_cancel_flag.dart';
import 'package:lookout/domain/models/alert_notice.dart';
import 'package:lookout/domain/models/auth_user.dart';

class _MemoryFlag implements NoticeCancelFlag {
  bool value = false;
  @override
  Future<bool> isSet() async => value;
  @override
  Future<void> set() async => value = true;
  @override
  Future<void> clear() async => value = false;
}

class _FailingOnce extends FakeNotificationRepository {
  bool fail = true;
  @override
  Future<void> cancelAll() async {
    if (fail) throw StateError('plugin down');
    return super.cancelAll();
  }
}

const _notice = AlertNotice(
  kind: NoticeKind.watchAlert,
  title: 'Jazz night: \$79',
  body: 'Below your target',
  route: '/watches/w1',
);

void main() {
  test('auth going to null without signOut() clears held notices', () async {
    final notifications = FakeNotificationRepository();
    final auth = FakeAuthRepository(signedInEmail: 'ana@mun.ca');
    final flag = _MemoryFlag();
    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(notifications),
        authRepositoryProvider.overrideWithValue(auth),
        noticeCancelFlagProvider.overrideWithValue(flag),
      ],
    );
    addTearDown(container.dispose);
    container.listen(noticeCleanupProvider, (_, _) {});
    await pumpEventQueue();
    await notifications.scheduleAt(_notice, DateTime.utc(2030));
    expect(notifications.scheduled, hasLength(1));

    // A revoked session: the stream emits null, Settings is not involved.
    await auth.signOut();
    await pumpEventQueue();
    expect(notifications.scheduled, isEmpty);
    expect(flag.value, isFalse);
  });

  test('a failed cancel leaves the flag; retryPending finishes it', () async {
    final notifications = _FailingOnce();
    final flag = _MemoryFlag();
    final cleaner = NoticeCleaner(notifications, flag: flag);
    await notifications.scheduleAt(_notice, DateTime.utc(2030));

    await cleaner.cancel();
    expect(flag.value, isTrue);
    expect(notifications.scheduled, hasLength(1));

    notifications.fail = false;
    await cleaner.retryPending();
    expect(notifications.scheduled, isEmpty);
    expect(flag.value, isFalse);
  });

  test('retryPending does nothing when no cancel is owed', () async {
    final notifications = FakeNotificationRepository();
    await notifications.scheduleAt(_notice, DateTime.utc(2030));
    await NoticeCleaner(notifications, flag: _MemoryFlag()).retryPending();
    expect(notifications.scheduled, hasLength(1));
  });

  test('signed out at start cancels once', () async {
    final notifications = FakeNotificationRepository();
    await notifications.scheduleAt(_notice, DateTime.utc(2030));
    final container = ProviderContainer(
      overrides: [
        notificationRepositoryProvider.overrideWithValue(notifications),
        authRepositoryProvider.overrideWithValue(FakeAuthRepository()),
        noticeCancelFlagProvider.overrideWithValue(_MemoryFlag()),
      ],
    );
    addTearDown(container.dispose);
    container.listen(noticeCleanupProvider, (_, _) {});
    await pumpEventQueue();
    expect(notifications.scheduled, isEmpty);
  });

  test(
    'switching accounts (uid A -> uid B) clears the first user\'s notices',
    () async {
      final notifications = FakeNotificationRepository();
      final users = StreamController<AuthUser?>();
      addTearDown(users.close);
      final container = ProviderContainer(
        overrides: [
          notificationRepositoryProvider.overrideWithValue(notifications),
          authStateProvider.overrideWith((ref) => users.stream),
          noticeCancelFlagProvider.overrideWithValue(_MemoryFlag()),
        ],
      );
      addTearDown(container.dispose);
      container.listen(noticeCleanupProvider, (_, _) {});
      users.add(const AuthUser(uid: 'a', email: 'a@mun.ca'));
      await pumpEventQueue();
      await notifications.scheduleAt(_notice, DateTime.utc(2030));
      users.add(const AuthUser(uid: 'b', email: 'b@mun.ca'));
      await pumpEventQueue();
      expect(notifications.scheduled, isEmpty);
    },
  );
}
