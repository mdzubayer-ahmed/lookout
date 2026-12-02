import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The "a cache wipe is owed" marker. It survives a crash or a failed wipe,
/// so the next start can finish the job before touching Firestore.
abstract class WipeFlag {
  Future<bool> isSet();
  Future<void> set();
  Future<void> clear();
}

/// [WipeFlag] in SharedPreferences (key [key]).
class PrefsWipeFlag implements WipeFlag {
  const PrefsWipeFlag();

  static const key = 'firestoreWipePending';

  @override
  Future<bool> isSet() async =>
      (await SharedPreferences.getInstance()).getBool(key) ?? false;

  @override
  Future<void> set() async =>
      (await SharedPreferences.getInstance()).setBool(key, true);

  @override
  Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(key);
}

/// Deletes the local Firestore cache around a sign-out so the next account on
/// the phone cannot read the last user's cached data.
class FirestoreWiper {
  FirestoreWiper(
    this._firestore, {
    this.flag = const PrefsWipeFlag(),
    this.settleTimeout = const Duration(seconds: 3),
    this.listenerGrace = const Duration(milliseconds: 50),
  });

  final FirebaseFirestore _firestore;
  final WipeFlag flag;
  final Duration settleTimeout;
  final Duration listenerGrace;

  /// Before sign-out: records that a wipe is owed, then gives offline writes
  /// up to [settleTimeout] to sync (a timeout is ignored).
  Future<void> prepare() async {
    await flag.set();
    try {
      await _firestore.waitForPendingWrites().timeout(settleTimeout);
    } on Object {
      // Offline or slow: the writes are lost with the cache, by design.
    }
  }

  /// After sign-out: stops Firestore and deletes its cache. The flag is
  /// cleared only when the wipe worked; a failure leaves it for the next
  /// start ([retryPending]). Never throws.
  Future<void> finish() async {
    try {
      // Let the signed-out state detach the screens' listeners first, so
      // terminate() does not surface as a stream error.
      await Future<void>.delayed(listenerGrace);
      await _firestore.terminate();
      await _firestore.clearPersistence();
      await flag.clear();
    } on Object {
      // Flag stays set.
    }
  }

  /// At start, on a Firestore instance not used yet: finishes an owed wipe.
  /// Returns true when none is owed or it succeeded. Never throws.
  Future<bool> retryPending() async {
    try {
      if (!await flag.isSet()) return true;
      await _firestore.clearPersistence();
      await flag.clear();
      return true;
    } on Object {
      return false;
    }
  }
}
