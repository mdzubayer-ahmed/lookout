import 'package:shared_preferences/shared_preferences.dart';

/// The "cancel the held notices" marker. Like the cache-wipe flag, it
/// survives a failed cancel or a crash, so the next start finishes the job.
abstract class NoticeCancelFlag {
  Future<bool> isSet();
  Future<void> set();
  Future<void> clear();
}

/// [NoticeCancelFlag] in SharedPreferences (key [key]).
class PrefsNoticeCancelFlag implements NoticeCancelFlag {
  const PrefsNoticeCancelFlag();

  static const key = 'noticeCancelPending';

  @override
  Future<bool> isSet() async =>
      (await SharedPreferences.getInstance()).getBool(key) ?? false;

  @override
  Future<void> set() async =>
      (await SharedPreferences.getInstance()).setBool(key, true);

  @override
  Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(key);
}

/// [NoticeCancelFlag] in memory, for the fake-data build and tests.
class MemoryNoticeCancelFlag implements NoticeCancelFlag {
  bool _value = false;

  @override
  Future<bool> isSet() async => _value;

  @override
  Future<void> set() async => _value = true;

  @override
  Future<void> clear() async => _value = false;
}
