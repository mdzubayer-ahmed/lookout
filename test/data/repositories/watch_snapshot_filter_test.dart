import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/firestore_watch_repository.dart';

void main() {
  bool emit(bool exists, bool cache, bool pending) => shouldEmitWatchSnapshot(
    exists: exists,
    isFromCache: cache,
    hasPendingWrites: pending,
  );

  test('missing, cached, no pending write: skipped', () {
    expect(emit(false, true, false), isFalse);
  });
  test('missing from the server: emitted (null)', () {
    expect(emit(false, false, false), isTrue);
  });
  test('missing with a pending local write: emitted (null)', () {
    expect(emit(false, true, true), isTrue);
  });
  test('existing doc is always emitted', () {
    expect(emit(true, true, false), isTrue);
    expect(emit(true, false, false), isTrue);
  });
}
