import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/board_providers.dart';
import 'package:lookout/data/repositories/check_runner_providers.dart';
import 'package:lookout/data/repositories/fake_source_repository.dart';
import 'package:lookout/domain/models/board_target.dart';
import 'package:lookout/domain/models/condition.dart';
import 'package:lookout/domain/models/enums.dart';
import 'package:lookout/domain/models/locator.dart';
import 'package:lookout/domain/models/source_read.dart';

/// D9: a board check has no value only when it is out of stock, so an
/// in-stock reading without a price is "could not read", never saved.
void main() {
  final target = BoardTarget(
    id: 't',
    boardId: 'b',
    title: 'Stock item',
    type: WatchType.stock,
    sourceUrl: 'https://s.example/i',
    sourceKind: SourceKind.jsonld,
    locator: const Locator(path: 'x'),
    condition: const Condition(kind: ConditionKind.backInStock),
    createdAt: DateTime.utc(2026),
  );

  Future<BoardReading> read(SourceRead answer) {
    final source = FakeSourceRepository()..reads[target.sourceUrl] = answer;
    final container = ProviderContainer(
      overrides: [runnerSourceProvider.overrideWithValue(source)],
    );
    addTearDown(container.dispose);
    return container.read(boardValueReaderProvider)(target, const []);
  }

  test('in stock without a price is BoardValueLost', () async {
    await expectLater(
      read(const ValueRead(inStock: true)),
      throwsA(isA<BoardValueLost>()),
    );
  });

  test('out of stock without a price is a saved reading', () async {
    final r = await read(const ValueRead(inStock: false));
    expect(r.value, isNull);
    expect(r.inStock, isFalse);
  });

  test('a price is a reading', () async {
    final r = await read(const ValueRead(value: 12.5, inStock: true));
    expect(r.value, 12.5);
  });
}
