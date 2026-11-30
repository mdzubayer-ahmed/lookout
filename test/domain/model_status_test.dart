import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/domain/models/model_status.dart';

void main() {
  const base = ModelStatus(
    ModelState.error,
    modelName: 'FunctionGemma 270M',
    progress: 0.4,
    sizeBytes: 284000000,
    issue: ModelIssue.network,
    pinReport: 'f sha256=00',
  );

  test('copyWith with no arguments is equal', () {
    expect(base.copyWith(), base);
  });

  test('copyWith replaces and clears fields', () {
    final s = base.copyWith(
      state: ModelState.downloading,
      progress: () => 0.9,
      issue: () => null,
      pinReport: () => null,
    );
    expect(s.state, ModelState.downloading);
    expect(s.progress, 0.9);
    expect(s.issue, isNull);
    expect(s.pinReport, isNull);
    expect(s.modelName, base.modelName);
    expect(s.sizeBytes, base.sizeBytes);
    expect(s.sizeLabel, '284 MB');
  });
}
