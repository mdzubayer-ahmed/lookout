import 'dart:ffi' show Abi;

import 'package:flutter_test/flutter_test.dart';

import 'dart:io';

import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/data/services/model_downloader.dart';

import '../../helpers/fake_model_http.dart';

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
    // ADR-0008: both models are pinned to a revision and a SHA-256.
    expect(ModelCatalog.qwen3.isPinned, isTrue);
    expect(ModelCatalog.functionGemma.isPinned, isTrue);
  });

  test('every catalog file is pinned to a revision, and a release build '
      'refuses an unpinned file before any request', () async {
    final all = {
      ...ModelCatalog.forAbi(Abi.androidX64).files,
      ...ModelCatalog.forAbi(Abi.androidArm64).files,
    };
    final unpinned = [
      for (final f in all)
        if (!f.isPinned) f.fileName,
    ];
    expect(unpinned, isEmpty);
    for (final f in all) {
      expect(f.url, isNot(contains('/resolve/main/')), reason: f.fileName);
    }

    // An unpinned file (e.g. a future catalog entry) is refused in release.
    const unpinnedFile = ModelFile(
      name: 'Unpinned test model',
      tier: ModelTier.tier1,
      format: ModelFormat.task,
      url: 'https://huggingface.co/x/y/resolve/main/unpinned.task',
      fileName: 'unpinned.task',
      sizeBytes: 10,
      sha256: null,
    );

    final tmp = Directory.systemTemp.createTempSync('lookout_pin_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final http = FakeModelHttp({unpinnedFile.url: List.filled(10, 1)});
    final release = ModelDownloader(
      http: http,
      directory: () async => tmp,
      isOnWifi: () async => true,
      allowUnpinned: false,
    );
    final r = await release.download([unpinnedFile], wifiOnly: false);
    expect(r.result, DownloadResult.checksum);
    expect(http.requests, isEmpty);

    // A file left by a debug build is never ready in release.
    final dir = Directory('${tmp.path}/models')..createSync();
    final bytes = List.filled(10, 1);
    File('${dir.path}/unpinned.task').writeAsBytesSync(bytes);
    File('${dir.path}/unpinned.task.sha256')
        .writeAsStringSync('${sha256Hex(bytes)} 10');
    final local = await release.inspect([unpinnedFile]);
    expect(local.verified, isEmpty);
  });
}
