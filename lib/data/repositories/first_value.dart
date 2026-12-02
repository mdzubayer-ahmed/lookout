import 'dart:async';

/// The longest the app waits for the first value of a repository stream.
const firstValueTimeout = Duration(seconds: 15);

/// Cancels [sub] without waiting and without letting a failing cancel future
/// (for example a Firestore teardown error) escape as an uncaught zone error,
/// which would also crash the background isolate. The error is irrelevant: the
/// caller already has its answer.
void _cancelQuietly(StreamSubscription<Object?> sub) {
  unawaited(sub.cancel().then<void>((_) {}, onError: (Object _) {}));
}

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
    _cancelQuietly(sub);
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
        final s = sub;
        if (s != null) _cancelQuietly(s);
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
      // close() after the timeout also runs this; a failing source cancel
      // must not surface as an uncaught error there.
      return sub?.cancel().then<void>((_) {}, onError: (Object _) {});
    },
  );
  return out.stream;
}
