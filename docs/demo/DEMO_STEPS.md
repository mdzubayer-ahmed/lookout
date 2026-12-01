# Demo steps

Device: Pixel 9a emulator `emulator-5554`. Other items: see `docs/demo/T09-emulator-steps.md`.

## T08 On-device model
1. `flutter run -d emulator-5554`, sign in.
2. Settings tab: the Model row reads "FunctionGemma 270M, Download (<size>)". "Download on Wi-Fi only" is on.
3. Tap Download. Expected: "Downloading N%" grows. Tap Cancel, then Download again: it resumes.
4. Wait for "FunctionGemma 270M, ready".
5. Watches tab, New watch: type `tell me when the Sony WH-1000XM5 drops below 150` and a link; tap "Create watch with on-device AI".
   Expected: a watch card with type, title, alert and target filled; no "quick rules only" line.
6. With Wi-Fi off and "Download on Wi-Fi only" on, tap Download on a fresh install. Expected line: "Connect to Wi-Fi to download, or turn off Wi-Fi only."
7. Airplane mode on, New watch with another request. Expected: a card still fills.
8. Open a watch with Needs attention, tap "Confirm value" on its details screen. Expected: the highlighted value is the one
   closest to the old value.
9. Eval (optional): `flutter test integration_test/llm_eval_test.dart -d emulator-5554`. Expected: an
   `EVAL SUMMARY` line.
