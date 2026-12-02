import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/first_value.dart';

void main() {
  const limit = Duration(seconds: 15);

  group('firstValue within a limit', () {
    test('a value in time is returned and the source is cancelled', () {
      fakeAsync((async) {
        final src = StreamController<int>();
        int? got;
        firstValue(src.stream, within: limit).then((v) => got = v);
        src.add(7);
        async.flushMicrotasks();
        expect(got, 7);
        expect(src.hasListener, isFalse);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('no value in 15 s is a TimeoutException and cancels the source', () {
      fakeAsync((async) {
        final src = StreamController<int>();
        Object? err;
        firstValue(src.stream, within: limit).catchError((Object e) {
          err = e;
          return 0;
        });
        async.elapse(const Duration(seconds: 14));
        expect(err, isNull);
        async.elapse(const Duration(seconds: 2));
        expect(err, isA<TimeoutException>());
        expect(src.hasListener, isFalse);
      });
    });

    test('a stream that closes empty is an error', () {
      fakeAsync((async) {
        final src = StreamController<int>()..close();
        Object? err;
        firstValue(src.stream, within: limit).catchError((Object e) {
          err = e;
          return 0;
        });
        async.flushMicrotasks();
        expect(err, isA<StateError>());
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a stream error is rethrown', () {
      fakeAsync((async) {
        final src = StreamController<int>();
        Object? err;
        firstValue(src.stream, within: limit).catchError((Object e) {
          err = e;
          return 0;
        });
        src.addError(const FormatException('x'));
        async.flushMicrotasks();
        expect(err, isA<FormatException>());
      });
    });

    test('a null value is a value', () {
      fakeAsync((async) {
        final src = StreamController<int?>();
        var done = false;
        int? got = 1;
        firstValue(src.stream, within: limit).then((v) {
          got = v;
          done = true;
        });
        src.add(null);
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(got, isNull);
      });
    });
  });

  group('boundFirst', () {
    test('closing empty is a TimeoutException', () {
      fakeAsync((async) {
        final src = StreamController<int>()..close();
        final errs = <Object>[];
        boundFirst(src.stream, limit).listen((_) {}, onError: errs.add);
        async.flushMicrotasks();
        expect(errs.single, isA<TimeoutException>());
      });
    });

    test('a source error is forwarded', () {
      fakeAsync((async) {
        final src = StreamController<int>();
        final errs = <Object>[];
        boundFirst(src.stream, limit).listen((_) {}, onError: errs.add);
        src.addError(const FormatException('x'));
        async.flushMicrotasks();
        expect(errs.single, isA<FormatException>());
      });
    });

    test('pause and resume reach the source subscription', () {
      fakeAsync((async) {
        final src = StreamController<int>();
        final sub = boundFirst(src.stream, limit).listen((_) {});
        async.flushMicrotasks();
        expect(src.isPaused, isFalse);
        sub.pause();
        async.flushMicrotasks();
        expect(src.isPaused, isTrue);
        sub.resume();
        async.flushMicrotasks();
        expect(src.isPaused, isFalse);
        sub.cancel();
      });
    });
  });

  group('a cancel that throws never becomes an uncaught error', () {
    StreamController<int> failingCancel() => StreamController<int>(
      onCancel: () => Future<void>.error(StateError('teardown failed')),
    );

    Future<List<Object>> uncaughtDuring(Future<void> Function() body) async {
      final uncaught = <Object>[];
      await runZonedGuarded(() async {
        await body();
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }, (e, _) => uncaught.add(e));
      return uncaught;
    }

    test('firstValue value path', () async {
      final uncaught = await uncaughtDuring(() async {
        final src = failingCancel();
        final f = firstValue(src.stream);
        src.add(1);
        expect(await f, 1);
      });
      expect(uncaught, isEmpty);
    });

    test('firstValue timeout path', () async {
      final uncaught = await uncaughtDuring(() async {
        final src = failingCancel();
        await expectLater(
          firstValue(src.stream, within: const Duration(milliseconds: 5)),
          throwsA(isA<TimeoutException>()),
        );
      });
      expect(uncaught, isEmpty);
    });

    test('boundFirst timeout path', () async {
      final uncaught = await uncaughtDuring(() async {
        final src = failingCancel();
        final errs = <Object>[];
        boundFirst(
          src.stream,
          const Duration(milliseconds: 5),
        ).listen((_) {}, onError: errs.add);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(errs.single, isA<TimeoutException>());
      });
      expect(uncaught, isEmpty);
    });
  });

  group('boundFirst consumer cancel', () {
    test('cancelling before the first value cancels timer and source', () {
      fakeAsync((async) {
        var sourceCancelled = false;
        final src = StreamController<int>(
          onCancel: () => sourceCancelled = true,
        );
        final events = <int>[];
        final errs = <Object>[];
        final sub = boundFirst(
          src.stream,
          limit,
        ).listen(events.add, onError: errs.add);
        async.elapse(const Duration(seconds: 5));
        sub.cancel();
        async.flushMicrotasks();
        expect(sourceCancelled, isTrue);
        expect(async.pendingTimers, isEmpty);
        async.elapse(limit * 2);
        expect(events, isEmpty);
        expect(errs, isEmpty);
      });
    });
  });
}
