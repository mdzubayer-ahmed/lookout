import 'dart:async';

import '../../domain/intent_parser.dart';
import '../../domain/models/candidate.dart';
import '../../domain/models/model_status.dart';
import 'ai_repository.dart';

/// An in-memory [AiRepository] for tests and demos. Without a scripted
/// [next] it answers with Tier 0 only, like the app does with no model.
class FakeAiRepository implements AiRepository {
  FakeAiRepository({
    this.latency = Duration.zero,
    this._status = const ModelStatus(ModelState.notInstalled),
    this.downloadResult,
  });

  final Duration latency;
  ModelStatus _status;
  final _changes = StreamController<ModelStatus>.broadcast();

  /// Setting it emits on [modelStatusChanges].
  ModelStatus get status => _status;
  set status(ModelStatus value) {
    _status = value;
    _changes.add(value);
  }

  /// What [downloadModel] ends with; null keeps the current status.
  ModelStatus? downloadResult;

  /// The `wifiOnly` of every [downloadModel] call.
  final List<bool> downloadCalls = [];

  /// The next answer. Set [failWith] instead to make the call throw.
  DraftResult? next;
  Object? failWith;

  /// Every call, so tests can check what the screen asked for.
  final List<({String request, String? link})> calls = [];

  @override
  Future<ModelStatus> modelStatus() async => _status;

  @override
  Stream<ModelStatus> modelStatusChanges() async* {
    yield _status;
    yield* _changes.stream;
  }

  @override
  Future<ModelStatus> downloadModel({required bool wifiOnly}) async {
    downloadCalls.add(wifiOnly);
    final result = downloadResult;
    if (result != null) status = result;
    return _status;
  }

  @override
  Future<DraftResult> draftWatch(String request, {String? link}) async {
    calls.add((request: request, link: link));
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    final error = failWith;
    if (error != null) throw error;
    return next ??
        DraftFilled(
          IntentParser.productFallback(
            IntentParser.parse(request, link: link).card,
          ),
          quickRulesOnly: !status.isReady,
        );
  }

  /// What [refind] answers; every call is in [refindCalls].
  int? refindAnswer;
  final List<List<Candidate>> refindCalls = [];

  @override
  Future<int?> refind(
    List<Candidate> candidates, {
    required String oldTitle,
    double? oldValue,
    String oldCurrency = 'CAD',
  }) async {
    refindCalls.add(candidates);
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    return refindAnswer;
  }
}
