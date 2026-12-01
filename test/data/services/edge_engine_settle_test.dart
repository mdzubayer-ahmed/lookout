import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/edge_engine.dart';

void main() {
  test('settle throws for a load that never completes', () async {
    final never = Completer<void>().future;
    // Throws instead of letting _load run next to the hung load.
    await expectLater(
      FlutterEdgeEngine.settle(never, cap: const Duration(milliseconds: 50)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('settle ignores the error of an earlier load', () async {
    await FlutterEdgeEngine.settle(Future<void>.error(StateError('x')));
  });
}
