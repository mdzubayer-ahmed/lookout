import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/edge_engine.dart';

void main() {
  test('settle gives up on a load that never completes', () async {
    final never = Completer<void>().future;
    await FlutterEdgeEngine.settle(
      never,
      cap: const Duration(milliseconds: 50),
    ).timeout(const Duration(seconds: 2));
  });

  test('settle ignores the error of an earlier load', () async {
    await FlutterEdgeEngine.settle(Future<void>.error(StateError('x')));
  });
}
