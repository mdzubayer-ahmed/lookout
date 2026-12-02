import 'dart:async' show TimeoutException;
import 'dart:ffi' show Abi;

// The only file under lib/ that imports flutter_edge_ai (ADR-0008); the
// package's own ModelCatalog/ModelFile names clash with ours, hence the prefix.
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_edge_ai/flutter_edge_ai.dart' as edge;
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart'
    show LiteRtLmEngine, LiteRtLmLogLevel;
import 'package:flutter_edge_ai_mediapipe/flutter_edge_ai_mediapipe.dart'
    show MediaPipeEngine;

import 'llm_engine.dart';
import 'model_catalog.dart';

/// [LlmEngine] over flutter_edge_ai 2.8.0 (pinned, ADR-0008). Facts this
/// relies on, checked in the 2.8.0 sources:
/// - engines are opt-in in `FlutterEdgeAi.initialize(inferenceEngines:)`;
///   LiteRT-LM is registered on arm64 only (it has no x86_64 library);
/// - `installModel(...).fromFile(path)` registers our verified file in
///   place (no copy, no network), then makes it the active model;
/// - unset sampling comes from the model file since 2.2.0, so greedy
///   values are always passed; `maxTokens` is the whole context;
/// - FunctionGemma on GPU can answer only `<pad>`: CPU for every model;
/// - `ToolChoice.required` is ignored (treated as auto) by FunctionGemma;
/// - FunctionGemma tool properties named `type`, `description`,
///   `properties`, `required` or `nullable` are skipped in the declaration
///   (the template reserves them), so our tool uses `watch_type`;
/// - a `.task` session prepends the system instruction to the first user
///   message, which breaks FunctionGemma's developer turn ([turnFor]).
/// UI isolate only: the plugin uses platform channels and FFI.
class FlutterEdgeEngine implements LlmEngine {
  FlutterEdgeEngine({required this.abi});

  final Abi abi;

  static Future<void>? _initialized;

  edge.InferenceModel? _model;
  edge.InferenceChat? _chat;
  edge.ModelType _type = edge.ModelType.functionGemma;
  ModelFile? _loaded;

  /// Bumped by every [close]. A [load] that finds it changed when the
  /// native load returns was cancelled (timed out and closed by the
  /// caller): it frees that late model instead of keeping it (T14).
  int _epoch = 0;

  /// The last [load] started. A new load waits for it first: the plugin's
  /// model cache may give two loads in flight the same instance, so a late
  /// load must free its model before the next one builds (T14).
  Future<void>? _loading;

  @override
  ModelFile? get loaded => _loaded;

  Future<void> _init() => _initialized ??= () {
    // The plugin and LiteRT-LM logs may carry prompt or model text: off.
    edge.FlutterEdgeAi.logLevel = edge.EdgeAiLogLevel.none;
    return edge.FlutterEdgeAi.initialize(
      maxDownloadRetries: 0,
      inferenceEngines: [
        const MediaPipeEngine(),
        if (abi == Abi.androidArm64)
          const LiteRtLmEngine(nativeLogLevel: LiteRtLmLogLevel.silent),
      ],
    );
  }();

  @override
  Future<void> load(ModelFile file, String path) {
    final previous = _loading ?? Future<void>.value();
    final run = settle(previous).then((_) => _load(file, path));
    // Only a load that really started replaces the one to wait for: after a
    // timeout the old native load is still in flight and stays the one every
    // later load waits for.
    _loading = run.then<void>(
      (_) {},
      onError: (Object e) {
        if (e is TimeoutException) return previous;
      },
    );
    return run;
  }

  /// Waits for an earlier load at most [cap]. An earlier load that failed
  /// lets the next one run. One that has not finished by then throws a
  /// [TimeoutException]: starting [_load] next to it could leave this load
  /// with a model the old one closes (the plugin cache may hand both the
  /// same instance).
  @visibleForTesting
  static Future<void> settle(
    Future<void> previous, {
    Duration cap = const Duration(seconds: 5),
  }) => previous.then<void>((_) {}, onError: (Object _) {}).timeout(cap);

  Future<void> _load(ModelFile file, String path) async {
    await close();
    final epoch = _epoch;
    await _init();
    final type = file.tier == ModelTier.tier1
        ? edge.ModelType.functionGemma
        : edge.ModelType.qwen3;
    final fileType = file.format == ModelFormat.task
        ? edge.ModelFileType.task
        : edge.ModelFileType.litertlm;
    await edge.FlutterEdgeAi.installModel(
      modelType: type,
      fileType: fileType,
    ).fromFile(path).install();
    final model = await edge.FlutterEdgeAi.getActiveModel(
      maxTokens: EngineRequest.maxTokens,
      preferredBackend: edge.PreferredBackend.cpu,
    );
    if (epoch != _epoch) {
      await model.close();
      throw StateError('load cancelled');
    }
    _model = model;
    _type = type;
    _loaded = file;
  }

  @override
  Future<EngineReply> generate(EngineRequest request) async {
    final model = _model;
    if (model == null) throw StateError('no model loaded');
    final turn = turnFor(_loaded, request);
    final chat = await model.openChat(
      temperature: EngineRequest.temperature,
      topK: EngineRequest.topK,
      randomSeed: EngineRequest.randomSeed,
      tools: [
        edge.Tool(
          name: request.tool.name,
          description: request.tool.description,
          parameters: request.tool.parameters,
        ),
      ],
      supportsFunctionCalls: true,
      toolChoice: edge.ToolChoice.required,
      modelType: _type,
      systemInstruction: turn.system,
      maxOutputTokens: request.maxOutputTokens,
    );
    _chat = chat;
    try {
      await chat.addQueryChunk(
        edge.Message.text(text: turn.user, isUser: true),
      );
      final response = await chat.generateChatResponse();
      return switch (response) {
        edge.FunctionCallResponse(:final name, :final args) => EngineToolCall(
          name,
          Map<String, Object?>.from(args),
        ),
        edge.ParallelFunctionCallResponse(:final calls) when calls.isNotEmpty =>
          EngineToolCall(
            calls.first.name,
            Map<String, Object?>.from(calls.first.args),
          ),
        edge.TextResponse(:final token) => EngineText(token),
        _ => const EngineText(''),
      };
    } finally {
      _chat = null;
      await chat.close();
    }
  }

  /// Where the system text goes for [file] (B53). flutter_edge_ai_mediapipe
  /// 1.3.1 prepends `[System: ...]` to the first user message of a `.task`
  /// session, and with tools that first message is core's FunctionGemma
  /// developer turn (`<start_of_turn>developer ...declarations`). The prefix
  /// stops it starting with `<start_of_turn>`, so it was wrapped as a user
  /// turn with a model turn opened after it, and the real request came as a
  /// second user turn inside that model turn: a prompt the model was never
  /// trained on. For a FunctionGemma `.task` the system text is therefore
  /// put at the top of the user turn and no system instruction is passed.
  /// LiteRT-LM (`.litertlm`) takes the system instruction natively.
  @visibleForTesting
  static ({String? system, String user}) turnFor(
    ModelFile? file,
    EngineRequest request,
  ) {
    if (file != null &&
        file.tier == ModelTier.tier1 &&
        file.format == ModelFormat.task) {
      return (system: null, user: '${request.system}\n\n${request.user}');
    }
    return (system: request.system, user: request.user);
  }

  @override
  Future<void> stop() async {
    await _chat?.stopGeneration();
  }

  @override
  Future<void> close() async {
    _epoch++;
    final chat = _chat;
    final model = _model;
    _chat = null;
    _model = null;
    _loaded = null;
    if (chat != null) await chat.close();
    if (model != null) await model.close();
  }
}
