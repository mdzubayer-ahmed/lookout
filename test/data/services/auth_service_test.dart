import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/auth_service.dart';
import 'package:lookout/data/services/firestore_wipe.dart';

class _Flag implements WipeFlag {
  _Flag(this.calls, {this.value = false});

  final List<String> calls;
  bool value;

  @override
  Future<bool> isSet() async => value;

  @override
  Future<void> set() async {
    calls.add('flag set');
    value = true;
  }

  @override
  Future<void> clear() async {
    calls.add('flag clear');
    value = false;
  }
}

class _Auth extends Fake implements FirebaseAuth {
  _Auth(this.calls);

  final List<String> calls;

  @override
  Future<void> signOut() async => calls.add('signOut');
}

class _Firestore extends Fake implements FirebaseFirestore {
  _Firestore(this.calls, {this.failClear = false, this.hangWrites = false});

  final List<String> calls;
  final bool failClear;
  final bool hangWrites;

  @override
  Future<void> waitForPendingWrites() {
    calls.add('waitForPendingWrites');
    return hangWrites
        ? Future<void>.delayed(const Duration(hours: 1))
        : Future.value();
  }

  @override
  Future<void> terminate() async => calls.add('terminate');

  @override
  Future<void> clearPersistence() async {
    calls.add('clearPersistence');
    if (failClear) throw StateError('disk');
  }
}

FirestoreWiper _wiper(_Firestore fs, _Flag flag) => FirestoreWiper(
  fs,
  flag: flag,
  settleTimeout: const Duration(milliseconds: 20),
  listenerGrace: Duration.zero,
);

void main() {
  test(
    'sign-out flags, settles writes, signs out, then wipes and unflags',
    () async {
      final calls = <String>[];
      final service = FirebaseAuthService(
        _Auth(calls),
        wiper: _wiper(_Firestore(calls), _Flag(calls)),
      );

      await service.signOut();

      expect(calls, [
        'flag set',
        'waitForPendingWrites',
        'signOut',
        'terminate',
        'clearPersistence',
        'flag clear',
      ]);
    },
  );

  test(
    'a failed wipe leaves the flag set and sign-out still succeeds',
    () async {
      final calls = <String>[];
      final flag = _Flag(calls);
      final service = FirebaseAuthService(
        _Auth(calls),
        wiper: _wiper(_Firestore(calls, failClear: true), flag),
      );

      await service.signOut();

      expect(calls, contains('signOut'));
      expect(flag.value, isTrue);
    },
  );

  test('pending writes that never settle do not block sign-out', () async {
    final calls = <String>[];
    final flag = _Flag(calls);
    final service = FirebaseAuthService(
      _Auth(calls),
      wiper: _wiper(_Firestore(calls, hangWrites: true), flag),
    );

    await service.signOut();

    expect(calls, containsAllInOrder(['signOut', 'clearPersistence']));
    expect(flag.value, isFalse);
  });

  test('start retries an owed wipe and clears the flag on success', () async {
    final calls = <String>[];
    final flag = _Flag(calls, value: true);

    expect(await _wiper(_Firestore(calls), flag).retryPending(), isTrue);

    expect(calls, ['clearPersistence', 'flag clear']);
    expect(flag.value, isFalse);
  });

  test(
    'start keeps the flag when the retry fails; no flag does nothing',
    () async {
      final calls = <String>[];
      final flag = _Flag(calls, value: true);
      expect(
        await _wiper(_Firestore(calls, failClear: true), flag).retryPending(),
        isFalse,
      );
      expect(flag.value, isTrue);

      final none = <String>[];
      expect(
        await _wiper(_Firestore(none), _Flag(none)).retryPending(),
        isTrue,
      );
      expect(none, isEmpty);
    },
  );

  test('without a wiper sign-out only signs out', () async {
    final calls = <String>[];
    await FirebaseAuthService(_Auth(calls)).signOut();
    expect(calls, ['signOut']);
  });
}
