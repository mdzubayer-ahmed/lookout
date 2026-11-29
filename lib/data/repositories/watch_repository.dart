import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/watch.dart';

/// Thrown when a watch cannot be read or written (offline, permission).
class WatchRepositoryException implements Exception {
  const WatchRepositoryException();

  @override
  String toString() => 'WatchRepositoryException';
}

/// The signed-in user's watches. Fake in fake_watch_repository.dart; the
/// Firestore implementation arrives with T12.
abstract class WatchRepository {
  /// Every watch, newest first; emits again on every change.
  Stream<List<Watch>> watchAll();

  /// One watch, or null when it does not exist (or was deleted).
  Stream<Watch?> watchOne(String id);

  /// Edit sheet: only the title and condition can change (SPEC screen 5).
  Future<void> update(
    String id, {
    required String title,
    required Condition condition,
  });

  /// Pause, Resume, or Needs attention. Pausing records the previous status
  /// in [Watch.statusBeforePause]; any other status clears it.
  Future<void> setStatus(String id, WatchStatus status);

  /// Deletes the watch's checks first, then the watch.
  Future<void> delete(String id);
}
