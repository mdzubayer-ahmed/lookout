import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/auth_service.dart';

class _Auth extends Fake implements FirebaseAuth {
  final calls = <String>[];

  @override
  Future<void> signOut() async => calls.add('signOut');
}

class _Firestore extends Fake implements FirebaseFirestore {
  _Firestore(this.calls);

  final List<String> calls;

  @override
  Future<void> terminate() async => calls.add('terminate');

  @override
  Future<void> clearPersistence() async => calls.add('clearPersistence');
}

void main() {
  test('signing out terminates then clears the Firestore cache', () async {
    final auth = _Auth();
    final service = FirebaseAuthService(
      auth,
      firestore: _Firestore(auth.calls),
    );

    await service.signOut();

    expect(auth.calls, ['signOut', 'terminate', 'clearPersistence']);
  });

  test('a failing cache wipe does not fail the sign-out', () async {
    final auth = _Auth();
    final service = FirebaseAuthService(
      auth,
      clearLocalData: () async => throw StateError('disk'),
    );

    await service.signOut();

    expect(auth.calls, ['signOut']);
  });

  test('without a Firestore handle sign-out only signs out', () async {
    final auth = _Auth();
    await FirebaseAuthService(auth).signOut();
    expect(auth.calls, ['signOut']);
  });
}
