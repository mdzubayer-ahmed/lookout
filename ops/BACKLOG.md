# Backlog

Status: `todo` · `doing` · `review` (PR open) · `done` (merged) · `blocked:H#` (owner item in
docs/HUMAN_TASKS.md). The manager picks the first `todo` whose deps are `done`. Each task is one feature
branch and one PR. The status here is updated in the task's own bookkeeping commit; the live in-flight
state is in `ops/state:STATE.md`.

| Id | Branch | Status | Deps | Lead |
|---|---|---|---|---|
| T00 | feature/agent-team-setup | done | — | release-manager |
| T01 | feature/spec-and-plan | done | T00 | product-planner, ui-ux-specialist, software-architect |
| T02 | feature/skeleton | done | T01 | flutter-developer, ui-ux-specialist |
| T03 | feature/sign-in | done | T02 | flutter-developer |
| T04 | feature/watches | done | T03 | flutter-developer, ui-ux-specialist |
| T05 | feature/deal-score | done | T04 | flutter-developer, qa-test-engineer |
| T06 | feature/watch-engine | done | T04 | flutter-developer, security-specialist |
| T07 | feature/new-watch-ai | done | T06 | on-device-ai-engineer, flutter-developer |
| T08 | feature/on-device-llm | done | T07 | on-device-ai-engineer, performance-engineer |
| T09 | feature/daily-checks | done | T05, T06 | flutter-developer, performance-engineer |
| T10 | feature/boards | done | T05 | flutter-developer |
| T10b | feature/board-targets | done | T06, T07, T09 | flutter-developer, security-specialist |
| T11 | feature/settings | done | T08, T09 | flutter-developer, security-specialist |
| T12a | feature/firebase | done | T10, T11 | firebase-engineer |
| T12b | feature/firebase-live | todo | T12a, H3, H6, H7, H8 | firebase-engineer, release-manager |
| T13 | feature/rules | done | T01 (tests), T12 (deploy, H7) | firebase-engineer, security-specialist |
| T14 | feature/hardening | todo | T12, T13 | security-specialist, performance-engineer, bug-hunter |
| T15 | feature/optional-ask-lookout | todo | T14 | on-device-ai-engineer |
| T16 | feature/release | todo | T14 | release-manager, docs-writer |

## Acceptance criteria

**T00 agent-team-setup.** Agent kit, AGENTS.md, 13 agents, ops loop scripts, CI workflow and docs on main
via a merged PR. CI green.

**T01 spec-and-plan.** `SPEC.md` (screens, flows, sample data, rules of each core feature) faithful to
docs/proposal; `design/DESIGN.md` with YAML tokens matching the wireframe style, component list and the
9-screen table with routes; `PLAN.md` per build-from-spec step 1 with slices mapped to T02–T16, data
model, complete access table, test list. No new scope. (The interactive storyboard skill is skipped: the
approved wireframes are the design. Note this under "Owner decisions" so the owner can object.)

**T02 skeleton.** `go_router`, `flutter_riverpod` added; `scripts/gen_tokens.dart` generates
`lib/ui/core/theme/tokens.dart`; app theme from tokens; every route with a placeholder; shell with bottom
nav (Watches, Boards, Settings); `flutter analyze` and `flutter test` pass; one widget test that the
shell shows three tabs.

**T03 sign-in.** AuthRepository (abstract + fake), auth gate, Sign in screen per wireframe 1 (email,
password, validation, Create an account, Forgot password), sign out from Settings placeholder; view-model
tests for success, wrong password, empty fields.

**T04 watches.** Watch/Check/Condition/Source models; WatchRepository + CheckRepository fakes seeded with
the four wireframe watches; Watches screen (filters All/Deals/Needs attention, cards, + Ask); Watch details
(price, chip, fl_chart line with median and target lines, Why text placeholder, Check now/Edit/Pause);
pause/resume/delete; tests for filtering and pause.

**T05 deal-score.** `lib/domain/deal_score.dart`: median, today's percentile, lowest, days since lower;
good deal = percentile <= 20 and value <= 0.9 x median with >= 7 checks; reason strings from numbers only
("lowest in 41 days", "23% below the 60-day median"); >= 10 unit tests incl. edge cases; wired into
Watches chips and details "Why".

**T06 watch-engine.** PageFetchService (https only, SSRF guard on resolved IPs, 10 s timeout, 2 MB cap,
redirect limit 3); ExtractionService (JSON-LD Product/Offer/AggregateOffer/Event, microdata, meta tags,
visible-text currency regex) -> numbered candidates with locator; `appearsInPage` verification; Confirm
value screen (wireframe 4) with highlighted top candidate and Pick another value; fixture HTML pages in
test/fixtures with tests; security-specialist APPROVE.

**T07 new-watch-ai.** `lib/domain/intent_parser.dart` (Tier 0) with >= 50 fixture requests in
test/ai/fixtures.json and >= 85% exact-card accuracy in CI; AiRepository with the cascade interface (LLM
tier stubbed by a fake); New watch screen (wireframe 3) with editable watch card -> Next -> Confirm value
-> Save -> Watches.

**T08 on-device-llm.** `flutter_edge_ai` integrated in `llm_service.dart`: ABI-aware model choice
(FunctionGemma 270M `.task` on x86_64, Qwen3 0.6B `.litertlm` on arm64), Wi-Fi-only resumable download
with progress, `fill_watch_card` tool, validator + one retry, idle close, re-find-value by candidate
index; model status exposed for Settings; latency logged; on-device eval steps for the owner;
performance-engineer and security-specialist APPROVE.
B53 fixed on feature/model-output-parser: the FunctionGemma reply is now read (`call:name{...}` syntax, `watch_type`, `turnFor`); eval summary has `modelFilled`.

**T06 follow-ups** (from sprint S01 reviews; pick up in the named task): T09 asks for the Android 13+
notification permission on the first "Yes, save watch" (SPEC 2.4); T09 runs page reads only through
`ExtractionService.analyzeReadAsync` (killable isolate); T07/T14 add a page name to `Candidate` so Confirm
value shows the product or event name from the page instead of the watch title (SPEC 2.4); T14: the
sibling-position text locator still shifts if a same-tag sibling is inserted before the watched element,
the nesting guard now drives package:html 0.15.7 internals, so any html bump needs the parity tests re-checked (pages <= 16 KB parse inline).

**T09 daily-checks.** WorkManager periodic task (~24 h, network constraint), top-level dispatcher,
WatchCheckRunner with time budget, idempotent check ids, AlertPolicy (condition met, good deal, back in
stock, on sale, page change; quiet hours; repeat-after N days), flutter_local_notifications with
deep-link payloads to `/watches/:id` and `/boards/:id`, Android 13+ notification permission request,
Check now uses the same runner; unit tests for AlertPolicy.

**T10 boards.** Board/Target/Member models and fakes; Boards screen (wireframe 7), Join with code,
Create board, Board details (wireframe 8) with join code + share, targets, members, owner-only actions,
member daily checks `uid_yyyy-MM-dd`, board alert needs two different members; tests for the two-member
rule and join flow.

**T07 follow-ups** (from sprint S02 reviews): T07b share-to-Lookout target (D17, cut from T07); T08 adds
`AiRepository.fillMissing`/`refind` (T07 shipped only `draftWatch` and `modelStatus`); the card checks on
links are text hygiene only, so live fetches still rely on the T06 DNS/IP guard on every hop; a typed
target "1.299" reads as 1299 (one dot + 3 digits = thousands), so "$1.299/L" style prices are not supported.

**T10b board-targets** (split out of T10 in sprint S01; finishes PLAN slice 8). "+ Add target" through
screens 3-4 with `?board=` (`BoardRepository.addTarget`); "Add my check" reads the value with the member's
own T06 fetch (no copying other members' values); `BoardAlertRunner` in the T09 runner with dedupe through
`SettingsRepository`; `evaluateAlerts()` called when Board details opens (drop `state.alerts`, computed
twice today). Review follow-ups: onSale/backInStock after a day with no checks (pin with a policy test);
Boards card counts must refresh with Firestore; Boards dialog errors survive card emissions.

**T11 settings.** Settings screen (wireframe 9): quiet hours, repeat-after, model status/download/Wi-Fi
only, Ticketmaster key saved with flutter_secure_storage (masked, never logged), account email, sign out;
TicketmasterService adapter used by the engine when a key is present.

**T12a firebase (done), T12b firebase-live (todo; deps H7, H8: flips the default backend).** Firebase services + Firebase repositories for auth, watches, checks, boards; providers
swapped; offline persistence; `lib/ui` has no Firebase import; tests still on fakes; app runs against the
owner's project. Also: the background dispatcher's container uses a hardcoded `FakeAuthRepository`
(lib/data/services/background_dispatcher.dart); T12 must give it the real signed-in user, and firstValue reads
in the runner then hit Firestore (they already time out after 15 s).

**T13 rules.** `firestore.rules` from the access table; `test/rules` emulator tests (allowed + denied per
cell, incl. join code list denied, check edit denied, backdated checkedAt denied, value bounds); CI job
runs them; auditor findings fixed; deploy only after owner approval (H7).
Status (S02): rules and 338 emulator tests done, security and code APPROVE. Left for the owner: add the CI
job from docs/ci/rules-ci-job.md (D24) and approve the deploy (H7). T12 must write `nameKey` and free
`names/{nameKey}` in every leave/remove batch.

**T14 hardening.** Security audit (MASVS-lite) fixes; network_security_config; R8; performance budgets
measured and met or documented; bug-hunter pass with all high/critical bugs fixed.
Note: part 1 (S04 items 1-6 + T08 security lows) done on feature/hardening (PR pending); part 2 (model/title/downloader fixes, B45-B47) on feature/hardening-2 (PR pending); left: R8/minify keep rules, myBoards fan-out, T12a security lows after T12a merges.
Part 3 (S06 bug-hunt B48-B52: off-sale alerts, repeat window, title and target rules) on feature/hardening-3.
Part 8 (B59 sign-out notice cleanup, B58 DST quiet hours) on feature/hardening-7.
Part 9 (B60 member plural, B61 re-join by code with a blank name) on feature/hardening-8; B62 (daily-task backoff) not done, by design: runDailyTask always returns true (by design, see background_dispatcher.dart).
Part 10 (B63 stored link length vs rules 2048, B64 member-name key cap 120) on feature/hardening-9; open LOW: _clampLink can split a surrogate pair (harmless).
Part 11 (B65 link clamp keeps surrogate pairs, B66 pending server timestamps read as now) on feature/hardening-10; known edge: an offline write unsynced after 20 h makes the background run skip that watch until it syncs.
Part 12 (B67 key dialog double tap and Cancel/back during save, B68 edit validates target and allowed alert kind) on feature/hardening-11.
Part 13 (B69 Confirm value shows not-found for a deleted watch, cached missing snapshots skipped, Watch details first read bounded to 15 s) on feature/hardening-12; known limit: Retry after a timeout shows no spinner for up to 15 s.
Part 14 (shared first-value timeout helper: firstValue within 15 s cancels the source, boundFirst pause/resume, used by views and background runners, board checks() read limited to 15 s inside the 60 s target limit) on feature/hardening-13; no user-visible change intended.
Part 15 (B70 short title keeps a comma between digits, runDaily continues when pruneAlertKeys throws, AlertCenter dedupe comment) on feature/hardening-14; known limits: pruneAlertKeys has no timeout, a failing prune is not reported, spring-forward night quiet hours ending 2:MM deliver at 3:MM (not filed), a cross-isolate duplicate may sound twice.
Part 16 (runDaily bounds pruneAlertKeys to 5 s, sets RunReport.pruneFailed on a throw or timeout and goes on; the prune re-reads each key before removing it so a refreshed key survives) on feature/hardening-15; known limits: nothing reads pruneFailed yet (background_dispatcher ignores the report), a timed-out prune is not cancelled.
Part 17 (B71: Watch details re-reads the deal score inputs for each new check, so the open Why text matches a fresh open and the alert) on feature/hardening-16.
Part 18 (a stream cancel that throws no longer becomes an uncaught error: private `_cancelQuietly` in first_value.dart cancels without awaiting and drops the error, used by firstValue and the boundFirst timeout path; boundFirst onCancel also drops a failing source cancel) on feature/hardening-17; no user-visible change.
Performance budgets measured and documented (docs/performance/BUDGETS.md, feature/perf-budgets); device numbers owner (H15).
Part 5 (B54-B56: "2k" target, space-grouped thousands, Ticketmaster price-range bounds; deep linking off) done on feature/hardening-5. B57 ("tickets under 1 500 2 tickets" gave target 1.0, now no target) fixed on feature/hardening-6.

Part 4 on feature/hardening-4: TitleRules unit cap kept at 320 UTF-16 units (rules size() counts units; jamo runs are also cut by normalize to 300), Edit command validates the title itself, 41-emoji model title test, Firestore cache wiped on sign-out (terminate + clearPersistence in FirebaseAuthService), weak-password maps to the password copy; Ticketmaster non-200 body cap was already in place (maxErrorBytes, tested).
Part 21 (B74 sign-out errors mapped to AuthFailure, B75 Settings signs out before cancelling held notices, B76 alert settings in one packed key `settings.alerts`, `_cut` 320-unit cap, NewWatch newest link) on feature/hardening-22; B77 fixed in part 22; S22 low: the cancel is now owed before sign-out (a held alarm may still fire before the next start).
Part 22 (B77 alerts never reach a signed-out account: AlertCenter owner check, flag set before Settings sign-out) on feature/hardening-23; B77 fixed (as far as the code shows; background-isolate auth refresh is owner check H17).
Part 23 (D53 rate-limit Sign-in message: Firebase `too-many-requests` -> `AuthFailureKind.tooManyRequests` -> "Too many tries. Wait a few minutes and try again." on Sign in and Create an account; Forgot password stays neutral) on feature/auth-error-copy.
Part 24 (B78 last-alert keys stored per account as `alert.u.<uid>.<key>`; B80 board reads in the daily run stop at the shared 7:30 cutoff; watch-list account-switch regression guard) on feature/hardening-24.
Part 25 (B81 "or less" no longer starts inside a model number, so "ps5 400 or less" gives 400; B82 a bare link without https:// is accepted after Create and in the card Link field; S24 retro rules in the runbook) on feature/hardening-25.
Part 26 (B83 a page-change watch's first check stores the section hash, so a change before the first daily check is alerted; malformed hashes rejected before writing) on feature/hardening-26.
- todo L4: global end-tag cap (bounds the unmatched-end-tag stack walk and uncounted adoption-agency clones; ADR-0006 argues the adoption clones stay within the per-tag bound but does not count them). Part of T14.
**T15 optional.** Ask Lookout (on-device Q&A over the user's own checks via tools like
`lowest_price(watchId, days)`), then change filter. Only if T00–T14 are done by Sat Dec 5.

**T16 release.** README and AGENTS.md "Run and test" current; docs/demo/DEMO_STEPS.md (steps only);
release APK built by the release workflow with size noted; submission checklist in
docs/course/REQUIREMENTS.md fully ticked except owner items.
Note: part 1 (README, AGENTS Run and test, DEMO_STEPS, REQUIREMENTS ticks with evidence, CHANGELOG) done on feature/release in S06; left: release APK by the release workflow with size, R8/minify, final checklist after T12.
Part 2 (docs after T12a, B53 and the T14 part 4 wipe) done on feature/release-docs-2. Left: the release APK built by the release workflow with its size noted; R8/minify (needs an Android build, owner or CI); the final checklist and the live-console demo step after T12b.
