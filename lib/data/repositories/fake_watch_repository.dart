import 'dart:async';

import '../../domain/models/candidate.dart';
import '../../domain/models/check.dart';
import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/watch.dart';
import '../../domain/models/watch_draft.dart';
import 'check_repository.dart';
import 'watch_repository.dart';

/// In-memory [WatchRepository] for tests and the fake-data build.
class FakeWatchRepository implements WatchRepository {
  FakeWatchRepository({
    required CheckRepository checks,
    Iterable<Watch> watches = const [],
    DateTime Function()? clock,
  }) : _checkRepository = checks,
       _clock = clock ?? DateTime.now {
    for (final w in watches) {
      _watches[w.id] = w;
    }
  }

  final CheckRepository _checkRepository;
  final DateTime Function() _clock;
  int _nextId = 1;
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
    if (watch == null) throw const WatchNotFoundException();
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
  Future<String> create(WatchDraft draft, Candidate candidate) async {
    checkSectionHash(candidate.sectionHash);
    if (failing) throw const WatchRepositoryException();
    var id = 'w${_nextId++}';
    while (_watches.containsKey(id)) {
      id = 'w${_nextId++}';
    }
    final now = _clock();
    _watches[id] = Watch(
      id: id,
      type: draft.type,
      title: draft.title,
      sourceUrl: draft.sourceUrl,
      sourceKind: candidate.sourceKind,
      locator: candidate.locator,
      condition: draft.condition,
      status: WatchStatus.active,
      createdAt: now,
      lastCheckedAt: now,
      lastValue: candidate.value,
      lastInStock: candidate.inStock,
    );
    await _checkRepository.add(
      Check(
        id: '$id-first',
        watchId: id,
        checkedAt: now,
        value: candidate.value,
        inStock: candidate.inStock,
        hash: candidate.sectionHash,
      ),
    );
    _changes.add(null);
    return id;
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
    final watch = _require(id);
    final now = _clock();
    _watches[id] = watch.copyWith(
      sourceKind: kind,
      locator: locator,
      status: WatchStatus.active,
      statusBeforePause: () => null,
      lastCheckedAt: now,
      // The new reading replaces the old one, even when it is null (a stock
      // or page candidate has no price).
      lastValue: () => value,
      lastInStock: () => inStock,
    );
    await _checkRepository.add(
      Check(
        id: '$id-${now.microsecondsSinceEpoch}',
        watchId: id,
        checkedAt: now,
        value: value,
        inStock: inStock,
        hash: hash,
      ),
    );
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
  Future<void> recordCheck(
    String id,
    Check check, {
    DateTime? changedAt,
  }) async {
    final watch = _require(id);
    final status = watch.status == WatchStatus.needsAttention
        ? WatchStatus.active
        : watch.status;
    // A paused watch that was in Needs attention returns to active too.
    final before = watch.statusBeforePause == WatchStatus.needsAttention
        ? WatchStatus.active
        : watch.statusBeforePause;
    _watches[id] = watch.copyWith(
      status: status,
      statusBeforePause: () => before,
      lastCheckedAt: check.checkedAt,
      lastValue: () => check.value ?? watch.lastValue,
      lastInStock: () => check.inStock,
      lastChangedAt: changedAt,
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
