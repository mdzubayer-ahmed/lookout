import '../../domain/models/candidate.dart';
import '../../domain/models/check.dart';
import '../../domain/models/condition.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/locator.dart';
import '../../domain/models/watch_draft.dart';
import '../../domain/models/watch.dart';

/// Rejects a section hash that is not 64 lowercase hex chars (SHA-256),
/// before anything is written. Null means "no hash" and is allowed.
void checkSectionHash(String? hash) {
  if (hash != null && !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
    throw ArgumentError.value(hash, 'hash', 'must be 64 lowercase hex chars');
  }
}

/// Thrown when a watch cannot be read or written (offline, permission).
class WatchRepositoryException implements Exception {
  const WatchRepositoryException();

  @override
  String toString() => 'WatchRepositoryException';
}

/// Thrown when the repository knows the watch does not exist (not when it
/// merely could not be reached).
class WatchNotFoundException extends WatchRepositoryException {
  const WatchNotFoundException();

  @override
  String toString() => 'WatchNotFoundException';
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

  /// Confirm value (new watch): saves the watch as active together with its
  /// first check, the picked [candidate]'s value. Returns the new id.
  Future<String> create(WatchDraft draft, Candidate candidate);

  /// Confirm value (again): the watch reads [locator] from now on, becomes
  /// active, and gets a new check holding the picked [value] / [inStock] and, for a page section, its
  /// [hash] (SHA-256 only, never page text).
  Future<void> updateLocator(
    String id,
    SourceKind kind,
    Locator locator, {
    double? value,
    bool? inStock,
    String? hash,
  });

  /// A scheduled or Check now reading: the watch's last check time and
  /// value are updated from [check] (the check itself is saved with
  /// [CheckRepository.add]). A needs-attention watch becomes active (SPEC
  /// 4.4); a paused one stays paused. [changedAt] sets the page watch's
  /// last change time.
  Future<void> recordCheck(String id, Check check, {DateTime? changedAt});

  /// Deletes the watch's checks first, then the watch.
  Future<void> delete(String id);
}
