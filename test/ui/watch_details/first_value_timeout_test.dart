import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/first_value.dart';
import 'package:lookout/data/repositories/repository_providers.dart';
import 'package:lookout/ui/watch_details/view_models/watch_details_view_model.dart';

import '../../helpers/silent_watch_repository.dart';
import '../../helpers/watch_fakes.dart';

void main() {
  late WatchFakes fakes;
  setUp(() => fakes = WatchFakes());

  ProviderContainer make(SilentWatchRepository repo) {
    final c = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(fakes.auth),
        clockProvider.overrideWithValue(() => fakes.now),
        checkRepositoryProvider.overrideWithValue(fakes.checks),
        watchRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('a never-emitting watchOne ends in the error state after 15 s', () {
    fakeAsync((async) {
      final c = make(SilentWatchRepository(checks: fakes.checks, hang: true));
      final provider = watchDetailsViewModelProvider('w1');
      c.listen(provider, (_, _) {});
      async.elapse(const Duration(seconds: 14));
      expect(c.read(provider).phase, DetailsPhase.loading);
      async.elapse(const Duration(seconds: 2));
      expect(c.read(provider).phase, DetailsPhase.error);

      // Retry starts a fresh bounded wait and ends in the error again.
      c.read(provider.notifier).retry();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 16));
      expect(c.read(provider).phase, DetailsPhase.error);
    });
  });

  test('a stream that closes without a value is the same error', () {
    fakeAsync((async) {
      final c = make(SilentWatchRepository(checks: fakes.checks));
      final provider = watchDetailsViewModelProvider('w1');
      c.listen(provider, (_, _) {});
      async.elapse(const Duration(seconds: 1));
      expect(c.read(provider).phase, DetailsPhase.error);
    });
  });

  test('boundFirst times only the first value', () {
    fakeAsync((async) {
      final src = StreamController<int>();
      final got = <Object>[];
      boundFirst(
        src.stream,
        firstWatchTimeout,
      ).listen(got.add, onError: got.add);
      async.elapse(const Duration(seconds: 10));
      src.add(1);
      async.elapse(const Duration(minutes: 5));
      src.add(2);
      async.flushMicrotasks();
      expect(got, [1, 2]);
    });
  });

  test('cancelling during the wait cancels the timer and the source', () {
    fakeAsync((async) {
      final src = StreamController<int>();
      final sub = boundFirst(src.stream, firstWatchTimeout).listen((_) {});
      async.elapse(const Duration(seconds: 5));
      sub.cancel();
      async.flushMicrotasks();
      expect(src.hasListener, isFalse);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('a null value is passed on as a value, not a timeout error', () {
    fakeAsync((async) {
      final src = StreamController<Object?>();
      final out = boundFirst<Object?>(src.stream, firstWatchTimeout);
      final got = <Object?>[];
      out.listen(got.add);
      src.add(null);
      async.elapse(const Duration(minutes: 1));
      expect(got, [null]);
    });
  });
}
