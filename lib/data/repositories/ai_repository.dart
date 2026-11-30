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
  });

  final bool usedModel;
  final bool quickRulesOnly;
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
}
