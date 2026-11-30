import '../../domain/models/check.dart';

/// Checks of the signed-in user's watches. Fake in
/// fake_check_repository.dart; Firestore with T12.
abstract class CheckRepository {
  /// Checks of [watchId] with checkedAt >= [since] (edge included), oldest
  /// first; emits again on every change.
  Stream<List<Check>> forWatch(String watchId, {required DateTime since});

  /// How many checks [forWatch] would return now.
  Future<int> count(String watchId, {required DateTime since});

  /// Saves one new check. Checks are never edited afterwards; adding an id
  /// that already exists changes nothing (a repeated run saves one check).
  Future<void> add(Check check);

  /// Deletes every check of [watchId] (used by [WatchRepository.delete]).
  Future<void> deleteForWatch(String watchId);
}
