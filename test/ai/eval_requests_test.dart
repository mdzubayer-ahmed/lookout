import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_repository.dart';
import 'package:lookout/data/repositories/cascade_ai_repository.dart';
import 'package:lookout/data/services/edge_llm_service.dart';
import 'package:lookout/data/services/llm_engine.dart';
import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/data/services/model_downloader.dart';
import 'package:lookout/domain/intent_parser.dart';
import 'package:lookout/domain/models/watch_card.dart';
import 'package:lookout/domain/watch_draft_validator.dart';

import '../../integration_test/llm_eval_data.dart';
import '../helpers/fake_llm_engine.dart';
import '../helpers/fake_model_http.dart';

import 'dart:ffi' show Abi;

/// test/ai/eval_requests.json: requests Tier 0 leaves partial (criterion 9).
/// The same file drives integration_test/llm_eval_test.dart on a device.
List<Map<String, Object?>> loadEval() =>
    (jsonDecode(File('test/ai/eval_requests.json').readAsStringSync()) as List)
        .cast<Map<String, Object?>>();

const _file = ModelFile(
  name: 'Tier one',
  tier: ModelTier.tier1,
  format: ModelFormat.task,
  url: 'https://models.example/t1.task',
  fileName: 't1.task',
  sizeBytes: 10,
  sha256: null,
);

void main() {
  final eval = loadEval();

  test('the device copy matches eval_requests.json', () {
    expect(jsonEncode(llmEvalRequests), jsonEncode(eval));
  });

  test('at least 20 requests, every one partial after Tier 0', () {
    expect(eval.length, greaterThanOrEqualTo(20));
    for (final e in eval) {
      final p = IntentParser.parse(
        e['request']! as String,
        link: e['link'] as String?,
      );
      expect(p.unresolved, isNotEmpty, reason: '${e['request']}');
    }
  });

  test(
    'a fake engine giving the expected answers yields valid cards',
    () async {
      final tmp = Directory.systemTemp.createTempSync('lookout_eval_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final dir = Directory('${tmp.path}/models')..createSync();
      final bytes = List.filled(10, 1);
      File('${dir.path}/t1.task').writeAsBytesSync(bytes);
      File('${dir.path}/t1.task.sha256')
          .writeAsStringSync('${sha256Hex(bytes)} 10');
      final engine = FakeLlmEngine([
        for (final e in eval)
          EngineToolCall('fill_watch_card', {
            ...(e['expect']! as Map).cast<String, Object?>(),
            'notes': 'dropped',
          }),
      ]);
      final repo = CascadeAiRepository(
        EdgeLlmService(
          catalog: const ModelCatalog.test(Abi.androidX64, [_file], 'Tier one'),
          downloader: ModelDownloader(
            http: FakeModelHttp({}),
            directory: () async => tmp,
            isOnWifi: () async => true,
          ),
          engine: engine,
        ),
      );
      for (final e in eval) {
        final link = e['link'] as String?;
        final r = await repo.draftWatch(e['request']! as String, link: link);
        final expect0 = (e['expect']! as Map).cast<String, Object?>();
        expect(r, isA<DraftFilled>(), reason: '${e['request']}');
        expect((r as DraftFilled).usedModel, isTrue);
        expect(r.card.type?.name, expect0['type'], reason: '${e['request']}');
        expect(r.card.conditionKind?.name, expect0['condition_kind']);
        expect(r.card.link, link);
        expect(WatchDraftValidator.validate(r.card), isA<CardValid>());
        expect(r.card.isBlank(CardField.title), isFalse);
      }
      expect(engine.requests, hasLength(eval.length));
    },
  );
}
