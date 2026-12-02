import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/edge_llm_service.dart';
import 'package:lookout/data/services/llm_engine.dart';
import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/data/services/model_downloader.dart';
import 'package:lookout/domain/models/watch_card.dart';

import '../../helpers/fake_llm_engine.dart';
import '../../helpers/fake_model_http.dart';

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
  test('the preview is one line of at most 300 characters', () {
    final long = EdgeLlmService.debugPreview(EngineText('a\n${'x' * 500}'));
    expect(long.length, EdgeLlmService.debugRawChars);
    expect(long, startsWith(r'text:a\nx'));
    expect(
      EdgeLlmService.debugPreview(
        const EngineToolCall('fill_watch_card', {'watch_type': 'price'}),
      ),
      'call:fill_watch_card{watch_type: price}',
    );
  });

  test('debug builds pass each raw reply to the hook, if set', () async {
    final tmp = Directory.systemTemp.createTempSync('lookout_raw_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final dir = Directory('${tmp.path}/models')..createSync();
    final bytes = List.filled(10, 1);
    File('${dir.path}/t1.task').writeAsBytesSync(bytes);
    File('${dir.path}/t1.task.sha256')
        .writeAsStringSync('${sha256Hex(bytes)} 10');
    final llm = EdgeLlmService(
      catalog: const ModelCatalog.test(Abi.androidX64, [_file], 'Tier one'),
      downloader: ModelDownloader(
        http: FakeModelHttp({}),
        directory: () async => tmp,
        isOnWifi: () async => true,
      ),
      engine: FakeLlmEngine([
        const EngineText('call:fill_watch_card{watch_type:page}'),
        const EngineText('plain'),
      ]),
    );
    // No hook (the app): nothing is passed anywhere.
    await llm.fillWatchCard(request: 'x', ask: {CardField.type});
    final lines = <String>[];
    EdgeLlmService.debugRawOutput = lines.add;
    addTearDown(() => EdgeLlmService.debugRawOutput = null);
    await llm.fillWatchCard(request: 'x', ask: {CardField.type});
    expect(lines, ['llm raw tier=tier1 op=fill text:plain']);
  });
}
