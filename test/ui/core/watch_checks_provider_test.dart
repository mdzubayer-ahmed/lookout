import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/fake_check_repository.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/domain/deal_score.dart';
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

  /// Delay of every read after the first, so an emission can land first.
  Duration slowReads = Duration.zero;

  @override
  Future<List<Check>> dealScoreInputs(String watchId, {required DateTime now}) {
    reads++;
    if (failReads) throw Exception('firestore unavailable');
    if (reads > 1 && slowReads > Duration.zero) {
      return Future<void>.delayed(slowReads)
          .then((_) => super.dealScoreInputs(watchId, now: now));
    }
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

    // An older check inside the window re-emits with the same newest id.
    await repo.add(_check('mid', 10, 110));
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

    // After recovery the older list is refreshed: at $85 the newest lower
    // pre-window check is 'b' ($80) as before, so add a lower one first.
    repo.failReads = false;
    await repo.add(_check('p', 65, 60));
    await repo.add(_check('e', 0, 85));
    await pumpEventQueue();
    final ids = c.read(watchChecksProvider(_id)).value!.map((x) => x.id);
    expect(ids.last, 'e');
    expect(ids, contains('p'));
  });

  test(
    'B71 no emission shows the stale D while the re-read is in flight',
    () async {
      final repo = _CountingRepo([
        _check('first', 100, 200),
        _check('c70', 70, 80),
        _check('c65', 65, 95),
        for (var d = 50; d >= 5; d -= 5) _check('w$d', d, 120),
        _check('c1', 1, 100),
      ])..slowReads = const Duration(milliseconds: 50);
      final c = _container(repo);
      final emissions = <List<Check>>[];
      c.listen(watchChecksProvider(_id), (_, next) {
        final v = next.value;
        if (v != null) emissions.add(v);
      }, fireImmediately: true);
      await c.read(watchChecksProvider(_id).future);
      await pumpEventQueue();
      emissions.clear();

      await repo.add(_check('c0', 0, 90));
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(emissions, isNotEmpty);
      for (final e in emissions) {
        expect(e.last.id, 'c0');
        expect(DealScore.from(e, testNow).why(), isNot(contains('100 days')));
        expect(DealScore.from(e, testNow).why(), contains('70 days'));
      }
    },
  );
}
