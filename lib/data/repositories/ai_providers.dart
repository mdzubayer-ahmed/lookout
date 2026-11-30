import 'dart:ffi' show Abi;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/model_status.dart';
import '../services/edge_engine.dart';
import '../services/edge_llm_service.dart';
import '../services/llm_service.dart';
import '../services/model_catalog.dart';
import '../services/model_downloader.dart';
import '../services/model_platform.dart';
import 'ai_repository.dart';
import 'cascade_ai_repository.dart';

/// The model files for this phone (D5, D29).
final modelCatalogProvider = Provider<ModelCatalog>(
  (ref) => ModelCatalog.forAbi(Abi.current()),
);

/// The on-device model. On Android x86_64/arm64 this is [EdgeLlmService];
/// anywhere else (tests, desktop, other ABIs) the status is unsupported
/// and Tier 0 does the work. The engine is created lazily on the first model call, on the UI
/// isolate only: never read this provider in the background isolate.
final llmServiceProvider = Provider<LlmService>((ref) {
  final catalog = ref.watch(modelCatalogProvider);
  if (kIsWeb || !Platform.isAndroid || !catalog.isSupported) {
    // ADR-0008: no model here, so Settings shows "not available".
    return UnavailableLlmService(
      ModelStatus(ModelState.unsupported, modelName: catalog.displayName),
    );
  }
  final service = EdgeLlmService(
    catalog: catalog,
    downloader: ModelDownloader(
      http: IoModelHttp(),
      directory: modelBaseDirectory,
      isOnWifi: isOnUnmeteredNetwork,
      wifiChanges: unmeteredNetworkChanges,
    ),
    engine: FlutterEdgeEngine(abi: catalog.abi),
    // Close the model when the app goes to the background (ADR-0008).
    onAppPaused: (onPaused) => AppLifecycleListener(onPause: onPaused).dispose,
    // Tier, ms and outcome only (ADR-0003); not printed in release.
    log: (line) {
      if (!kReleaseMode) debugPrint(line);
    },
  );
  ref.onDispose(service.dispose);
  return service;
});

/// The app's [AiRepository]: Tier 0, then the model for missing fields.
final aiRepositoryProvider = Provider<AiRepository>(
  (ref) => CascadeAiRepository(ref.watch(llmServiceProvider)),
);
