import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';

/// The on-device language model (SPEC 5, ADR-0001, ADR-0003). It runs on the
/// phone: request text is passed in and never leaves. The real
/// `flutter_edge_ai` implementation arrives in the on-device-llm slice (T08).
abstract class LlmService {
  /// Whether the model can answer now. Never throws.
  Future<ModelStatus> status();

  /// The current status first, then every change. Never emits an error.
  Stream<ModelStatus> statusChanges();

  /// Downloads the model files for this phone (Wi-Fi only check first).
  /// Returns the status when it ends. Never throws.
  Future<ModelStatus> download({required bool wifiOnly});

  /// Runs the `fill_watch_card` tool for the fields in [ask] only. Returns
  /// the tool arguments (`type`, `title`, `condition_kind`, `threshold`,
  /// `currency`, `link`, `notes`), or null when there is no usable answer.
  /// [previousError] names what was wrong with the first try. Never throws.
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
  });
}

/// The default until T08: no model is installed, so Tier 0 does all the work.
class UnavailableLlmService implements LlmService {
  const UnavailableLlmService();

  @override
  Future<ModelStatus> status() async =>
      const ModelStatus(ModelState.notInstalled);

  @override
  Stream<ModelStatus> statusChanges() =>
      Stream.value(const ModelStatus(ModelState.notInstalled));

  @override
  Future<ModelStatus> download({required bool wifiOnly}) async =>
      const ModelStatus(ModelState.notInstalled);

  @override
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
  }) async => null;
}
