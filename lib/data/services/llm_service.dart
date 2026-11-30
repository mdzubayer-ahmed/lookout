import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';
import 'llm_prompts.dart';
import 'model_catalog.dart';

export 'llm_prompts.dart' show CandidateOption;
export 'model_catalog.dart' show ModelTier;

/// The on-device language model (SPEC 5, ADR-0001, ADR-0003, ADR-0008). It
/// runs on the phone: request text and candidates are passed in and never
/// leave it. The real implementation is `EdgeLlmService`.
abstract class LlmService {
  /// Whether the model can answer now. Never throws.
  Future<ModelStatus> status();

  /// The current status first, then every change. Never emits an error.
  Stream<ModelStatus> statusChanges();

  /// Downloads the model files for this phone (Wi-Fi only check first).
  /// Returns the status when it ends. Never throws.
  Future<ModelStatus> download({required bool wifiOnly});

  /// The tiers this phone can run: x86_64 has Tier 1 only, arm64 both.
  Set<ModelTier> get tiers;

  /// Runs the `fill_watch_card` tool for the fields in [ask] only, on
  /// [tier]. Returns the screened tool arguments (`type`, `title`,
  /// `condition_kind`, `threshold`, `currency`), or null when there is no
  /// usable answer. [known] holds the Tier 0 facts; [previousError] names
  /// what was wrong with the first try. Never throws.
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
    WatchCard? known,
    ModelTier tier = ModelTier.tier1,
  });

  /// Re-find (D32): which numbered [options] is the watched value now.
  /// Returns an option's `number`, or null for none. Never throws.
  Future<int?> pickCandidate({
    required List<CandidateOption> options,
    required String oldTitle,
    double? oldValue,
    String oldCurrency = 'CAD',
  });
}

/// No model in this build or on this phone: Tier 0 does all the work. The
/// app uses it with [ModelState.unsupported] off Android or on an ABI with
/// no model; the default (notInstalled) is for tests.
class UnavailableLlmService implements LlmService {
  const UnavailableLlmService([
    this._status = const ModelStatus(ModelState.notInstalled),
  ]);

  final ModelStatus _status;

  @override
  Future<ModelStatus> status() async => _status;

  @override
  Stream<ModelStatus> statusChanges() => Stream.value(_status);

  @override
  Future<ModelStatus> download({required bool wifiOnly}) async => _status;

  @override
  Set<ModelTier> get tiers => const {};

  @override
  Future<Map<String, Object?>?> fillWatchCard({
    required String request,
    String? link,
    required Set<CardField> ask,
    String? previousError,
    WatchCard? known,
    ModelTier tier = ModelTier.tier1,
  }) async => null;

  @override
  Future<int?> pickCandidate({
    required List<CandidateOption> options,
    required String oldTitle,
    double? oldValue,
    String oldCurrency = 'CAD',
  }) async => null;
}
