import 'dart:async';

import 'package:lookout/data/repositories/fake_watch_repository.dart';
import 'package:lookout/domain/models/watch.dart';

/// A watch repository whose watchOne never emits ([hang]) or closes at once.
class SilentWatchRepository extends FakeWatchRepository {
  SilentWatchRepository({required super.checks, this.hang = false});
  final bool hang;

  @override
  Stream<Watch?> watchOne(String id) =>
      hang ? StreamController<Watch?>().stream : const Stream.empty();
}
