# Lookout architecture

Course MVVM (L10/L11) with Riverpod and go_router. Layers only call downward:
`ui (views -> view models)` -> `data/repositories` -> `data/services` -> platform (Firebase, HTTP, LLM,
WorkManager, notifications). Pure logic lives in `lib/domain/` and has no Flutter or Firebase imports.

```
lib/
  main.dart                      app entry, ProviderScope, Firebase init, WorkManager init
  routing/                       router.dart (go_router), auth_gate.dart, routes.dart
  domain/
    models/                      Watch, WatchDraft, Check, Condition, Source, Board, Target, Member, DealScore
    deal_score.dart              median / percentile / lowest / reason text (pure, unit-tested)
    intent_parser.dart           Tier-0 deterministic request parser (pure, unit-tested)
    price_text.dart              currency parsing + "number appears in page" verification
    alert_policy.dart            condition met? quiet hours? repeat suppression? board 2-member rule
  data/
    repositories/                abstract + fake + firebase/real implementation per repository
      auth_repository.dart, watch_repository.dart, check_repository.dart, board_repository.dart,
      settings_repository.dart, ai_repository.dart (CascadeAiRepository), source_repository.dart
      firebase_auth_repository.dart, firestore_watch_repository.dart, firestore_check_repository.dart,
      firestore_board_repository.dart, firestore_mappers.dart      (T12a; the app default since T12b)
      notice_cleaner.dart                (NoticeCleaner: cancel held and shown notices on sign-out; noticeCleanupProvider watched in app.dart, retry at start in main.dart)
    services/                    thin wrappers, the only place with platform imports
      app_config.dart                                    (LOOKOUT_BACKEND / LOOKOUT_LIVE_SOURCES / LOOKOUT_EMULATOR_HOST)
      firebase_bootstrap.dart                            (start Firebase: fake none, emulator, firebase; offline cache)
      auth_service.dart, firestore_writer.dart           (firebase_*; commit with timeout, batched deletes)
      firestore_wipe.dart                                (WipeFlag, FirestoreWiper: wipe the Firestore cache at sign-out; used by FirebaseAuthService, retried at next start)
      page_fetch_service.dart                            (http + SSRF guard + size/time caps)
      extraction_service.dart                            (JSON-LD / microdata / meta / text candidates)
      ticketmaster_service.dart                          (Discovery API, key from secure storage)
      llm_service.dart                                   (LlmService interface; UnavailableLlmService)
      edge_llm_service.dart, edge_engine.dart            (flutter_edge_ai: load one model, tool call, idle close)
      model_catalog.dart, model_downloader.dart          (per-ABI model files, pins; Wi-Fi, resumable, SHA-256)
      llm_prompts.dart, tool_call_parser.dart            (prompts; screened parsing of model replies)
      background_service.dart                            (workmanager registration + dispatcher)
      notification_service.dart                          (flutter_local_notifications)
      notice_cancel_flag.dart                            (NoticeCancelFlag: retry mark for a failed notice cancel)
      secure_store_service.dart                          (flutter_secure_storage)
  ui/
    core/                        theme (tokens from design/DESIGN.md), shared widgets, formatters
    sign_in/  watches/  new_watch/  confirm_value/  watch_details/  boards/  board_details/  settings/
      view_models/   widgets/
```

## Core flows
**1. Plain-language watch (core 1).** `NewWatchViewModel.create()` -> `AiRepository.draftWatch(request, link:)`.
The repository runs the cascade from ADR-0001: Tier 0 `IntentParser` fills what it can deterministically;
only missing or ambiguous fields go to the on-device model through a single `fill_watch_card` tool call;
`WatchDraftValidator` rejects anything out of schema. When the model names only a condition kind, the
type is derived from it (`ConditionKind.impliedType`, ADR-0001 addendum). The user edits the card, then Next.

**2. Confirm value / watch engine (core 2).** `SourceRepository.resolve(draft)` picks an adapter:
Ticketmaster API (if a key is saved) -> schema.org JSON-LD/microdata -> learned locator. `PageFetchService`
downloads the page (https only, blocks private/loopback IPs, 10 s timeout, 2 MB cap, no cookies).
`ExtractionService` returns numbered **candidates** (value, currency, label, where found, context snippet).
The top candidate is highlighted on Confirm value; "Pick another value" lists the rest. A value is saved
only if its exact text appears in the page. The chosen candidate's locator (JSON-LD path, or text anchor +
DOM path) is stored on the watch. When a later check cannot find the value, the model re-picks among fresh
candidates using the old title/value; if confidence is low the watch becomes **Needs attention** and the
user confirms again.

Which source Confirm value uses: `sourceRepositoryProvider` returns the sample `FakeSourceRepository` only when
live sources are off (fake and emulator backends by default); otherwise it returns `runnerSourceProvider`, the same
Ticketmaster-then-page chain as the daily check. The `firebase` backend is always live
([docs/features/live-sources.md](features/live-sources.md)).

**Ask Lookout follow-up link (#67).** In `ChatViewModel.send`, a card that waits only for its link is filled by
`LinkRules.findLink(text)` (`lib/domain/link_rules.dart`), which also finds links typed without `https://` or `www.`.
First messages still use https:// or www. only. Details: [features/chat-bare-links.md](features/chat-bare-links.md).

**3. Daily checks and alerts (core 3).** `BackgroundService` registers one periodic WorkManager task
(~24 h, network required, battery not low). The top-level dispatcher builds its own `ProviderContainer` (Firebase from T12) and runs
`WatchCheckRunner` with a time budget: fetch -> extract by locator -> verify -> write check -> evaluate
`AlertPolicy` -> notify. The background path never loads the LLM (memory and time budget); a lost value
becomes Needs attention instead. Notification payloads deep-link with go_router (`/watches/:id`,
`/boards/:id`). "Check now" runs the same runner in the foreground.

**4. Deal score (core 4).** `DealScore.from(checks, today)` computes median, today's percentile, lowest,
days since a lower price. Good deal = percentile <= 20 and value <= 0.9 x median, with at least 7 checks.
Reason text is a template filled only from these numbers ("lowest in 41 days, 23% below the 60-day
median"). Scores are computed, never stored.

**5. Shared boards (core 5).** Owner creates a board and a join code doc (`joinCodes/{code}` -> boardId).
Members join with the code, add their own daily check (`checks/{uid}_{yyyy-MM-dd}`), and a board alert
fires only when checks from at least two different members on the same day meet the condition.

**6. On-device model (T08).** `llmServiceProvider` builds `EdgeLlmService` on Android x86_64/arm64 and
`UnavailableLlmService` elsewhere. Settings -> `AiRepository.downloadModel` -> `ModelDownloader` (Wi-Fi
check, resumable, SHA-256 pin) -> files in the app support folder. `CascadeAiRepository` uses the model for
`draftWatch` (Tier 1, retry on Tier 2 on arm64) and `refind` (Confirm value again). Release builds refuse
unpinned model files. Details: `docs/features/T08.md`, `docs/adr/0008-model-lifecycle-and-pins.md`.

**7. Backend switch (T12a, T12b).** `AppConfig` (`--dart-define=LOOKOUT_BACKEND=fake|emulator|firebase`) is read
in `main` and in the background isolate through `AppConfig.forApp()`, which defaults to `firebase` (T12b);
`AppConfig.fromEnvironment()` defaults to `fake`, so tests never reach Firebase. `bootstrapFirebase` starts nothing for `fake`, the demo project on the Firebase
emulators for `emulator` (never in release), or the owner's project for `firebase`; on failure the app shows
a plain error screen. The repository providers pick `Fake*` or `Firestore*` from `AppConfig` only, keyed on
the uid. Check reads are bounded (60-day window plus two one-document queries; up to 8-check probes when the ends have no value). Writes go through
`FirestoreWriter` (3 s commit timeout, so offline writes queue). The background dispatcher starts Firebase in
its own isolate and skips the run when signed out. Details: `docs/features/T12a.md`.

## State and navigation
- One view model per screen (Notifier/AsyncNotifier). Views never touch repositories.
- Providers for repositories live in `data/repositories/repository_providers.dart`; tests override them
  with fakes.
- Sign-out isolation for repository streams: consumer providers must `ref.watch` the repository providers (which are keyed on the uid), so a uid change rebuilds them and closes the old listeners. Never keep a long-lived `ref.read` subscription to a repository unless it is cancelled in `ref.onDispose`.
- Auth gate widget picks Sign in vs the shell; shell route with bottom nav (Watches, Boards, Settings).

## Background isolate rules
- `@pragma('vm:entry-point')` top-level dispatcher; re-create a `ProviderContainer` inside the isolate.
- No UI imports in the background path. Each run is idempotent (check id includes the date).

## Testing strategy
- Pure domain: deal score, intent parser, price verification, alert policy (fast unit tests).
- View models with fake repositories (unit) and key screens (widget tests).
- AI cascade: a fixture set of 50+ requests with expected cards (`test/ai/fixtures.json`); Tier 0 runs in
  CI; the on-device tiers run in an on-device eval on the emulator/phone.
- Rules: `@firebase/rules-unit-testing` in `test/rules/`, one allowed and one denied test per access cell.

## Known limits
- **Locator shifts when a same-tag sibling is inserted before the watched element (B18 remainder, T06).**
  Scenario: the locator stores a structural path plus a 0-based `index` among the elements that match it.
  If the shop later inserts another element with the same tag before the watched one (a new "Sale" price
  line, a promo row, a second price block), the same path and index now point at that sibling. Effect: the
  daily check may read the wrong sibling's number and record or alert on it. The watch becomes
  "Needs attention" only if the value disappears (no number at the locator); a sibling that still shows a
  plausible number is not detected. Recovery today: the user opens the watch and uses "Confirm value again".
  Status: **owner decision, default = accept** (no code change in T14; a fix would need a content
  fingerprint around the value, which the PLAN keeps out of the locator because it stores structure only).
