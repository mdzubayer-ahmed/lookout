import '../../domain/models/candidate.dart';
import '../../domain/models/model_status.dart';
import '../../domain/models/watch_card.dart';

/// What the cascade produced for the New watch screen.
sealed class DraftResult {
  const DraftResult(this.card);

  /// The card; blank fields are the ones nobody could fill.
  final WatchCard card;
}

/// The cascade ran. [usedModel] is true when the model was asked;
/// [quickRulesOnly] is true when no model is ready (SPEC 3 States).
class DraftFilled extends DraftResult {
  const DraftFilled(
    super.card, {
    this.usedModel = false,
    this.quickRulesOnly = false,
    this.modelDecided = false,
  });

  final bool usedModel;
  final bool quickRulesOnly;

  /// True when the model's own answer chose the watch type or the alert
  /// kind (and no quick-rule keyword overruled it).
  final bool modelDecided;
}

/// The model was asked and the card still has no type: show the error text.
class DraftFailed extends DraftResult {
  const DraftFailed(super.card);
}

/// Turns a plain-words request into a watch card (SPEC 5 cascade).
abstract class AiRepository {
  /// Tier 0 first, the model only for missing fields. Never throws.
  Future<DraftResult> draftWatch(String request, {String? link});

  Future<ModelStatus> modelStatus();

  /// The current model status first, then every change (download progress,
  /// ready, error). For Settings (T11). Never emits an error.
  Stream<ModelStatus> modelStatusChanges();

  /// Downloads the model files for this phone. With [wifiOnly] and no Wi-Fi
  /// nothing is requested and the result has `ModelIssue.needsWifi`.
  /// Returns the status when the download ends. Never throws.
  Future<ModelStatus> downloadModel({required bool wifiOnly});

  /// Re-find (Confirm value `?watch=`, D30, D32): the index into
  /// [candidates] the on-device model says is the watched value now, or
  /// null (no model, no match, a bad answer). Only the first 8 candidates
  /// are offered. Never throws.
  Future<int?> refind(
    List<Candidate> candidates, {
    required String oldTitle,
    double? oldValue,
    String oldCurrency = 'CAD',
  });
}
