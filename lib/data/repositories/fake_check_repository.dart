import 'dart:async';

import '../../domain/models/check.dart';
import 'check_repository.dart';

/// In-memory [CheckRepository] for tests and the fake-data build.
class FakeCheckRepository implements CheckRepository {
  FakeCheckRepository({Iterable<Check> checks = const []}) {
    _checks.addAll(checks);
  }

  final List<Check> _checks = [];
  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Every stored check, for tests.
  List<Check> get all => List.unmodifiable(_checks);

  List<Check> _select(String watchId, DateTime since) =>
      _checks
          .where((c) => c.watchId == watchId && !c.checkedAt.isBefore(since))
          .toList()
        ..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));

  @override
  Stream<List<Check>> forWatch(String watchId, {required DateTime since}) {
    StreamSubscription<void>? changes;
    late final StreamController<List<Check>> controller;
    controller = StreamController<List<Check>>(
      onListen: () {
        controller.add(_select(watchId, since));
        changes = _changes.stream.listen(
          (_) => controller.add(_select(watchId, since)),
        );
      },
      onCancel: () => changes?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<List<Check>> scoreHistory(
    String watchId, {
    required DateTime windowStart,
    double? below,
  }) async {
    final all = _select(watchId, DateTime.utc(1970));
    final keep = <Check>{
      ...all.where((c) => !c.checkedAt.isBefore(windowStart)),
    };
    final valued = all.where((c) => c.value != null);
    if (valued.isNotEmpty) keep.add(valued.first);
    final bound = below ?? (valued.isEmpty ? null : valued.last.value);
    if (bound != null) {
      final cents = (bound * 100).round();
      final lower = valued.where(
        (c) =>
            c.checkedAt.isBefore(windowStart) &&
            (c.value! * 100).round() < cents,
      );
      if (lower.isNotEmpty) keep.add(lower.last);
    }
    if (all.isNotEmpty) keep.add(all.last);
    return keep.toList()..sort((a, b) => a.checkedAt.compareTo(b.checkedAt));
  }

  @override
  Future<List<Check>> dealScoreInputs(
    String watchId, {
    required DateTime now,
  }) => scoreHistory(
    watchId,
    windowStart: now.subtract(const Duration(days: 60)),
  );

  @override
  Future<int> count(String watchId, {required DateTime since}) async =>
      _select(watchId, since).length;

  @override
  Future<void> add(Check check) async {
    if (_checks.any((c) => c.id == check.id)) return;
    _checks.add(check);
    _changes.add(null);
  }

  @override
  Future<void> deleteForWatch(String watchId) async {
    _checks.removeWhere((c) => c.watchId == watchId);
    _changes.add(null);
  }

  Future<void> dispose() => _changes.close();
}
