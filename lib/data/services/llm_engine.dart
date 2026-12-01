import 'model_catalog.dart';

/// The one tool a request may call, as a JSON-schema object.
class EngineTool {
  const EngineTool({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, Object?> parameters;
}

/// One generation. Sampling is greedy and fixed (ADR-0001, ADR-0008):
/// since flutter_edge_ai 2.2.0 unset sampling comes from the model file, so
/// the adapter always passes these values.
class EngineRequest {
  const EngineRequest({
    required this.system,
    required this.user,
    required this.tool,
    this.maxOutputTokens = 128,
  });

  static const double temperature = 0;
  static const int topK = 1;
  static const int randomSeed = 0;

  /// The whole context window (prompt + reply).
  static const int maxTokens = 1024;

  final String system;

  /// The user turn. Page text appears here only inside a quoted data block.
  final String user;
  final EngineTool tool;
  final int maxOutputTokens;
}

/// What the engine answered.
sealed class EngineReply {
  const EngineReply();
}

class EngineToolCall extends EngineReply {
  const EngineToolCall(this.name, this.args);
  final String name;
  final Map<String, Object?> args;
}

class EngineText extends EngineReply {
  const EngineText(this.text);
  final String text;
}

/// The on-device inference engine behind [EdgeLlmService]. The real one is
/// `FlutterEdgeEngine` (edge_engine.dart, the only file that imports
/// flutter_edge_ai); tests use a scripted fake. Implementations hold at
/// most one model in memory.
abstract class LlmEngine {
  /// The file that is loaded now, or null.
  ModelFile? get loaded;

  /// Loads [file] from the verified local [path], closing any other model
  /// first. Throws when the engine cannot open it.
  Future<void> load(ModelFile file, String path);

  /// Runs one turn on the loaded model. Throws on engine errors.
  Future<EngineReply> generate(EngineRequest request);

  /// Stops a running [generate] (after a timeout).
  Future<void> stop();

  /// Frees the loaded model. Safe to call when nothing is loaded.
  Future<void> close();
}
