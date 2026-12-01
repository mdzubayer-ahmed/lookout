import 'dart:ffi' show Abi;

import 'package:flutter/foundation.dart' show visibleForTesting;

/// Which engine reads a model file (ADR-0001, ADR-0008).
enum ModelFormat {
  /// MediaPipe `.task`: CPU on x86_64 and arm64.
  task,

  /// LiteRT-LM `.litertlm`: arm64-v8a only, Android minSdk 30.
  litertlm,
}

/// Tier 1 fills every card; Tier 2 is asked once when Tier 1 fails.
enum ModelTier { tier1, tier2 }

/// One downloadable model file with its pin (ADR-0008).
class ModelFile {
  const ModelFile({
    required this.name,
    required this.tier,
    required this.format,
    required this.url,
    required this.fileName,
    required this.sizeBytes,
    required this.sha256,
  });

  /// Shown in Settings: "FunctionGemma 270M".
  final String name;
  final ModelTier tier;
  final ModelFormat format;

  /// Pinned https URL.
  final String url;

  /// Name on disk under the app's support folder.
  final String fileName;

  /// Exact when [sha256] is set; an estimate otherwise.
  final int sizeBytes;

  /// Lower-case hex SHA-256, or null when no pin has been recorded yet.
  /// With null the downloader stores the computed hash and reports it in
  /// `ModelStatus.pinReport` so the owner can pin it.
  final String? sha256;

  bool get isPinned => sha256 != null;
}

/// The model files for this phone's ABI (D5, D29).
class ModelCatalog {
  const ModelCatalog._(this.abi, this.files, this.displayName);

  /// A catalog with test files (fake engine tests).
  @visibleForTesting
  const ModelCatalog.test(this.abi, this.files, this.displayName);

  /// x86_64 -> FunctionGemma only. arm64 -> FunctionGemma + Qwen3 0.6B.
  /// Anything else -> no model (unsupported).
  factory ModelCatalog.forAbi(Abi abi) {
    if (abi == Abi.androidX64) {
      return ModelCatalog._(abi, const [functionGemma], functionGemma.name);
    }
    if (abi == Abi.androidArm64) {
      return ModelCatalog._(abi, const [functionGemma, qwen3], qwen3.name);
    }
    return ModelCatalog._(abi, const [], functionGemma.name);
  }

  /// FunctionGemma 270M int8, ekv1024, MediaPipe `.task`. URL from the
  /// flutter_edge_ai 2.8.0 example catalog (`needsAuth: false`).
  /// Pinned 2026-12-01 from the owner's `curl -sI` on the resolve URL:
  /// X-Repo-Commit (revision), X-Linked-Size and X-Linked-ETag (the LFS/Xet
  /// SHA-256 of the file). The eval harness's PIN line confirms it on device
  /// (ADR-0008); a wrong pin fails closed with `checksum`.
  static const functionGemma = ModelFile(
    name: 'FunctionGemma 270M',
    tier: ModelTier.tier1,
    format: ModelFormat.task,
    url: 'https://huggingface.co/sasha-denisov/function-gemma-270M-it/resolve/5576af584d75618cdf0cd07b5e79c6fd9ac0ace5/functiongemma-270M-it.task',
    fileName: 'functiongemma-270M-it.task',
    sizeBytes: 284368375,
    sha256: '1312345025986225edf8a9d3dfc49a2d7dc41dcf6a4420da5f348eff9d0f185a',
  );

  /// Qwen3 0.6B, int4 weights block 32, fp32 activations. Revision, size
  /// and SHA-256 from the flutter_edge_ai_litertlm 1.22.1 generated catalog
  /// (`qwen3-0.6b/dynamic-int4`).
  static const qwen3 = ModelFile(
    name: 'Qwen3 0.6B',
    tier: ModelTier.tier2,
    format: ModelFormat.litertlm,
    url: 'https://huggingface.co/litert-community/Qwen3-0.6B/resolve/e6687177e00897731e7716267eebd4eba0dde7c2/Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm',
    fileName: 'Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm',
    sizeBytes: 344671744,
    sha256: '03e7da1eb1108b50dffaa9bb52cc7bcbad2eb0c66ca990267f480c1e545d2856',
  );

  final Abi abi;

  /// Download order: Tier 1 first.
  final List<ModelFile> files;

  /// The name Settings shows (D29: arm64 shows Qwen3 0.6B).
  final String displayName;

  bool get isSupported => files.isNotEmpty;

  int get totalBytes => files.fold(0, (sum, f) => sum + f.sizeBytes);

  ModelFile? fileFor(ModelTier tier) {
    for (final f in files) {
      if (f.tier == tier) return f;
    }
    return null;
  }
}
