import 'dart:async';

import 'package:lookout/data/services/llm_engine.dart';
import 'package:lookout/data/services/model_catalog.dart';

/// A scripted [LlmEngine]. Each [generate] pops the next entry of
/// [replies]: an [EngineReply] is returned, a [Duration] waits that long
/// first (to hit the timeout) and then answers with the next entry,
/// anything else is thrown.
class FakeLlmEngine implements LlmEngine {
  FakeLlmEngine([List<Object?> replies = const []]) : replies = [...replies];

  final List<Object?> replies;
  final List<EngineRequest> requests = [];
  final List<String> events = [];

  /// When set, [load] throws it.
  Object? loadError;

  /// When set, [load] waits this long before it finishes, like a native
  /// load that ignores the caller's timeout and still sets the model.
  Duration? loadDelay;
  int running = 0;
  int maxRunning = 0;

  ModelFile? _loaded;

  @override
  ModelFile? get loaded => _loaded;

  @override
  Future<void> load(ModelFile file, String path) async {
    events.add('load ${file.tier.name}');
    final e = loadError;
    if (e != null) throw e;
    final delay = loadDelay;
    if (delay != null) await Future<void>.delayed(delay);
    _loaded = file;
    if (delay != null) events.add('loaded ${file.tier.name}');
  }

  @override
  Future<EngineReply> generate(EngineRequest request) async {
    requests.add(request);
    running++;
    if (running > maxRunning) maxRunning = running;
    try {
      await Future<void>.delayed(Duration.zero);
      var next = replies.isEmpty ? null : replies.removeAt(0);
      if (next is Duration) {
        await Future<void>.delayed(next);
        next = replies.isEmpty ? null : replies.removeAt(0);
      }
      if (next == null) return const EngineText('');
      if (next is EngineReply) return next;
      throw next;
    } finally {
      running--;
    }
  }

  @override
  Future<void> stop() async => events.add('stop');

  @override
  Future<void> close() async {
    if (_loaded != null) events.add('close');
    _loaded = null;
  }
}
