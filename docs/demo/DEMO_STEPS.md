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

## T12a Firebase repositories
Default (fake backend):
1. `flutter run -d emulator-5554`. Expected: the app starts as before; sign in shows the sample watches and boards.

Emulator backend (needs Node, Java and the Firebase CLI):
1. In a terminal: `firebase emulators:start --only firestore,auth --project demo-lookout`. Wait for "All emulators ready".
2. In another terminal: `flutter run -d emulator-5554 --dart-define=LOOKOUT_BACKEND=emulator` (debug build).
3. Sign in screen: create an account with any email and a password of 6+ characters. Expected: the Watches tab opens empty.
4. New watch: create a watch. Expected: it appears in Watches. Stop the app and run it again with the same command. Expected: no Sign in flash, the watch is still there.
5. Settings: sign out, create a second account. Expected: Watches and Boards are empty.
6. Wrong password on sign in. Expected: "Wrong email or password.", no Firebase text.
