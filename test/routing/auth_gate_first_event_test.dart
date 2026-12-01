import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/app.dart';
import 'package:lookout/data/repositories/auth_repository.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/data/services/app_config.dart';
import 'package:lookout/data/services/firebase_bootstrap.dart';
import 'package:lookout/domain/models/auth_user.dart';
import 'package:lookout/ui/sign_in/widgets/sign_in_screen.dart';

import '../data/firestore/repository_contract.dart';

class _Auth implements AuthRepository {
  final controller = StreamController<AuthUser?>.broadcast();
  AuthUser? user;

  void emit(AuthUser? u) {
    user = u;
    controller.add(u);
  }

  @override
  Stream<AuthUser?> authStateChanges() => controller.stream;

  @override
  AuthUser? get currentUser => user;

  @override
  Future<AuthUser> signIn(String e, String p) => throw UnimplementedError();

  @override
  Future<AuthUser> createAccount(String e, String p) =>
      throw UnimplementedError();

  @override
  Future<void> sendPasswordReset(String e) async {}

  @override
  Future<void> signOut() async => emit(null);
}

void main() {
  testWidgets('no Sign in flash before the first auth event', (tester) async {
    final auth = _Auth();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const LookoutApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(LookoutApp.splashKey), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);

    auth.emit(const AuthUser(uid: 'u1', email: 'a@mun.ca'));
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsNothing);
    expect(find.byKey(LookoutApp.splashKey), findsNothing);
  });

  test('user B never sees user A data (providers keyed on uid)', () async {
    final firestore = FakeFirebaseFirestore();
    final auth = _Auth()..user = const AuthUser(uid: 'A', email: 'a@mun.ca');
    final container = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(backend: Backend.firebase),
        ),
        firebaseHandlesProvider.overrideWithValue(_Handles(firestore)),
        authRepositoryProvider.overrideWithValue(auth),
      ],
    );
    addTearDown(container.dispose);
    container.listen(authStateProvider, (_, _) {});
    auth.emit(auth.user);
    await pumpEventQueue();

    await container.read(watchRepositoryProvider).create(draft, candidate);
    await container.read(boardRepositoryProvider).createBoard('Mine', 'Ana');
    expect(
      await container.read(watchRepositoryProvider).watchAll().first,
      hasLength(1),
    );

    auth.emit(const AuthUser(uid: 'B', email: 'b@mun.ca'));
    await pumpEventQueue();
    expect(
      await container.read(watchRepositoryProvider).watchAll().first,
      isEmpty,
    );
    expect(
      await container.read(boardRepositoryProvider).myBoards().first,
      isEmpty,
    );

    auth.emit(null);
    await pumpEventQueue();
    expect(
      await container.read(watchRepositoryProvider).watchAll().first,
      isEmpty,
    );
  });
}

class _Handles implements FirebaseHandles {
  _Handles(this.firestore);

  @override
  final FakeFirebaseFirestore firestore;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
