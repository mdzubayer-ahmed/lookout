import '../../domain/intent_parser.dart';
import '../../domain/models/model_status.dart';
import 'ai_repository.dart';

/// An in-memory [AiRepository] for tests and demos. Without a scripted
/// [next] it answers with Tier 0 only, like the app does with no model.
class FakeAiRepository implements AiRepository {
  FakeAiRepository({
    this.latency = Duration.zero,
    this.status = const ModelStatus(ModelState.notInstalled),
  });

  final Duration latency;
  ModelStatus status;

  /// The next answer. Set [failWith] instead to make the call throw.
  DraftResult? next;
  Object? failWith;

  /// Every call, so tests can check what the screen asked for.
  final List<({String request, String? link})> calls = [];

  @override
  Future<ModelStatus> modelStatus() async => status;

  @override
  Future<DraftResult> draftWatch(String request, {String? link}) async {
    calls.add((request: request, link: link));
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
    return next ??
        DraftFilled(
          IntentParser.parse(request, link: link).card,
          quickRulesOnly: !status.isReady,
        );
  }
}
