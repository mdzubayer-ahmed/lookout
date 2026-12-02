# ADR-0008: On-device model lifecycle, pins and engine facts

Status: proposed (2026-11-30, T08). Owner: on-device-ai-engineer. Reviewers: security-specialist,
performance-engineer. Extends ADR-0001 (cascade) and ADR-0003 (privacy boundary).

## Package pins (D31)
`flutter_edge_ai: 2.8.0`, `flutter_edge_ai_mediapipe: 1.3.1`, `flutter_edge_ai_litertlm: 1.22.1`, exact.
litertlm 1.22.1 accepts core `>=2.7.0 <2.9.0`, so core cannot move to 2.9 without a litertlm bump.
`flutter pub get` resolves them in the cloud sandbox; Android builds were not run here (no SDK).

## Facts checked in the 2.8.0 sources (pub cache), not just the docs
- Engines are opt-in: `FlutterEdgeAi.initialize(inferenceEngines: [...])`. We register `MediaPipeEngine`
  always and `LiteRtLmEngine` on arm64 only. `maxDownloadRetries: 0` (the plugin never downloads for us).
- `installModel(modelType:, fileType:).fromFile(path).install()` registers an external file in place
  (`FileSourceHandler` -> `registerExternalFile`, no copy, no network) and makes it the active model.
  `fileType` picks the engine and defaults to `.task`, so Qwen3 passes `ModelFileType.litertlm`.
- The plugin has no SHA-256 parameter. Our own `ModelDownloader` downloads, checks the pin, and only a
  verified path reaches `fromFile` (ADR-0003).
- `getActiveModel(maxTokens: 1024, preferredBackend: PreferredBackend.cpu)`. `maxTokens` is the whole
  context. CPU for every model: FunctionGemma on GPU can answer only `<pad>`.
- `openChat(temperature: 0, topK: 1, randomSeed: 0, tools: [...], supportsFunctionCalls: true,
  toolChoice: ToolChoice.required, modelType:, systemInstruction:, maxOutputTokens:)`. Since 2.2.0
  unset sampling comes from the model file, so greedy values are always passed. `ToolChoice.required`
  is ignored (as auto) by FunctionGemma. `createChat`/`createSession` are deprecated (removed in 3.0).
- `Message.text(isUser:)` defaults to false: we pass `isUser: true`.
- FunctionGemma tool declarations (core `_formatFunctionGemmaProperties`, mirroring the model's
  `chat_template.jinja`) skip properties named `type`, `description`, `properties`, `required` or
  `nullable`. Our fill tool therefore names the type `watch_type` (B53); a property called `type` was
  never shown to the model. An `enum` is rendered only for STRING properties.
- `flutter_edge_ai_mediapipe` 1.3.1 (`MobileInferenceModelSession.addQueryChunk`) prepends
  `[System: ...]` to the first user message of a `.task` session. With tools, that first message is
  core's FunctionGemma developer turn, which then no longer starts with `<start_of_turn>` and is wrapped
  as a user turn plus an opened model turn. So for FunctionGemma `.task` we pass no
  `systemInstruction` and put our system text at the top of the user turn (`FlutterEdgeEngine.turnFor`,
  B53). LiteRT-LM takes the system instruction natively and keeps it.
- FunctionGemma replies: `<start_function_call>call:NAME{key:<escape>text<escape>,n:12}<end_function_call>`,
  possibly followed by `<start_function_response>`. Core parses this into `FunctionCallResponse` only
  when `<start_function_call>` is present and the body parses in full; otherwise we get a
  `TextResponse`. `ToolCallParser` reads the same syntax from text, with or without the special tokens
  and with bare strings, fail-closed, then JSON. Debug builds can print the first 300 characters of each
  raw reply in the on-device eval (`EdgeLlmService.debugRawOutput`, assert + kDebugMode only).
  The Hugging Face card and ai.google.dev were unreachable from the agent sandbox (B53), so the
  format facts come from the 2.8.0 sources, which say they mirror the model's template.
- Replies: `FunctionCallResponse{name, args}`, `ParallelFunctionCallResponse{calls}`, `TextResponse`.
- The package exports its own `ModelCatalog` and `ModelFile`: `edge_engine.dart` imports it with a prefix.
- `litertlm_dart` 0.20.0+3 has a build hook that downloads its native LiteRT-LM library (SHA-256 checked)
  at build time for Android arm64. That is a build-machine download, not app traffic. LiteRT-LM needs
  Android API 30: app `minSdk = 30`.

## Model files (ModelCatalog)
| ABI | Files | Settings row |
|---|---|---|
| x86_64 (emulator) | FunctionGemma 270M `.task` (Tier 1), ~284 MB | "FunctionGemma 270M" |
| arm64-v8a | FunctionGemma `.task` + Qwen3 0.6B `wi4b32_afp32.litertlm` (Tier 2), ~629 MB (D29) | "Qwen3 0.6B" |
| other ABI, or not Android (tests, desktop) | none | unsupported (`UnavailableLlmService(unsupported)`) |
Qwen3: pinned revision `e6687177...`, 344,671,744 bytes, SHA-256 `03e7da1e...2856` (from the litertlm
1.22.1 generated catalog). FunctionGemma: **not pinned yet**. On 2026-11-30 the agent tried the public
Hugging Face metadata API (`/api/models/<repo>/revision/main`, `/tree/<sha>`); the sandbox egress policy
refused huggingface.co (403), so no commit, size or hash could be read, and the URL still uses `main`.

**Dev-only exception (unpinned files).** `ModelDownloader.allowUnpinned` defaults to `!kReleaseMode`:
- debug/profile builds may download an unpinned file (size-capped), record its computed hash and report
  it as `ModelStatus.pinReport`; the eval harness prints it as a `PIN ...` line;
- release builds refuse an unpinned file before any request (`DownloadResult.checksum`) and never
  report one as ready, even if a debug build left it on disk.
The exception ends when the owner pins FunctionGemma (commit URL, exact size, SHA-256 in
`ModelCatalog.functionGemma`) and removes it from the list in `model_catalog_test.dart`; it must end
before the release APK (T16). Until then a release build has Tier 0 only on x86_64.

## Lifecycle
- Download: Settings only, Wi-Fi only by default (D26, `connectivity_plus`; Wi-Fi or Ethernet counts),
  resumable `.part` + `Range`, https-only redirects, SHA-256 in an isolate, sidecar hash before rename
  (a restart is never "ready" for an unchecked file). Files live in the app support folder.
- Load on first use, one model resident; switching tiers closes the other first. Load timeout 20 s.
- Generate timeout 8 s on x86_64, 5 s on arm64 (**D38**: the S03 research proposed 4 s; 5 s leaves room
  for a FunctionGemma prefill on a mid-range arm64 CPU and still fits two calls in the 20 s budget;
  revisit after the owner's on-device numbers), then `stopGeneration()` and close. Calls are serialized.
- Idle close after 60 s. Never in the WorkManager isolate (`llm_boundary_test.dart` guards this).
- Cascade: Tier 0 first; Tier 1 for the fields Tier 0 left blank; the one retry goes to Tier 2 on arm64,
  to Tier 1 on x86_64. 20 s total budget, then the Tier 0 card. Re-find: 10 s budget, then the top
  candidate (D30).
- Logs: `llm tier=.. op=.. ms=.. outcome=..` only, debug/profile builds only. The plugin's own log is
  off (`FlutterEdgeAi.logLevel = EdgeAiLogLevel.none`) and LiteRT-LM's native log is
  `LiteRtLmLogLevel.silent`, since either could print prompt or model text. MediaPipe's native
  logcat output has no switch in 1.3.1 (open risk).

## Prompt-injection controls
- The model fills enums and a number, or picks a candidate number. The schema has only the fields asked
  for and no link field. The parser drops unknown keys, `notes` and `link`, keeps a threshold only when
  that number is written in the request, and drops titles with URLs or steering words.
- Re-find (D32): at most 8 candidates as `[n] VALUE | "CONTEXT"`, context NFKC-cleaned, control and
  bidi characters removed, quotes/angle brackets replaced, cut to 60 chars, inside quotes; the system
  text says quoted text is data. The answer must be one of the offered numbers.

## Open risks
- No arm64 device: Tier 2 and LiteRT-LM are proven only with fakes.
- FunctionGemma is not pinned; its URL may need a Hugging Face licence click (owner check).
- APK size with MediaPipe tasks-genai and LiteRT-LM native libraries is unmeasured (40 MB budget).
