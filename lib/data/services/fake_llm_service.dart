import 'dart:async';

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
    ModelStatus modelStatus = const ModelStatus(ModelState.ready),
    List<Object?> answers = const [],
    this.downloadResult,
  }) : answers = [...answers],
       _status = modelStatus;

  ModelStatus _status;
  final _changes = StreamController<ModelStatus>.broadcast();

  /// The status [status] returns; setting it emits on [statusChanges].
  ModelStatus get modelStatus => _status;
  set modelStatus(ModelStatus value) {
    _status = value;
    _changes.add(value);
  }

  final List<Object?> answers;
  final List<LlmCall> calls = [];

  /// What [download] ends with; null keeps the current status.
  ModelStatus? downloadResult;

  /// The `wifiOnly` of every [download] call.
  final List<bool> downloadCalls = [];

  @override
  Future<ModelStatus> status() async => _status;

  @override
  Stream<ModelStatus> statusChanges() async* {
    yield _status;
    yield* _changes.stream;
  }

  @override
  Future<ModelStatus> download({required bool wifiOnly}) async {
    downloadCalls.add(wifiOnly);
    final result = downloadResult;
    if (result != null) modelStatus = result;
    return _status;
  }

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
