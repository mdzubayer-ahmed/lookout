# Lookout

Lookout watches the web for you. Tell it in plain words what you are waiting for, and a small language
model **running on your phone** turns it into a watch. It checks once a day and alerts you only when the
condition is met or the price is a real deal, with the reason. COMP 4768 (Fall 2026) course project.

- Proposal: [docs/proposal/PROPOSAL.md](docs/proposal/PROPOSAL.md)
- Architecture: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) · decisions in [docs/adr](docs/adr)
- Roadmap: [docs/ROADMAP.md](docs/ROADMAP.md) · board: [ops/BACKLOG.md](ops/BACKLOG.md)
- Rules for coding agents: [AGENTS.md](AGENTS.md)

## Features
- On-device model: download it in Settings; it fills the watch card and re-finds a lost value, all on the phone ([docs/features/T08.md](docs/features/T08.md)).
- Firebase repositories (Auth, Firestore) behind a build switch; the default stays on-phone sample data ([docs/features/T12a.md](docs/features/T12a.md)).

## Run
```
flutter pub get
flutter run -d emulator-5554
```
Backends, chosen with `--dart-define=LOOKOUT_BACKEND=<value>`:
- `fake` (default): in-memory sample data, no network.
- `emulator`: the local Firebase emulators. Start them first with
  `firebase emulators:start --only firestore,auth --project demo-lookout`, then
  `flutter run -d emulator-5554 --dart-define=LOOKOUT_BACKEND=emulator` (debug builds only; host
  `--dart-define=LOOKOUT_EMULATOR_HOST=...`, default `10.0.2.2`).
- `firebase`: the real project (not enabled by default; see the T12a feature doc).

`--dart-define=LOOKOUT_LIVE_SOURCES=true` lets the daily check read real pages.

## Test
```
bash ops/scripts/gate.sh     # analyze + tests + architecture guard + secret scan (same as CI)
flutter test
flutter test integration_test/llm_eval_test.dart -d emulator-5554   # on-device model eval (emulator)
```
