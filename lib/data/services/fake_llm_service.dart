import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';
import 'llm_service.dart';

/// One call the fake recorded.
typedef LlmCall = ({
  String request,
  String? link,
  Set<CardField> ask,
  String? previousError,
});

/// A scripted [LlmService] for tests and demos. Each call to
/// [fillWatchCard] pops the next entry of [answers]; an entry that is a
/// `Map` is returned, `null` is "no answer", anything else is thrown.
class FakeLlmService implements LlmService {
  FakeLlmService({
    this.modelStatus = const ModelStatus(ModelState.ready),
    List<Object?> answers = const [],
  }) : answers = [...answers];

  ModelStatus modelStatus;
  final List<Object?> answers;
  final List<LlmCall> calls = [];

  @override
  Future<ModelStatus> status() async => modelStatus;

  @override
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
  }) async {
    calls.add((
      request: request,
      link: link,
      ask: ask,
      previousError: previousError,
    ));
    if (answers.isEmpty) return null;
    final next = answers.removeAt(0);
    if (next == null) return null;
    if (next is Map<String, Object?>) return next;
    throw next;
  }
}
