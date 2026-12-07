# Lookout

Lookout watches the web for you. Tell it in plain words what you are waiting for, and a small language
model **running on your phone** turns it into a watch. It checks once a day and alerts you only when the
condition is met or the price is a real deal, with the reason. COMP 4768 (Fall 2026) course project.

- Proposal: [docs/proposal/PROPOSAL.md](docs/proposal/PROPOSAL.md)
- Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · decisions in [docs/adr](docs/adr)
- Roadmap: [docs/ROADMAP.md](docs/ROADMAP.md) · board: [ops/BACKLOG.md](ops/BACKLOG.md)
- Rules for coding agents: [AGENTS.md](AGENTS.md)

## Features
The app runs on the real Firebase project (`your-firebase-project`) by default (T12b): accounts use Firebase Auth and
watches, checks and boards are stored in Cloud Firestore behind the committed security rules. Test accounts for
grading are given in the Brightspace submission (never in this repository). A build switch (`LOOKOUT_BACKEND`, see
Run) gives in-memory sample data (`fake`) or the local Firebase emulators instead. Settings, the Ticketmaster key
and the downloaded model stay on the phone.
- Sign in, create an account, reset a password (Firebase Auth; sample accounts on the phone with the `fake` backend). Create an account with an email and a password of 6+ characters.
- Watches list with All / Deals / Needs attention filters and a status line per watch.
- Watch details: value, status, 60-day chart with median and target lines, the "Why" reason, Check now, Edit, Pause or Resume, Delete.
- Deal score computed from the check history (good deal, percent below the median), never stored.
- New watch: type what you are waiting for and a link; "Create watch with on-device AI" fills a watch card you can edit.
- Confirm value: highlights the price or status it found and you confirm it or pick another value. With the `firebase` backend it reads the real page (safe reader: https only, address and size limits); the default fake and emulator builds show sample candidates unless built with `--dart-define=LOOKOUT_LIVE_SOURCES=true` ([docs/features/live-sources.md](docs/features/live-sources.md)). A lost value is re-found the same way (Needs attention, then Confirm value).
- On-device model: download it in Settings; it fills the watch card and re-finds a lost value, all on the phone ([docs/features/T08.md](docs/features/T08.md)).
- Daily checks in the background (about every 24 h, on sample data by default) and Check now, with alerts only for a met condition or a real deal, quiet hours and repeat-after; tapping an alert opens the watch ([docs/demo/T09-emulator-steps.md](docs/demo/T09-emulator-steps.md)).
- Boards: create a board or join one with a code, share the code, see targets and members; the owner adds and removes targets and members; members add their own daily check, and a board alert needs two different members.
- Settings: quiet hours, repeat-alert interval, model download (Wi-Fi only switch), Ticketmaster key (stored securely), account and sign out.
- Hardening: app data is excluded from backup and cleartext traffic is blocked (Android config plus https-only checks in the fetch, download and Ticketmaster code; [docs/features/T14.md](docs/features/T14.md)).
- Firebase repositories (Auth, Firestore) behind a build switch; the default stays on-phone sample data. Signing out wipes the cached Firestore data ([docs/features/T12a.md](docs/features/T12a.md), [docs/features/T14.md](docs/features/T14.md)).

The live Firebase backend is off by default until the rules are deployed (T12b). `firestore.rules` and its emulator tests (`test/rules/`) are on main.

Performance budgets and how they were measured: [docs/performance/BUDGETS.md](docs/performance/BUDGETS.md). Emulator steps for every feature: [docs/demo/DEMO_STEPS.md](docs/demo/DEMO_STEPS.md). Changes: [CHANGELOG.md](CHANGELOG.md).

## Run
Needs Flutter and an Android emulator or phone (Pixel 9a emulator `emulator-5554` is the reference).
```
flutter pub get
flutter run -d emulator-5554     # see `flutter devices` for your device id
```
Backends, chosen with `--dart-define=LOOKOUT_BACKEND=<value>`:
- `firebase` (default): the real project `your-firebase-project`. The release APK uses it.
- `fake`: in-memory sample data (the wireframe watches and board), no Firebase. `--dart-define=LOOKOUT_BACKEND=fake`.
- `emulator`: the local Firebase emulators. Start them first with
  `firebase emulators:start --only firestore,auth --project demo-lookout`, then
  `flutter run -d emulator-5554 --dart-define=LOOKOUT_BACKEND=emulator` (debug builds only; host
  `--dart-define=LOOKOUT_EMULATOR_HOST=...`, default `10.0.2.2`).

`--dart-define=LOOKOUT_LIVE_SOURCES=true` lets Confirm value and the daily check read real pages on the fake or emulator backend; the `firebase` backend always reads real pages.

## Test
```
bash ops/scripts/gate.sh     # format, analyze, architecture and privacy guards, secret scan, tests (same as CI)
flutter test
flutter test integration_test/llm_eval_test.dart -d emulator-5554   # on-device model eval (emulator)
npm --prefix test/rules ci   # once, then:
firebase emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test"   # Firestore rules tests (needs Node 18+, Java 11+)
```
Without a global Firebase CLI, use `npx --yes firebase-tools@13.29.1 emulators:exec ...` ([test/rules/README.md](test/rules/README.md)).

## Build
```
flutter build apk --release   # build/app/outputs/flutter-apk/app-release.apk (needs the Android SDK)
```
