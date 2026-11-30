import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/repositories/fake_ai_repository.dart';
import 'package:lookout/data/services/fake_llm_service.dart';
import 'package:lookout/data/services/llm_service.dart';
import 'package:lookout/domain/models/model_status.dart';

const _downloading = ModelStatus(ModelState.downloading, progress: 0.5);
const _ready = ModelStatus(ModelState.ready, modelName: 'FunctionGemma 270M');

void main() {
  group('Settings model API (interface lock with T11)', () {
    test('no model: one notInstalled status, download does nothing', () async {
      final repo = CascadeAiRepository(const UnavailableLlmService());
      expect(await repo.modelStatusChanges().toList(), [
        const ModelStatus(ModelState.notInstalled),
      ]);
      final s = await repo.downloadModel(wifiOnly: true);
      expect(s.state, ModelState.notInstalled);
    });

    test('cascade passes status changes and the Wi-Fi flag through', () async {
      final llm = FakeLlmService(
        modelStatus: const ModelStatus(ModelState.notInstalled),
        downloadResult: _ready,
      );
      final repo = CascadeAiRepository(llm);
      final seen = <ModelStatus>[];
      final sub = repo.modelStatusChanges().listen(seen.add);
      await pumpEventQueue();
      llm.modelStatus = _downloading;
      final end = await repo.downloadModel(wifiOnly: false);
      await pumpEventQueue();
      await sub.cancel();
      expect(llm.downloadCalls, [false]);
      expect(end, _ready);
      expect(seen.map((s) => s.state), [
        ModelState.notInstalled,
        ModelState.downloading,
        ModelState.ready,
      ]);
    });

    test('a failing service gives an error status, never throws', () async {
      final repo = CascadeAiRepository(_ThrowingLlm());
      expect(
        (await repo.modelStatusChanges().toList()).single.state,
        ModelState.error,
      );
      expect(
        (await repo.downloadModel(wifiOnly: true)).state,
        ModelState.error,
      );
    });

    test(
      'FakeAiRepository emits on status set and records downloads',
      () async {
        final repo = FakeAiRepository(downloadResult: _ready);
        final first = repo.modelStatusChanges().take(2).toList();
        await pumpEventQueue();
        repo.status = _downloading;
        expect((await first).last, _downloading);
        expect(await repo.downloadModel(wifiOnly: true), _ready);
        expect(repo.downloadCalls, [true]);
      },
    );
  });
}

class _ThrowingLlm extends UnavailableLlmService {
  @override
  Stream<ModelStatus> statusChanges() => Stream.error(StateError('x'));

  @override
  Future<ModelStatus> download({required bool wifiOnly}) =>
      Future.error(StateError('x'));
}
