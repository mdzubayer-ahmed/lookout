import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lookout/data/repositories/ai_providers.dart';
import 'package:lookout/domain/models/model_status.dart';

void main() {
  test('off Android the model is unsupported, never notInstalled', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ai = c.read(aiRepositoryProvider);
    final s = await ai.modelStatus();
    expect(s.state, ModelState.unsupported);
    expect(s.modelName, isNotNull);
    expect((await ai.modelStatusChanges().first).state, ModelState.unsupported);
    expect(
      (await ai.downloadModel(wifiOnly: true)).state,
      ModelState.unsupported,
    );
  });
}
