import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/services/edge_engine.dart';
import 'package:lookout/data/services/llm_prompts.dart';
import 'package:lookout/data/services/model_catalog.dart';
import 'package:lookout/domain/models/watch_card.dart';

const _gemma = ModelFile(
  name: 'FunctionGemma',
  tier: ModelTier.tier1,
  format: ModelFormat.task,
  url: 'https://models.example/t1.task',
  fileName: 't1.task',
  sizeBytes: 1,
  sha256: null,
);
const _qwen = ModelFile(
  name: 'Qwen3',
  tier: ModelTier.tier2,
  format: ModelFormat.litertlm,
  url: 'https://models.example/t2.litertlm',
  fileName: 't2.litertlm',
  sizeBytes: 1,
  sha256: null,
);

void main() {
  final request = LlmPrompts.fill(
    request: 'lamp under 40',
    ask: {CardField.type, CardField.conditionKind},
  );

  test('FunctionGemma .task gets no system instruction (B53)', () {
    // The mediapipe session would prepend "[System: ...]" to core's
    // developer turn and break FunctionGemma's prompt.
    final t = FlutterEdgeEngine.turnFor(_gemma, request);
    expect(t.system, isNull);
    expect(t.user, startsWith(request.system));
    expect(t.user, endsWith(request.user));
  });

  test('LiteRT-LM keeps the native system instruction', () {
    final t = FlutterEdgeEngine.turnFor(_qwen, request);
    expect(t.system, request.system);
    expect(t.user, request.user);
  });

  test('the tool never declares a property FunctionGemma skips', () {
    // The FunctionGemma template reserves these names; a property with one
    // of them is left out of the declaration the model sees.
    const reserved = {
      'type',
      'description',
      'properties',
      'required',
      'nullable',
    };
    final all = LlmPrompts.fill(
      request: 'x',
      ask: {
        CardField.type,
        CardField.title,
        CardField.conditionKind,
        CardField.threshold,
      },
    );
    final props = (all.tool.parameters['properties']! as Map).keys;
    expect(props, contains('watch_type'));
    expect(props.toSet().intersection(reserved), isEmpty);
    expect(all.user, contains('Fill: watch_type, title'));
  });
}
