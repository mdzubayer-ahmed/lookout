import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Commits write batches without hanging the UI offline.
///
/// Firestore resolves a commit only when the server has acknowledged it, so
/// offline it never resolves (D42). [commit] returns as soon as the commit
/// completes, or after [timeout] with the write queued locally. A rules
/// denial or other server error that arrives before the timeout still throws
/// the original [FirebaseException].
class FirestoreWriter {
  FirestoreWriter({
    this.timeout = const Duration(seconds: 3),
    Future<void> Function(WriteBatch batch)? commit,
  }) : _commit = commit ?? _plainCommit;

  /// Largest number of writes in one batch (Firestore allows 500).
  static const maxBatchWrites = 500;

  final Duration timeout;
  final Future<void> Function(WriteBatch batch) _commit;

  static Future<void> _plainCommit(WriteBatch batch) => batch.commit();

  Future<void> commit(WriteBatch batch) async {
    try {
      await _commit(batch).timeout(timeout);
    } on TimeoutException {
      // Queued: the local cache has the write and it syncs when online.
    }
  }

  /// Deletes [refs] in batches of at most [maxBatchWrites], in order.
  Future<void> deleteAll(
    FirebaseFirestore firestore,
    List<DocumentReference<Object?>> refs,
  ) async {
    for (var i = 0; i < refs.length; i += maxBatchWrites) {
      final batch = firestore.batch();
      for (final ref in refs.skip(i).take(maxBatchWrites)) {
        batch.delete(ref);
      }
      await commit(batch);
    }
  }
}

/// Firebase error helpers shared by the Firestore repositories.
bool isPermissionDenied(Object e) =>
    e is FirebaseException && e.code == 'permission-denied';

/// The server could not be reached (offline or timed out).
bool isUnreachable(Object e) =>
    e is FirebaseException &&
    (e.code == 'unavailable' || e.code == 'deadline-exceeded');
