import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/models/check.dart';
import 'package:lookout/ui/core/check_providers.dart';

import '../../helpers/watch_fakes.dart' show testNow;

const _id = 'w1';

Check _check(String id, int daysAgo, double value) => Check(
  id: id,
  watchId: _id,
  checkedAt: testNow.subtract(Duration(days: daysAgo)),
  value: value,
  inStock: true,
);

class _CountingRepo extends FakeCheckRepository {
  _CountingRepo(List<Check> checks) : super(checks: checks);
  int reads = 0;
  bool failReads = false;

  @override
  Future<List<Check>> dealScoreInputs(String watchId, {required DateTime now}) {
    reads++;
    if (failReads) throw StateError('firestore unavailable');
    return super.dealScoreInputs(watchId, now: now);
  }
}

ProviderContainer _container(_CountingRepo repo) {
  final c = ProviderContainer(
    overrides: [
      clockProvider.overrideWithValue(() => testNow),
      checkRepositoryProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  final history = [
    _check('a', 100, 200),
    _check('b', 70, 80),
    _check('c', 1, 100),
  ];

  test('reads dealScoreInputs once per new check, not per emission', () async {
    final repo = _CountingRepo(history);
    final c = _container(repo);
    c.listen(watchChecksProvider(_id), (_, _) {});
    await c.read(watchChecksProvider(_id).future);
    await pumpEventQueue();
    expect(repo.reads, 1);

    await repo.add(_check('d', 0, 90));
    await pumpEventQueue();
    expect(repo.reads, 2);

    // Re-adding a known check emits nothing new.
    await repo.add(_check('d', 0, 90));
    await pumpEventQueue();
    expect(repo.reads, 2);
  });

  test('a failed re-read keeps the last older list and the stream', () async {
    final repo = _CountingRepo(history);
    final c = _container(repo);
    c.listen(watchChecksProvider(_id), (_, _) {});
    await c.read(watchChecksProvider(_id).future);
    await pumpEventQueue();

    repo.failReads = true;
    await repo.add(_check('d', 0, 90));
    await pumpEventQueue();
    final state = c.read(watchChecksProvider(_id));
    expect(state.hasError, isFalse);
    expect(state.value!.map((x) => x.id), containsAll(['a', 'b', 'c', 'd']));

    repo.failReads = false;
    await repo.add(_check('e', 0, 85));
    await pumpEventQueue();
    expect(c.read(watchChecksProvider(_id)).value!.last.id, 'e');
  });
}
