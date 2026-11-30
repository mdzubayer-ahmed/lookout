import 'dart:async';

/// The first event of [stream]. Cancels without waiting for the cancel to
/// finish, so a repository's stream teardown never delays a check.
Future<T> firstValue<T>(Stream<T> stream) {
  final done = Completer<T>();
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
  return done.future.whenComplete(() {
    unawaited(sub.cancel());
  });
}
