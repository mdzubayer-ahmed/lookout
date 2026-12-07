# ADR-0001: On-device model strategy (small, strong, efficient)

Status: accepted (2026-11-29). Owner: on-device-ai-engineer. Reviewers: performance-engineer, security-specialist.

## Context
- The proposal names Qwen3 0.6B through `flutter_gemma`. `flutter_gemma` 1.11.4 is the final release; the
  package now ships as **`flutter_edge_ai`** (2.8.x, Dart >= 3.12; we have Flutter 3.47.7 / Dart 3.13.5).
- The TA grades on a **Pixel 9a emulator**. On a Windows/Intel host that is an **x86_64** image.
  `flutter_edge_ai` `.litertlm` models (LiteRT-LM) are **arm64-v8a only** and need minSdk 30. MediaPipe
  `.task` models **do** run on x86_64 (CPU).
- Candidate models (per flutteredge.ai/docs/models, Nov 2026):

| Model | Size | Format | Function calling | HF token | x86_64 emulator |
|---|---|---|---|---|---|
| FunctionGemma 270M | 284 MB | .task / .litertlm | yes (purpose-built) | no | yes (.task) |
| Qwen3 0.6B (dynamic int4, `wi4b32_afp32`) | 345 MB | .litertlm | yes | no | no |
| Gemma 3 1B | 0.5 GB | .task / .litertlm | no | yes | .task only |
| Gemma 4 E2B | 2.3–2.6 GB | .litertlm | yes | no | no |
| Gemma 3n E2B | 3.0+ GB | .task / .litertlm | no | yes | — |

## Decision: a three-tier cascade, so the model does as little work as possible
1. **Tier 0: deterministic parser (no model, < 5 ms).** Regex/grammar for URLs, money thresholds
   ("under $150", "below 150", "< $150", "150 or less"), percent ("20% off"), stock words, sale/ticket
   words, page-change words. Handles most requests completely; the model is called only for fields Tier 0
   could not fill or when its confidence is low.
2. **Tier 1: FunctionGemma 270M (`.task`, MediaPipe engine) on every device, including the x86_64
   emulator.** One tool, `fill_watch_card(type, title, condition_kind, threshold, currency, notes)`, with a
   tiny enum-based schema. Optional upgrade: LoRA fine-tune on our own synthetic request -> card pairs
   (Colab notebook in `tools/ai/`), which is exactly what FunctionGemma is designed for.
3. **Tier 2: Qwen3 0.6B int4 (`.litertlm`) on arm64 phones** (the proposal's model, shown in Settings),
   used when Tier 1 output fails validation or for "Ask Lookout". Selected automatically by ABI; on
   x86_64 the app falls back to Tier 1 and says so in Settings.

Every model output passes `WatchDraftValidator` (enums, ranges 0 < value < 100000, URL must equal the
user's link or be empty). Invalid -> retry once with the error -> else leave the field blank for the user.

## Efficiency techniques (performance-engineer owns the budgets)
- **Candidates, not pages.** For value finding, the model never reads raw HTML. `ExtractionService` gives
  it at most 8 numbered candidates (value + 60-char context). Prompt stays < 400 tokens, so context is
  `maxTokens: 1024` instead of 4096: smaller KV cache, faster prefill, less RAM.
- **Greedy decoding** (temperature 0, topK 1) for tool calls: deterministic and testable.
- **Load on demand, close after 60 s idle**; never in the background isolate; one model resident at a time.
- **Int4 weights** (Qwen3 `wi4b32`: 1.2 GB fp16 -> 345 MB). Whole AI footprint stays < 700 MB on disk,
  well below the 2 GB budget the owner asked for.
- **Warm-up** a 1-token generation right after load, off the UI thread, while the user types.
- **Download on Wi-Fi only** (Settings), resumable, checksum-verified; never bundled in the APK.
- **Optional embeddings** (EmbeddingGemma 300M seq256, arm64) for the change filter; Tier 0 keyword
  overlap is the fallback on x86_64.

## Budgets (measured on the emulator and the Pixel by performance-engineer)
| Metric | Budget |
|---|---|
| Tier 0 parse | < 5 ms |
| Tier 1 card fill on Pixel (warm) | < 1.5 s |
| Peak extra RAM while model loaded | < 600 MB |
| App cold start (no model load) | < 1.5 s on Pixel 9a emulator |
| APK size (release, no model) | < 40 MB |

## Version-specific facts
Package pins, engine API facts checked in the 2.8.0 sources, model pins and the lifecycle are in
ADR-0008 (T08). The ADR-0001 tool drops `notes` (ADR-0003: no free text) and has no link field.

## Consequences
- The app is fully usable on the TA's emulator (Tier 0 + Tier 1) and better on a real Pixel (Tier 2).
- The model can never invent a price: it can only choose a candidate that appears in the page.
- See ADR-0002 for why Samsung's LittleBit is research, not the shipping path.

## Note (T12a)
On the `emulator` and `firebase` backends `bootstrapFirebase` runs before `runApp`, ahead of the first frame. The
default `fake` backend skips it, so start-up is unaffected there.

## Amendment (owner decision 2026-12-07)
- The shop's own product data (JSON-LD, microdata) counts as "in the page" even when the price is drawn
  with JavaScript and is not in the visible text. Such a candidate is labelled so on Confirm value, and the
  daily read accepts it only while the page has one distinct product price (so an index path cannot drift
  to another product). The model still only picks a numbered candidate; it never writes a number.
- On pages with only text prices, the model now also picks the first highlight of a new watch, not only
  the re-find after a page change. No model, no answer or a bad answer keeps the first candidate.

## Addendum (owner-approved 2026-12-07, issue #67 c): type derived from kind
- Measured: in the on-device eval (n=24) FunctionGemma 270M filled `condition_kind` but never `watch_type`,
  and often picked a wrong kind, so the cascade ended in DraftFailed.
- Rule: `screenModelOutput` derives the type from the kind (`ConditionKind.impliedType`:
  belowTarget/goodDeal -> price, backInStock -> stock, onSale -> tickets, pageChange -> page) only when the
  model's answer has no `type` key at all, Tier 0 has no type, and the kind is a valid enum value. An
  explicit model type is never replaced: a type that does not allow the kind still gives `kindNotAllowed`,
  and a garbled type string stays a `type` error and is retried.
- Tier 0 values always win over the model: Tier 0 sets type and kind together, and a field Tier 0 filled is
  not asked of the model and is never overwritten (`base.conditionKind ?? kind`). No separate keyword hint
  is passed to the model step.
- Unchanged: no prompt or tool-schema change, Tier 0 card output is the same, the model never overwrites
  the user's link, and nothing leaves the device.
