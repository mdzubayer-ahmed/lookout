import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/models/candidate.dart';
import '../../domain/models/check.dart';
import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/watch.dart';
import '../../domain/models/watch_draft.dart';
import '../services/firestore_writer.dart';
import 'check_repository.dart';
import 'firestore_mappers.dart';
import 'watch_repository.dart';

/// Whether a single-doc snapshot is worth emitting. A missing doc that came
/// from the cache with no pending local write may still exist on the server,
/// so it is skipped until the server answers; a pending local delete is real.
bool shouldEmitWatchSnapshot({
  required bool exists,
  required bool isFromCache,
  required bool hasPendingWrites,
}) => exists || !isFromCache || hasPendingWrites;

/// [WatchRepository] on `users/{uid}/watches`. Every write is one batch so
/// the rules see the watch and its check together; a signed-out repository
/// ([uid] empty) is empty and rejects writes.
class FirestoreWatchRepository implements WatchRepository {
  FirestoreWatchRepository({
    required this.firestore,
    required this.uid,
    required this._checks,
    FirestoreWriter? writer,
    DateTime Function()? clock,
  }) : _writer = writer ?? FirestoreWriter(),
       _clock = clock ?? DateTime.now;

  final FirebaseFirestore firestore;
  final String uid;
  final CheckRepository _checks;
  final FirestoreWriter _writer;
  final DateTime Function() _clock;

  CollectionReference<Map<String, dynamic>> get _col =>
      firestore.collection('users').doc(uid).collection('watches');

  Watch _watch(DocumentSnapshot<Map<String, dynamic>> doc) =>
      FirestoreMappers.watchFromMap(doc.id, doc.data() ?? const {}, _clock());

  Stream<T> _stream<S, T>(Stream<S> source, T Function(S) map) {
    return source
        .map(map)
        .transform(
          StreamTransformer.fromHandlers(
            handleError: (e, st, sink) =>
                sink.addError(const WatchRepositoryException(), st),
          ),
        );
  }

  @override
  Stream<List<Watch>> watchAll() {
    if (uid.isEmpty) return Stream.value(const []);
    return _stream(_col.snapshots(), (snap) {
      final list = snap.docs.map(_watch).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Stream<Watch?> watchOne(String id) {
    if (uid.isEmpty) return Stream.value(null);
    // A missing doc in the cache may still exist on the server (deleted or
    // created on another device is not known yet): wait for the server
    // snapshot instead of saying null. A local pending delete is real.
    return _stream(
      _col
          .doc(id)
          .snapshots()
          .where(
            (doc) => shouldEmitWatchSnapshot(
              exists: doc.exists,
              isFromCache: doc.metadata.isFromCache,
              hasPendingWrites: doc.metadata.hasPendingWrites,
            ),
          ),
      (doc) => doc.exists ? _watch(doc) : null,
    );
  }

  /// The stored watch. Throws when it does not exist. A missing doc counts as
  /// "not found" only when it is not from the cache: this checks just
  /// `isFromCache` (not `hasPendingWrites`, unlike [shouldEmitWatchSnapshot]).
  /// Null when the server
  /// cannot be reached and the cache has nothing (the write goes ahead
  /// blind and is checked by the server later).
  Future<Watch?> _read(String id) async {
    if (uid.isEmpty) throw const WatchRepositoryException();
    try {
      final doc = await _col.doc(id).get();
      if (!doc.exists) {
        // A missing doc in the cache may exist on the server: not proof of
        // "not found" (same rule as watchOne), so fail plainly.
        if (doc.metadata.isFromCache) throw const WatchRepositoryException();
        throw const WatchNotFoundException();
      }
      return _watch(doc);
    } on WatchRepositoryException {
      rethrow;
    } on Object catch (e) {
      if (isUnreachable(e)) return null;
      throw const WatchRepositoryException();
    }
  }

  Future<T> _guard<T>(Future<T> Function() op) async {
    try {
      return await op();
    } on WatchRepositoryException {
      rethrow;
    } on Object {
      throw const WatchRepositoryException();
    }
  }

  @override
  Future<void> update(
    String id, {
    required String title,
    required Condition condition,
  }) => _guard(() async {
    await _read(id);
    final batch = firestore.batch()
      ..update(_col.doc(id), {
        'title': title,
        'condition': FirestoreMappers.conditionToMap(condition),
      });
    await _writer.commit(batch);
  });

  @override
  Future<void> setStatus(String id, WatchStatus status) => _guard(() async {
    final watch = await _read(id);
    final before = status == WatchStatus.paused && watch != null
        ? (watch.status == WatchStatus.paused
              ? watch.statusBeforePause
              : watch.status)
        : null;
    final batch = firestore.batch()
      ..update(_col.doc(id), {
        'status': status.name,
        'statusBeforePause': before?.name,
      });
    await _writer.commit(batch);
  });

  @override
  Future<String> create(WatchDraft draft, Candidate candidate) async {
    checkSectionHash(candidate.sectionHash);
    return _guard(() async {
      if (uid.isEmpty) throw const WatchRepositoryException();
      final ref = _col.doc();
      final firstCheck = _col.doc(ref.id).collection('checks').doc();
      final batch = firestore.batch()
        ..set(ref, FirestoreMappers.watchCreate(draft, candidate))
        ..set(
          firstCheck,
          FirestoreMappers.checkCreate(
            Check(
              id: firstCheck.id,
              watchId: ref.id,
              checkedAt: _clock(),
              value: candidate.value,
              inStock: candidate.inStock,
              hash: candidate.sectionHash,
            ),
          ),
        );
      await _writer.commit(batch);
      return ref.id;
    });
  }

  @override
  Future<void> updateLocator(
    String id,
    SourceKind kind,
    Locator locator, {
    double? value,
    bool? inStock,
    String? hash,
  }) async {
    checkSectionHash(hash);
    return _guard(() async {
      await _read(id);
      final check = _col.doc(id).collection('checks').doc();
      final batch = firestore.batch()
        ..update(_col.doc(id), {
          'sourceKind': kind.name,
          'locator': FirestoreMappers.locatorToMap(locator),
          'status': WatchStatus.active.name,
          'statusBeforePause': null,
          'lastCheckedAt': FieldValue.serverTimestamp(),
          // The new reading replaces the old one, even when it is null.
          'lastValue': value,
          'lastInStock': inStock,
        })
        ..set(
          check,
          FirestoreMappers.checkCreate(
            Check(
              id: check.id,
              watchId: id,
              checkedAt: _clock(),
              value: value,
              inStock: inStock,
              hash: hash,
            ),
          ),
        );
      await _writer.commit(batch);
    });
  }

  @override
  Future<void> recordCheck(String id, Check check, {DateTime? changedAt}) =>
      _guard(() async {
        final watch = await _read(id);
        final changes = <String, Object?>{
          'lastCheckedAt': FieldValue.serverTimestamp(),
          'lastInStock': check.inStock,
          if (check.value != null) 'lastValue': check.value,
          if (changedAt != null) 'lastChangedAt': FieldValue.serverTimestamp(),
        };
        if (watch != null) {
          if (watch.status == WatchStatus.needsAttention) {
            changes['status'] = WatchStatus.active.name;
          }
          if (watch.statusBeforePause == WatchStatus.needsAttention) {
            changes['statusBeforePause'] = WatchStatus.active.name;
          }
        }
        final batch = firestore.batch()..update(_col.doc(id), changes);
        await _writer.commit(batch);
      });

  @override
  Future<void> delete(String id) => _guard(() async {
    await _read(id);
    // Checks first, so a failure never leaves checks without a watch.
    await _checks.deleteForWatch(id);
    final batch = firestore.batch()..delete(_col.doc(id));
    await _writer.commit(batch);
  });
}
