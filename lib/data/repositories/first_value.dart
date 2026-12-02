import 'dart:async';

/// The longest the app waits for the first value of a repository stream.
const firstValueTimeout = Duration(seconds: 15);

/// The first event of [stream]. Cancels without waiting for the cancel to
/// finish, so a repository's stream teardown never delays a check.
///
/// With [within], no event in that time throws a [TimeoutException] and the
/// subscription is cancelled (a plain `.timeout` on the result would leave it
/// listening). A stream error is rethrown; a stream that closes empty throws
/// a [StateError].
Future<T> firstValue<T>(Stream<T> stream, {Duration? within}) {
  final done = Completer<T>();
  Timer? timer;
  late final StreamSubscription<T> sub;
  sub = stream.listen(
    (value) {
      if (!done.isCompleted) done.complete(value);
    },
    onError: (Object error, StackTrace stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    },
    onDone: () {
      if (!done.isCompleted) done.completeError(StateError('no value'));
    },
  );
  if (within != null) {
    timer = Timer(within, () {
      if (!done.isCompleted) {
        done.completeError(TimeoutException('No first value', within));
      }
    });
  }
  return done.future.whenComplete(() {
    timer?.cancel();
    unawaited(sub.cancel());
  });
}

/// [source], with only the FIRST value bounded by [limit]: no value in time
/// (or a source that closes empty) is a [TimeoutException]. Later events are
/// never timed. Pause and resume reach the source; cancelling the listener
/// cancels the timer and the source.
Stream<T> boundFirst<T>(Stream<T> source, Duration limit) {
  late final StreamController<T> out;
  StreamSubscription<T>? sub;
  Timer? timer;
  var gotFirst = false;
  out = StreamController<T>(
    onListen: () {
      timer = Timer(limit, () {
        out.addError(TimeoutException('No first value', limit));
        sub?.cancel();
        out.close();
      });
      sub = source.listen(
        (v) {
          gotFirst = true;
          timer?.cancel();
          out.add(v);
        },
        onError: (Object e, StackTrace st) {
          timer?.cancel();
          out.addError(e, st);
        },
        onDone: () {
          timer?.cancel();
          // Closed with no value at all: the same "no connection" error.
          if (!gotFirst) out.addError(TimeoutException('No first value'));
          out.close();
        },
      );
    },
    onPause: () => sub?.pause(),
    onResume: () => sub?.resume(),
    onCancel: () {
      timer?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}
