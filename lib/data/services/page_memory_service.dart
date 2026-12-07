import 'package:shared_preferences/shared_preferences.dart';

/// The change filter's memory: fingerprints (16 hex characters each, never
/// page text) of the blocks a page watch's section had at its last check.
/// Kept on this phone only; nothing here is synced (ADR-0003).
abstract class PageMemoryService {
  /// The fingerprints saved for [watchId], or null when none are saved yet.
  Future<Set<String>?> load(String watchId);

  Future<void> save(String watchId, Set<String> fingerprints);
}

/// [PageMemoryService] on SharedPreferencesAsync, one string list per
/// watch. It reads from disk each time, so the app and the background task
/// (another isolate) never see a stale copy.
class PrefsPageMemoryService implements PageMemoryService {
  PrefsPageMemoryService({SharedPreferencesAsync? prefs}) : _given = prefs;

  SharedPreferencesAsync? _given;

  // Made on first use, so building the provider needs no platform plugin.
  SharedPreferencesAsync get _prefs => _given ??= SharedPreferencesAsync();

  static String keyOf(String watchId) => 'pageBlocks.$watchId';

  @override
  Future<Set<String>?> load(String watchId) async =>
      (await _prefs.getStringList(keyOf(watchId)))?.toSet();

  @override
  Future<void> save(String watchId, Set<String> fingerprints) =>
      _prefs.setStringList(keyOf(watchId), fingerprints.toList());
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
