# Lookout: build plan (build-from-spec step 1)

Inputs: `SPEC.md`, `design/DESIGN.md`, `AGENTS.md`, `docs/ARCHITECTURE.md`, ADR-0001 and ADR-0003.
Status: waiting for the owner's gate (slice list + access table). One slice = one backlog task = one
branch and PR. Fake repositories first (seeded from SPEC.md section 6), Firebase in slice 10, rules in
slice 11. Tick a slice only when its done-check passes and `bash ops/scripts/gate.sh` is green.

## 1. Slices (build order)

**[x] Slice 0 · T02 `feature/skeleton`**
- Screens: all 8 routes from SPEC.md section 2 as placeholders (9 screens; screen 6 is a system notification); shell with bottom nav Watches / Boards /
  Settings; `/watches/new` declared before `/watches/:id`. Theme from `scripts/gen_tokens.dart`.
- View models / repositories: none.
- Test: `test/ui/shell_test.dart` (widget): three tabs; tapping a tab shows its screen.
- Done: `dart run scripts/gen_tokens.dart`, `flutter analyze`, `flutter test` pass; emulator opens on the
  Watches placeholder with the nav bar.

**[x] Slice 1 · T03 `feature/sign-in`**
- Screen 1; auth gate in `lib/routing/auth_gate.dart`; Sign out button on the Settings placeholder.
- View model: `SignInViewModel` (email, password, busy, error; `signIn`, `createAccount`, `resetPassword`).
- Repository: `AuthRepository` `authStateChanges()`, `currentUser`, `signIn(email, password)`,
  `createAccount(email, password)`, `sendPasswordReset(email)`, `signOut()`; typed `AuthFailure`.
- Tests: `sign_in_view_model_test` (success, wrong password, empty fields, email in use, reset message is
  the same for unknown emails); `auth_gate_test` (widget: signed out -> Sign in, signed in -> Watches).
- Done: emulator: sign in with the fake -> Watches; Sign out -> Sign in.

**[x] Slice 2 · T04 `feature/watches`**
- Screens 2 and 5 (chart with median and target lines; "Why" placeholder; Edit sheet; Pause/Resume).
- Models: `Watch`, `Check`, `Condition`, `Locator`, enums `WatchType`, `ConditionKind`, `SourceKind`,
  `WatchStatus`. View models: `WatchesViewModel` (filter, cards), `WatchDetailsViewModel` (watch, checks;
  `pause`, `resume`, `edit`, `delete`).
- Repositories: `WatchRepository` `watchAll()`, `watchOne(id)`, `update(id, title, condition)`,
  `setStatus(id, status)`, `delete(id)` (checks first); `CheckRepository` `forWatch(id, since)`,
  `count(id, since)`. Fakes seeded with the four wireframe watches and Sony's checks (one 61 days old,
  46 in the 60-day window; SPEC.md section 6).
- Tests: `watches_view_model_test` (All = 4, Needs attention = Winter tires only, pause -> "Paused",
  delete removes the watch and its checks); `watch_details_view_model_test` (not-found state).
- Done: emulator shows the four wireframe cards; Sony details shows the chart with "median $169" and
  "target $150"; Pause toggles to Resume.

**[x] Slice 3 · T05 `feature/deal-score`**
- `lib/domain/deal_score.dart`: `DealScore.from(checks, now)` -> n, N, median, percentile, lowest, D, P,
  `isGoodDeal`, `why()`, `notificationReason()` exactly as SPEC.md 4.3. Wired into chips, Deals filter
  and "Why".
- Test: `deal_score_test` (>= 10 cases, listed in section 4).
- Done: Sony card "$129.99 · Good deal"; details "Why: lowest price in 41 days and 23% below the 60-day
  median."; Deals shows Sony only.

**[x] Slice 4 · T06 `feature/watch-engine`** (follow-ups listed under T06 in ops/BACKLOG.md)
- Screen 4 (all three modes). Services: `PageFetchService` (SSRF guard, caps), `ExtractionService`
  (JSON-LD, microdata, meta, visible-text currency -> numbered candidates with locator).
  `lib/domain/price_text.dart` (parse, `appearsInPage`).
- View model: `ConfirmValueViewModel` (`load`, `pick(index)`, `save()`).
- Repositories: `SourceRepository` `candidates(url, type)`, `read(watch)` -> value / inStock / hash or
  `ValueLost`; `WatchRepository` `create(draft, candidate)` (watch + first check),
  `updateLocator(id, sourceKind, locator)`.
- Tests: `extraction_service_test`, `page_fetch_service_test`, `price_text_test`,
  `confirm_value_view_model_test`; fixture pages in `test/fixtures/`.
- Done: Confirm value on the emulator shows the fake Sony candidates as in wireframe 4; Pick another value
  lists the rest; security-specialist APPROVE.

**[x] Slice 5 · T07 `feature/new-watch-ai`** (share target moved to T07b, D17)
- Screen 3 (+ Android share target for links, `?board=` mode). `lib/domain/intent_parser.dart` (Tier 0),
  `WatchDraft`, `WatchDraftValidator`.
- View model: `NewWatchViewModel` (request, link, card; `create`, `editField`, `next`).
- Repository: `AiRepository` `draftWatch(text, link)` (cascade; model tier behind `LlmService`, faked).
- Tests: `intent_parser_test` (`test/ai/fixtures.json`, >= 50 requests, >= 85% exact cards),
  `watch_draft_validator_test`, `new_watch_view_model_test` (wireframe request -> wireframe card; invalid
  card blocks Next; failed cascade leaves blank fields).
- Done: emulator: + Ask -> wireframe request -> card as wireframe 3 -> Next -> Confirm -> Yes, save watch
  -> new card on Watches.

**[x] Slice 6 · T08 `feature/on-device-llm`** (CI criteria 1-9 done with a fake engine; `fillMissing`
  is `draftWatch` (Tier 0, then only the blank fields). Criteria 10-12 are owner emulator steps, H15:
  on-device eval, FunctionGemma pin, perf numbers; Tier 2 is unverified on hardware, ADR-0008)
- `LlmService` (`flutter_edge_ai`): ABI-aware model, Wi-Fi-only resumable download with progress, load,
  `fill_watch_card` tool call, 60 s idle close. Model status shown on the Settings placeholder.
- Repository: `AiRepository` adds `fillMissing(draft)`, `refind(candidates, oldTitle, oldValue)` -> index
  or null, `modelStatus()`, `downloadModel()`. Re-find wired into Confirm value `?watch=` mode.
- Tests: `ai_repository_test` (fake `LlmService`: only missing fields asked, invalid -> one retry -> blank,
  refind returns only an index in range, prompt holds at most 8 candidates).
- Done: emulator: download -> "ready"; "let me know if the comedy show gets cheaper" fills via Tier 1;
  latency logged; performance-engineer and security-specialist APPROVE.

**[x] Slice 7 · T09 `feature/daily-checks`**
- `BackgroundService` (workmanager, top-level dispatcher), `NotificationService`, `WatchCheckRunner`
  (`lib/data/repositories/`, repositories only), `lib/domain/alert_policy.dart`; deep links; Check now;
  notification permission after the first save.
- Repositories: `CheckRepository.add(watchId, check)`; `WatchRepository.recordCheck(id, value, inStock,
  changedAt)`; `SettingsRepository` `alertSettings()`, `lastAlertAt(key)`, `markAlerted(key, time)` (phone).
- Tests: `alert_policy_test`, `watch_check_runner_test`.
- Done: Check now on Sony shows the wireframe 6 notification; tapping it opens `/watches/<sony id>`; the
  background task runs with the app closed (WorkManager debug trigger); a lost value -> Needs attention.

**[x] Slice 8 · T10 `feature/boards`** (boards on fake data merged; Add target with `?board=`, real
  values for Add my check, `BoardAlertRunner` and `evaluateAlerts()` on open done in T10b
  `feature/board-targets`; Share copies to the clipboard until D8 is answered)
- Screens 7 and 8 with Join/Create dialogs, target and members sheets, Share (`share_plus`); Add target
  through screens 3-4 with `?board=`. `lib/domain/board_alert_policy.dart`; runner covers board targets.
- View models: `BoardsViewModel` (`join(code, name)`, `create(name, myName)`), `BoardDetailsViewModel`
  (`isOwner`, targets with today's summary; `removeMember`, `leave`, `removeTarget`, `deleteCheck`,
  `addMyCheck`; `evaluateAlerts()` on open).
- Repository: `BoardRepository` `myBoards()`, `createBoard(name, myName)`, `joinWithCode(code, myName)`,
  `leave(bid)`, `board(bid)`, `members(bid)`, `removeMember(bid, uid)`, `targets(bid)`,
  `addTarget(bid, draft, candidate)`, `removeTarget(bid, tid)`, `checks(bid, tid, since)`,
  `addMyCheck(bid, tid, value, inStock)`, `deleteCheck(bid, tid, checkId)`, `counts(bid)`.
- `BoardAlertRunner` (with the check runner): for each target, evaluates today and the previous UTC day
  and alerts once per target-day; dedupe keys through `SettingsRepository.lastAlertAt/markAlerted`.
- Tests: `board_alert_policy_test`, `boards_view_model_test`, `board_details_view_model_test`.
- Done: emulator shows the three wireframe boards; Concerts matches wireframe 8; a second fake user joins
  with K7P-29Q and sees no owner-only actions.

**[x] Slice 9 · T11 `feature/settings`**
- Screen 9. `SecureStoreService`, `TicketmasterService` (Discovery API adapter used by `SourceRepository`
  when a key is saved).
- View model: `SettingsViewModel`. Repository: `SettingsRepository` `load()`, `save(...)`,
  `hasTicketmasterKey()`, `setTicketmasterKey(key)`, `clearTicketmasterKey()`.
- Tests: `settings_view_model_test` (defaults; key state is only "Saved securely"/"Not set"; key never in
  state), `ticketmaster_service_test` (fixture JSON -> "From" price + on sale; key absent from errors).
- Done: Settings matches wireframe 9; saving a key shows "Saved securely".

**[x] Slice 10a · T12a `feature/firebase`** (no owner dependency; fakes stay the default backend)
- Firebase repositories, `AuthService`, `AppConfig` (`LOOKOUT_BACKEND`), bounded check reads, offline
  writes, background dispatcher on the signed-in user, `firestore.indexes.json`, rules write-replay test.
  Contract suite runs the fakes and the Firestore repositories (fake_cloud_firestore).

**[ ] Slice 10b · T12b `feature/firebase-live`** (needs H3, H6; H7 rules and indexes deployed; H8 try-it)
- Flip the default backend to `firebase` and run on the owner's project (the seam is
  `liveFirebaseOptions()` and `AppConfig`). Done: the app runs on the owner's project; Firestore console
  shows a new watch and its check.

Original Slice 10 text (kept for the checklists):
- `AuthService`, `FirestoreService`; Firebase `AuthRepository`, `WatchRepository`, `CheckRepository`,
  `BoardRepository`; providers swapped; offline persistence; `firestore.indexes.json` with a
  collection-group field override on `members.uid`; counts via `count()` queries; board creation as one
  batch (board + join code + owner member).
- Test: `firestore_mappers_test` (map <-> model round trips, server timestamps, nulls); all others on fakes.
- Done: the app runs on the owner's project; Firestore console shows a new watch and its check; `lib/ui`
  has no Firebase import.
- Security notes from the T03 review (must hold in the Firebase AuthRepository):
  map `user-not-found`, `wrong-password`, `invalid-credential`, `invalid-email` to `wrongCredentials`;
  `sendPasswordReset` swallows `user-not-found`; never log or show raw Firebase messages; the auth gate
  waits for the first `authStateChanges` event before redirecting (no Sign in flash on cold start,
  notification deep links kept); every user-scoped provider is keyed on the uid so user B never sees
  user A's cached data (test: sign out, sign in as another user, nothing left over); the fake auth
  repository is never used in a release build. A test per error mapping.

**[x] Slice 11 · T13 `feature/rules`** (rules + 338 emulator tests done; deploy needs H7; CI job is owner-only, D24)
- `firestore.rules` from section 3, deny by default; `test/rules/` emulator tests (section 4); CI job.
- Done: `firebase emulators:exec --only firestore "npm --prefix test/rules test"` green; auditor findings
  fixed; deployed rules match the file after the owner approves.

**[ ] Slice 12 · T14 `feature/hardening`**
- Security audit fixes, `network_security_config.xml`, R8, performance budgets (ADR-0001), bug bash.
- Done: no open high/critical findings; budgets measured and written down; gate green.

**[ ] Slice 13 · T15 `feature/optional-ask-lookout`** (optional; only if T00-T14 are merged by Dec 5)
- Ask Lookout in the "+ Ask" box (`AiRepository.ask`), then change filter, then flight fares test adapter.
- Tests: `ask_lookout_test` (answers built from numbers only). Done: demo question answered on the emulator.

**[ ] Slice 14 · T16 `feature/release`**
- README, AGENTS.md "Run and test", `docs/demo/DEMO_STEPS.md` (steps only), release APK from CI.
- Done: release workflow artifact built; REQUIREMENTS.md checklist ticked except owner items.
- Part 1 done (S06): README, AGENTS.md Run and test, DEMO_STEPS, REQUIREMENTS ticks with evidence. Part 2 left: release APK, final ticks after T12.

## 2. Data model (Firestore)
All timestamps are written with `FieldValue.serverTimestamp()`. Nothing else is stored remotely
(settings, key, last-alert times, model files and request text stay on the phone; scores, reasons, counts
and alerts are computed).

**`users/{uid}/watches/{wid}`** (auto id). Created by the user's app on "Yes, save watch"; updated by Edit,
Pause/Resume, Confirm again and the check runner.
| Field | Dart | Firestore | Notes |
|---|---|---|---|
| type | `WatchType` | string | price, tickets, stock, page |
| title | `String` | string | 1-80 graphemes (client); rules cap 320 code points |
| sourceUrl | `String` | string | starts with `https://`, max 2048; never changes |
| sourceKind | `SourceKind` | string | ticketmaster, jsonld, microdata, locator |
| locator | `Locator` | map | `{path: string <= 300, index: int >= 0}`; structure only, no page text |
| condition | `Condition` | map | `{kind: belowTarget/goodDeal/backInStock/onSale/pageChange, threshold: number in (0,100000) or null, currency: 3-letter string}` |
| status | `WatchStatus` | string | active, paused, needsAttention |
| statusBeforePause | `WatchStatus?` | string/null | set on Pause, restored on Resume (active or needsAttention), null otherwise; the T13 rules must allow it |
| createdAt | `DateTime` | timestamp | server time; never changes |
| lastCheckedAt | `DateTime?` | timestamp/null | server time of the latest saved check |
| lastValue | `double?` | number/null | (0, 100000) |
| lastInStock | `bool?` | bool/null | on sale / in stock at the latest check |
| lastChangedAt | `DateTime?` | timestamp/null | page watches: server time of the last change |

**`users/{uid}/watches/{wid}/checks/{cid}`** (auto id). Created by the user's app (save, runner, Check now);
never updated; deleted only with the watch.
| value `double?` number/null (0,100000) | inStock `bool?` bool/null | checkedAt `DateTime` timestamp (server) | hash `String?` string/null (64 hex chars, page watches) |
|---|---|---|---|

**`boards/{bid}`** (auto id). Created by the creator's app, in one batch with the join code and the owner's
member record. Never updated or deleted in v1.
| name `String` 1-60 | ownerId `String` uid | joinCode `String` XXX-XXX | createdAt `DateTime` timestamp |
|---|---|---|---|

**`boards/{bid}/members/{uid}`** (id = member uid). Owner record created in the board batch; others
created by the joining user's app with a valid code.
| uid `String` (= id; collection-group query) | name `String` 1-30 | nameKey `String` (`DisplayName.key(name)`, lower-case, 1-120; id of the member's `names/{key}` doc) | role `String` owner/member | code `String` join code used | joinedAt `DateTime` timestamp |
|---|---|---|---|---|

**`joinCodes/{code}`** (id = code, e.g. `K7P-29Q`). Created in the board batch. Never updated or deleted.
| boardId `String` |
|---|

**`boards/{bid}/targets/{tid}`** (auto id). Created by the board owner's app (screens 3-4); never updated.
Fields: `title`, `type` (price/tickets/stock only), `sourceUrl`, `sourceKind`, `locator`, `condition`,
`createdAt`: same types and limits as the watch fields.

**`boards/{bid}/targets/{tid}/checks/{uid_yyyy-MM-dd}`** (id = member uid + `_` + UTC date). Created by each
member's app (runner or Add my check); never updated.
| value `double?` number (0,100000), null only when inStock is false | inStock `bool` | checkedAt `DateTime` timestamp (server) |
|---|---|---|

## 3. Access table (becomes `firestore.rules`)
Helpers: `me = request.auth.uid`; `member(bid)` = `exists(boards/bid/members/me)`; `owner(bid)` =
`get(boards/bid).ownerId == me`; `utcDay` = `request.time` date as `yyyy-MM-dd`. Every create checks the
exact key set and types from section 2. **Signed-out: deny on every cell. Any path not listed: deny.**

**User data** (`uid` = path segment)
| Collection · op | Owner of user doc (`me == uid`) | Other signed-in user | Signed-out |
|---|---|---|---|
| watches · get | allow | deny | deny |
| watches · list | allow | deny | deny |
| watches · create | allow if valid, `status == 'active'`, `createdAt == request.time`, `lastCheckedAt` null or `== request.time` | deny | deny |
| watches · update | allow only `title, condition, status, sourceKind, locator, lastCheckedAt, lastValue, lastInStock, lastChangedAt`; `type, sourceUrl, createdAt` unchanged; still valid; `lastCheckedAt`/`lastChangedAt` when changed `== request.time` | deny | deny |
| watches · delete | allow | deny | deny |
| checks · get | allow | deny | deny |
| checks · list | allow | deny | deny |
| checks · create | allow if `existsAfter(parent watch)` (first check is batched with the watch), keys within `{value, inStock, checkedAt, hash}`, `checkedAt == request.time`, value null or number in (0, 100000), hash null or 64-char string | deny | deny |
| checks · update | deny (create-only) | deny | deny |
| checks · delete | allow (used when deleting the watch) | deny | deny |

**Board data** (the board owner also has a member record; "member" below means a non-owner member)
| Collection · op | Board owner | Board member | Other signed-in user | Signed-out |
|---|---|---|---|---|
| boards · get | allow | allow | deny | deny |
| boards · list | deny (boards are found via members) | deny | deny | deny |
| boards · create | n/a (board exists) | n/a (board exists) | allow if `ownerId == me`, name 1-60, joinCode matches `^[A-HJKMNP-Z2-9]{3}-[A-HJKMNP-Z2-9]{3}$`, `createdAt == request.time`, `getAfter(joinCodes/joinCode).boardId == bid`, `existsAfter(members/me)` | deny |
| boards · update | deny (no rename in v1) | deny | deny | deny |
| boards · delete | deny (not in v1) | deny | deny | deny |
| members · get | allow (any record of the board) | allow (any record of the board) | allow only `members/{me}` (reads "not a member") | deny |
| members · list | allow | allow | deny | deny |
| members · collection-group list | allow only where `uid == me` | same | same | deny |
| members · create | deny (own record already exists; other uids denied) | deny (record exists; other uids denied) | allow own record only (id `== me == uid`, name 1-30, `joinedAt == request.time`), either (a) join: `role == 'member'`, `get(joinCodes/code).boardId == bid`; or (b) creator in the board batch: `role == 'owner'`, `!exists(boards/bid)`, `getAfter(boards/bid).ownerId == me`, `code == getAfter(boards/bid).joinCode` | deny |
| members · update | deny | deny | deny | deny |
| members · delete | allow any record except their own | allow own record only (leave) | deny | deny |
| joinCodes · get | allow | allow | allow (one code by id) | deny |
| joinCodes · list | deny | deny | deny | deny |
| joinCodes · create | deny (only in the board batch) | deny | allow if keys `{boardId}`, `!exists(boards/boardId)`, `getAfter(boards/boardId).ownerId == me`, `getAfter(boards/boardId).joinCode == code` | deny |
| joinCodes · update | deny | deny | deny | deny |
| joinCodes · delete | deny | deny | deny | deny |
| targets · get | allow | allow | deny | deny |
| targets · list | allow | allow | deny | deny |
| targets · create | allow if valid, type in price/tickets/stock, `createdAt == request.time` | deny | deny | deny |
| targets · update | deny | deny | deny | deny |
| targets · delete | allow | deny | deny | deny |
| board checks · get | allow | allow | deny | deny |
| board checks · list | allow | allow | deny | deny |
| board checks · create | allow on the member terms | allow if `member(bid)`, target exists, id `== me + '_' + utcDay`, keys `{value, inStock, checkedAt}`, `checkedAt == request.time`, inStock bool, value number in (0, 100000) or (null and `inStock == false`) | deny | deny |
| board checks · update | deny (create-only) | deny | deny | deny |
| board checks · delete | allow any check (bad checks) | deny (own too) | deny | deny |

Name reservation (T13): `boards/{bid}/names/{key}` holds `{uid}`, create-only. The member create must
`getAfter` the names doc `nameKey` with `uid == me`; the names create must `getAfter` the member doc with
`nameKey == key`, so each member has exactly one name doc, created in the same batch. The doc is deleted in
the batch that removes or lets the member leave (T12: the repository writes `nameKey = DisplayName.key(name)` on join and the create batch, and every leave or remove batch deletes `names/{nameKey}` together with the member doc; rules refuse the member delete otherwise). Rename stays denied in v1 (no member update).

Notes for the T13 rules author: rules see the state before the batch, so in the board-creation batch the
creator is still an "other signed-in user" (no board, no member record yet). The owner's member record
create is therefore case (b) of that column and must read the board with `getAfter()`, never `get()`;
the same holds for the boards and joinCodes creates, which only pass together in one batch.
The date check slices the id and compares `timestamp.date(y, m, d)` with `request.time.date()`, so a
backdated or future id fails and a second check the same day fails (it would be an update). Removing a
target deletes its checks first in batches of up to 500.

## 4. Tests
**Unit and widget (`flutter test`, fakes only).** The course minimum (3 on view models or repositories) is
met by slice 1-2 alone.
| File | Slice | Covers |
|---|---|---|
| `test/ui/shell_test.dart` | 0 | three tabs, tab switch |
| `test/ui/sign_in/sign_in_view_model_test.dart` | 1 | success, wrong password, empty fields, email in use, neutral reset message |
| `test/routing/auth_gate_test.dart` | 1 | signed out -> Sign in; signed in -> Watches |
| `test/ui/watches/watches_view_model_test.dart` | 2, 3 | All/Deals/Needs attention, pause/resume, delete |
| `test/ui/watch_details/watch_details_view_model_test.dart` | 2, 3 | Why text, not-found, edit keeps type and link |
| `test/domain/deal_score_test.dart` | 3 | Sony sample exact strings; n = 6 vs 7; flat prices; even-n median; p = 20 and v = 0.9 m inclusive; D < 7 drops "lowest"; above/at median; checks older than 60 days ignored; check at exactly now - 60 days included and 1 ms earlier excluded; whole days floor (41 d 23 h -> D = 41; first check 6 d 23 h ago -> N = 6); null values ignored; N < 60 label |
| `test/data/page_fetch_service_test.dart` | 4 | http refused; 127.0.0.1, 10/8, 172.16/12, 192.168/16, 169.254/16, ::1, fc00::/7 refused; redirect to private refused; > 3 redirects; > 2 MB; timeout |
| `test/data/extraction_service_test.dart` | 4 | JSON-LD Product/AggregateOffer/Event, microdata, text-only, prompt-injection text treated as data |
| `test/domain/price_text_test.dart` | 4 | currency parsing, `appearsInPage` |
| `test/ui/confirm_value/confirm_value_view_model_test.dart` | 4 | top candidate, pick another, save, confirm-again mode |
| `test/domain/intent_parser_test.dart` | 5 | fixtures >= 50, >= 85% exact, wireframe request exact |
| `test/domain/watch_draft_validator_test.dart` | 5 | enums, bounds, link must match |
| `test/ui/new_watch/new_watch_view_model_test.dart` | 5 | wireframe card, Next gating, blank on failure |
| `test/data/ai_repository_test.dart` | 6 | cascade order, one retry, refind index bounds |
| `test/domain/alert_policy_test.dart` | 7 | each condition kind, transitions, quiet hours across midnight, repeat-after |
| `test/data/watch_check_runner_test.dart` | 7 | value lost -> needsAttention, paused skipped, 20 h skip, check saved only if in page |
| `test/domain/board_alert_policy_test.dart` | 8 | 1 member no alert; 2 members same day alert; same member twice no; 2 members different days no; onSale first day only; member who checked first gets the alert on their next run (previous UTC day) or on opening Board details; member with no own check gets it; same target-day alerted once across runs and on reopening; day d-2 never alerted |
| `test/ui/boards/boards_view_model_test.dart` | 8 | join valid / wrong / already member; create shows code |
| `test/ui/board_details/board_details_view_model_test.dart` | 8 | owner-only actions hidden for members; leave; remove member |
| `test/ui/settings/settings_view_model_test.dart` | 9 | defaults; key never in state |
| `test/data/ticketmaster_service_test.dart` | 9 | fixture JSON; key absent from errors |
| `test/data/firestore_mappers_test.dart` | 10 | model <-> map round trips |

**Rules (`test/rules/`, `@firebase/rules-unit-testing`, emulator)**: one allowed test per allow cell and
these denials: signed-out on every collection; another user's watch get/list/create/update/delete; watch
create with an extra key, bad enum, `http://` link or client `createdAt`; watch update of `type`,
`sourceUrl` or `createdAt`; user check update; user check with client `checkedAt`, value 0, 100000,
negative or string; board get and target/check read by a non-member; boards list; board create with
another `ownerId` or without its join code; board update/delete; join with a wrong code or another board's
code; member record for another uid; self-assigned `role: 'owner'`; member update; member deleting another
member; owner deleting own record; collection-group list without `uid == me`; joinCodes list, update,
delete, create for a board that already exists; member target create/delete; target update; board check
with another uid, yesterday's or tomorrow's date, client `checkedAt`, value 0 or 100000, null value while
on sale; second board check the same day; board check update; member deleting a check.

## 5. Decisions for the owner
1. The interactive storyboard skill is skipped: the approved wireframes are the design (T01).
2. Steps the wireframes do not draw are dialogs or bottom sheets on the 9 routes, with no new routes:
   Create account, Forgot password, Pick another value, Edit/Delete watch, Join with code, Create board,
   Members list, target "Shared history" sheet (instead of a `/boards/:id/targets/:tid` page);
   "+ Add target" reuses screens 3-4 with `?board=`.
3. Members are shown by a name typed when joining or creating a board; emails are never shown to others.
4. A removed member can rejoin with the same code (no ban list or code rotation in v1).
5. Open, default kept until the owner decides: Share on Board details uses the Android share sheet
   (`share_plus`, added in T10) rather than copying the code to the clipboard.
6. Open, default kept until the owner decides: a board check on an onSale / backInStock target may have
   a null value only when `inStock == false` (not on sale / out of stock); an on-sale or in-stock check
   must carry a value (SPEC.md 4.6, rules in section 3).
7. On the x86_64 emulator Settings shows "FunctionGemma 270M, ready" instead of the wireframe's "Qwen3
   0.6B, ready" (ADR-0001); the Pixel shows Qwen3 0.6B.
