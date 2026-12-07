import 'package:shared_preferences/shared_preferences.dart';

/// The change filter's memory: fingerprints (16 hex characters each, never
/// page text) of the blocks a page watch's section had at its last check.
/// Kept on this phone only; nothing here is synced (ADR-0003).
abstract class PageMemoryService {
  /// The fingerprints saved for [watchId], or null when none are saved yet.
  Future<Set<String>?> load(String watchId);

  Future<void> save(String watchId, Set<String> fingerprints);
}

/// [PageMemoryService] in SharedPreferences, one string list per watch.
class PrefsPageMemoryService implements PageMemoryService {
  const PrefsPageMemoryService();

  static String keyOf(String watchId) => 'pageBlocks.$watchId';

  @override
  Future<Set<String>?> load(String watchId) async {
    final list = (await SharedPreferences.getInstance()).getStringList(
      keyOf(watchId),
    );
    return list?.toSet();
  }

  @override
  Future<void> save(String watchId, Set<String> fingerprints) async =>
      (await SharedPreferences.getInstance()).setStringList(
        keyOf(watchId),
        fingerprints.toList(),
      );
}

/// [PageMemoryService] in memory, for the fake-data build and tests.
class MemoryPageMemoryService implements PageMemoryService {
  final Map<String, Set<String>> saved = {};

  @override
  Future<Set<String>?> load(String watchId) async => saved[watchId];

  @override
  Future<void> save(String watchId, Set<String> fingerprints) async =>
      saved[watchId] = {...fingerprints};
}
