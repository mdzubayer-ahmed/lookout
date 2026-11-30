import '../../domain/models/check.dart';

/// Checks of the signed-in user's watches. Fake in
/// fake_check_repository.dart; Firestore with T12.
abstract class CheckRepository {
  /// Checks of [watchId] with checkedAt >= [since] (edge included), oldest
  /// first; emits again on every change.
  Stream<List<Check>> forWatch(String watchId, {required DateTime since});

  /// What the deal score and the alert rules need, without the whole history
  /// (oldest first, no duplicates): every check at or after [windowStart],
  /// the earliest check with a value, the newest check older than
  /// [windowStart] whose value is below [below] (whole cents), and the newest
  /// check of all (the "previous" reading). When [below] is null (the new
  /// reading has no value) the value of the newest valued check is the bound,
  /// because that check is then the score's latest value. Read once, not a
  /// stream.
  Future<List<Check>> scoreHistory(
    String watchId, {
    required DateTime windowStart,
    double? below,
  });

  /// How many checks [forWatch] would return now.
  Future<int> count(String watchId, {required DateTime since});

  /// Saves one new check. Checks are never edited afterwards; adding an id
  /// that already exists changes nothing (a repeated run saves one check).
  Future<void> add(Check check);

  /// Deletes every check of [watchId] (used by [WatchRepository.delete]).
  Future<void> deleteForWatch(String watchId);
}
