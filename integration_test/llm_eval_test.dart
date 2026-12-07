// On-device eval (T08 criterion 11). Not run in CI. The owner runs:
//   flutter test integration_test/llm_eval_test.dart -d emulator-5554
// It downloads the model once if needed (any network), then prints one
// line per request and the totals. Copy the summary into the T08 PR.
// Everything runs on the phone; nothing here sends request text anywhere.
// ignore_for_file: avoid_print

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/data/repositories/ai_repository.dart';
import 'package:lookout/data/services/edge_llm_service.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/model_status.dart';

import 'llm_eval_data.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Tier 1/2 eval on eval_requests', (tester) async {
    // Debug builds only (B53): print the first 300 characters of each raw
    // model reply so a format mismatch is visible. Debug logcat / test
    // console only (synthetic eval data); never sent off the device.
    EdgeLlmService.debugRawOutput = print;
    addTearDown(() => EdgeLlmService.debugRawOutput = null);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ai = c.read(aiRepositoryProvider);
    var status = await ai.modelStatus();
    print('model: ${status.modelName} ${status.state.name}');
    if (status.state == ModelState.notInstalled) {
      status = await ai.downloadModel(wifiOnly: false);
      print('download: ${status.state.name} ${status.issue?.name ?? ''}');
    }
    if (status.pinReport != null) print('PIN ${status.pinReport}');
    expect(status.state, ModelState.ready, reason: 'model not ready');

    final ms = <int>[];
    var exact = 0, partial = 0, usedModel = 0, modelFilled = 0, decided = 0;
    for (final (i, e) in llmEvalRequests.indexed) {
      final want = e['expect']! as Map<String, Object?>;
      final sw = Stopwatch()..start();
      final r = await ai.draftWatch(
        e['request']! as String,
        link: e['link'] as String?,
      );
      sw.stop();
      ms.add(sw.elapsedMilliseconds);
      final type = r.card.type?.name;
      final kind = r.card.conditionKind?.name;
      final hits =
          (type == want['type'] ? 1 : 0) +
          (kind == want['condition_kind'] ? 1 : 0);
      final verdict = hits == 2 ? 'exact' : (hits == 1 ? 'partial' : 'miss');
      if (hits == 2) exact++;
      if (hits == 1) partial++;
      if (r is DraftFilled && r.usedModel) usedModel++;
      // Option (c): the model's own answer chose the type or kind.
      if (r is DraftFilled && r.modelDecided) decided++;
      // usedModel means the model was asked; filled means it changed the
      // Tier 0 card (a field the parser left blank now has a value).
      final tier0 = IntentParser.parse(
        e['request']! as String,
        link: e['link'] as String?,
      ).card;
      final filled = tier0 != r.card;
      if (filled) modelFilled++;
      print(
        'EVAL ${i + 1} $verdict ${sw.elapsedMilliseconds}ms '
        'type=$type kind=$kind (want ${want['type']}/${want['condition_kind']}) '
        'filled=$filled',
      );
    }
    final sorted = [...ms]..sort();
    int pct(double p) => sorted[((sorted.length - 1) * p).round()];
    final n = llmEvalRequests.length;
    print(
      'EVAL SUMMARY n=$n exact=$exact partial=$partial '
      'miss=${n - exact - partial} usedModel=$usedModel '
      'modelFilled=$modelFilled modelDecided=$decided '
      'p50=${pct(0.5)}ms p95=${pct(0.95)}ms first=${ms.first}ms',
    );
  }, timeout: const Timeout(Duration(minutes: 30)));
}
