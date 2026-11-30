import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/llm_service.dart';
import 'ai_repository.dart';
import 'cascade_ai_repository.dart';

/// The on-device model. No model until the on-device-llm slice (T08).
final llmServiceProvider = Provider<LlmService>(
  (ref) => const UnavailableLlmService(),
);

/// The app's [AiRepository]: Tier 0, then the model for missing fields.
final aiRepositoryProvider = Provider<AiRepository>(
  (ref) => CascadeAiRepository(ref.watch(llmServiceProvider)),
);
