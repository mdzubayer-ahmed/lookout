# Demo steps

Device: Pixel 9a emulator `emulator-5554`. Other items: see `docs/demo/T09-emulator-steps.md`.

## T08 On-device model
1. `flutter run -d emulator-5554`, sign in.
2. Settings tab: the Model row reads "FunctionGemma 270M, Download (<size>)". "Download on Wi-Fi only" is on.
3. Turn Wi-Fi off (mobile data stays on), leave "Download on Wi-Fi only" on, tap Download. Expected line: "Connect to Wi-Fi to download, or turn off Wi-Fi only."
4. Turn Wi-Fi on, tap Download. Expected: "Downloading N%" grows. (Resume check, optional: turn Wi-Fi off partway, turn it back on, tap Retry; the percent restarts near where it stopped.)
5. Wait for "FunctionGemma 270M, ready".
6. Watches tab, New watch: type `let me know if those Sony headphones get cheap` and a link; tap "Create watch with on-device AI".
   Expected: a watch card with type, title, alert and target filled; no "quick rules only" line.
7. Airplane mode on, New watch with another request. Expected: a card still fills.
8. Airplane mode off. Watches tab, filter "Needs attention", open a watch, tap "Confirm value" in the banner. Expected: the model highlights the candidate it judges to be the same value as before; with no answer the top candidate is highlighted.
9. Eval (optional): `flutter test integration_test/llm_eval_test.dart -d emulator-5554`. Expected: an
   `EVAL SUMMARY` line.
