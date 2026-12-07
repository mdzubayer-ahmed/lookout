# Card type from the model's condition kind (issue #67 c)

Branch `feature/model-kind-type`. Owner decision: ADR-0001 addendum 2026-12-07.

## What it does for the user
When the on-device model helps fill a new watch card, the card now gets a type even if the model names only
the condition. Before, the on-device eval (n=24) showed FunctionGemma 270M filling `condition_kind` but not
`watch_type`, so the draft often failed. Now the type follows from the kind:

| Model kind | Card type |
|---|---|
| belowTarget, goodDeal | price |
| backInStock | stock |
| onSale | tickets |
| pageChange | page |

Nothing else changes on screen. The user still reviews the card and taps Next.

## How it works
View -> view model -> repository -> domain:
- `NewWatchViewModel.create()` calls `AiRepository.draftWatch(request, link:)` with the state's request and link
  (`lib/data/repositories/ai_repository.dart`, `CascadeAiRepository` in `cascade_ai_repository.dart`).
- Tier 0 `IntentParser` runs first. If the model is asked, its answer goes through
  `WatchDraftValidator.screenModelOutput` (`lib/domain/watch_draft_validator.dart`).
- `ConditionKind.impliedType` (`lib/domain/models/enums.dart`) holds the table above.
- `screenModelOutput` sets the type from the kind only when all of these hold: the kind is a valid enum
  name, Tier 0 left the type blank, and the model's answer has no `type` key at all.
- Rules that stay as before:
  - An explicit model type is never replaced. A type that does not allow the kind still gives
    `kindNotAllowed` (the kind is dropped).
  - A garbled type string is still a `type` error and the model is retried.
  - Tier 0 values always win: a field Tier 0 filled is not asked of the model and not overwritten.
  - The model never overwrites the user's link.
- No prompt or tool-schema change. Nothing new leaves the device.

## Data
Reads the request text, the link and the model's answer in memory. Writes nothing new; the card is saved
as before through the watch repository.

## Limits
- The kind is the model's pick. A wrong kind gives a card of the wrong type; the user corrects it with Edit.
- goodDeal and belowTarget map to price, so a tickets watch the model names only by these kinds is typed price.
- A derived card can still be incomplete (for example belowTarget has no threshold yet); the validator flags it
  and the user fills it in.
- No new on-device eval numbers yet. The owner can rerun `integration_test/llm_eval_test.dart` on the emulator.

## Tests
- `test/domain/watch_draft_validator_test.dart`: each kind gives its type, explicit type kept, base type kept,
  garbled type is an error, every implied type allows its kind.
- `test/domain/kind_type_adversarial_test.dart`: unusable kind strings derive nothing; retry cases; a derived
  page type is flagged on boards.
- `test/data/repositories/cascade_ai_repository_test.dart` (group "type from the kind"): kind alone fills the
  card; Tier 0 type and kind win over the model.
- `test/ai/function_gemma_output_test.dart`: a reply with only `condition_kind` types the card for each kind.
