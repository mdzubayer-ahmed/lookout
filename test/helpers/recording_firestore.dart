import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// One write of a batch, as the repositories issued it.
class RecordedWrite {
  RecordedWrite(this.kind, this.path, this.data);

  /// `set`, `update` or `delete`.
  final String kind;
  final String path;
  final Map<String, Object?>? data;

  @override
  String toString() => '$kind $path';
}

/// A [FirebaseFirestore] for repository tests: reads and writes go to a
/// [FakeFirebaseFirestore], and every batch is recorded so a test can inspect
/// exactly which documents each commit wrote (the rules need them together).
class RecordingFirestore implements FirebaseFirestore {
  RecordingFirestore([FakeFirebaseFirestore? inner])
    : inner = inner ?? FakeFirebaseFirestore();

  final FakeFirebaseFirestore inner;

  /// Every committed batch, oldest first.
  final List<List<RecordedWrite>> batches = [];

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      inner.collection(path);

  @override
  Query<Map<String, dynamic>> collectionGroup(String path) =>
      inner.collectionGroup(path);

  @override
  WriteBatch batch() => _RecordingBatch(inner.batch(), batches);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _RecordingBatch implements WriteBatch {
  _RecordingBatch(this._inner, this._log);

  final WriteBatch _inner;
  final List<List<RecordedWrite>> _log;
  final List<RecordedWrite> _writes = [];

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _writes.add(
      RecordedWrite(
        'set',
        document.path,
        (data as Map).cast<String, Object?>(),
      ),
    );
    _inner.set(document, data, options);
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    _writes.add(
      RecordedWrite(
        'update',
        document.path,
        (data as Map).cast<String, Object?>(),
      ),
    );
    _inner.update(document, data);
  }

  @override
  void delete(DocumentReference document) {
    _writes.add(RecordedWrite('delete', document.path, null));
    _inner.delete(document);
  }

  @override
  Future<void> commit() async {
    await _inner.commit();
    _log.add(List.unmodifiable(_writes));
  }
}
