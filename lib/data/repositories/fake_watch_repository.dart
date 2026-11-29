import 'dart:async';

import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch.dart';
import 'check_repository.dart';
import 'watch_repository.dart';

/// In-memory [WatchRepository] for tests and the fake-data build.
class FakeWatchRepository implements WatchRepository {
  FakeWatchRepository({
    required CheckRepository checks,
    Iterable<Watch> watches = const [],
  }) : _checkRepository = checks {
    for (final w in watches) {
      _watches[w.id] = w;
    }
  }

  final CheckRepository _checkRepository;
  final Map<String, Watch> _watches = {};
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// When true, the streams emit [WatchRepositoryException] and writes
  /// throw it, to show error states.
  bool failing = false;

  List<Watch> _sorted() =>
      _watches.values.toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Stream<T> _live<T>(T Function() read) {
    StreamSubscription<void>? changes;
    late final StreamController<T> controller;
    void emit() {
      if (failing) {
        controller.addError(const WatchRepositoryException());
      } else {
        controller.add(read());
      }
    }

    controller = StreamController<T>(
      onListen: () {
        emit();
        changes = _changes.stream.listen((_) => emit());
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  Stream<List<Watch>> watchAll() => _live(_sorted);

  @override
  Stream<Watch?> watchOne(String id) => _live(() => _watches[id]);

  Watch _require(String id) {
    if (failing) throw const WatchRepositoryException();
    final watch = _watches[id];
    if (watch == null) throw const WatchRepositoryException();
    return watch;
  }

  @override
  Future<void> update(
    String id, {
    required String title,
    required Condition condition,
  }) async {
    _watches[id] = _require(id).copyWith(title: title, condition: condition);
    _changes.add(null);
  }

  @override
  Future<void> setStatus(String id, WatchStatus status) async {
    final watch = _require(id);
    // Remember what Resume should restore; forget it on leaving paused.
    final before = status == WatchStatus.paused
        ? (watch.status == WatchStatus.paused
              ? watch.statusBeforePause
              : watch.status)
        : null;
    _watches[id] = watch.copyWith(
      status: status,
      statusBeforePause: () => before,
    );
    _changes.add(null);
  }

  @override
  Future<void> delete(String id) async {
    _require(id);
    // Checks first, so a failure never leaves checks without a watch.
    await _checkRepository.deleteForWatch(id);
    _watches.remove(id);
    _changes.add(null);
  }

  Future<void> dispose() => _changes.close();
}
