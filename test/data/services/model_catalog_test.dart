import 'dart:ffi' show Abi;

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/model_catalog.dart';

void main() {
  test('x86_64 gets FunctionGemma .task only (D5)', () {
    final c = ModelCatalog.forAbi(Abi.androidX64);
    expect(c.isSupported, isTrue);
    expect(c.files, [ModelCatalog.functionGemma]);
    expect(c.files.single.format, ModelFormat.task);
    expect(c.fileFor(ModelTier.tier2), isNull);
    expect(c.displayName, 'FunctionGemma 270M');
  });

  test('arm64 gets FunctionGemma and Qwen3 0.6B (D29)', () {
    final c = ModelCatalog.forAbi(Abi.androidArm64);
    expect(c.files, [ModelCatalog.functionGemma, ModelCatalog.qwen3]);
    expect(c.fileFor(ModelTier.tier2)!.format, ModelFormat.litertlm);
    expect(c.displayName, 'Qwen3 0.6B');
    // Under the 700 MB on-disk budget (ADR-0001).
    expect(c.totalBytes, lessThan(700000000));
  });

  test('other ABIs are unsupported', () {
    for (final abi in [Abi.androidArm, Abi.linuxX64, Abi.iosArm64]) {
      expect(ModelCatalog.forAbi(abi).isSupported, isFalse);
    }
  });

  test('every entry has an https huggingface URL, a size and a hash pin '
      'or an explicit null', () {
    for (final f in [ModelCatalog.functionGemma, ModelCatalog.qwen3]) {
      final u = Uri.parse(f.url);
      expect(u.scheme, 'https');
      expect(u.host, 'huggingface.co');
      expect(u.pathSegments.last, f.fileName);
      expect(f.sizeBytes, greaterThan(100000000));
      final pin = f.sha256;
      if (pin != null) expect(pin, matches(RegExp(r'^[0-9a-f]{64}$')));
    }
    // Recorded in ADR-0008: Qwen3 is pinned, FunctionGemma is not yet.
    expect(ModelCatalog.qwen3.isPinned, isTrue);
    expect(ModelCatalog.functionGemma.isPinned, isFalse);
  });
}
