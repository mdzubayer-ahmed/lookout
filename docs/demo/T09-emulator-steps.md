# T09 daily checks: emulator steps (criteria 9-12)

App id: `ca.mun.mzahmed.lookout`. Device: Pixel 9a emulator `emulator-5554` (Android 13+).
Task name: `lookout.daily`. Notification channel: "Lookout alerts".

## 0. Build and install
1. `cd` to the repo root, then `flutter pub get`.
2. `flutter build apk --debug` (needed first; no Android SDK was available in the cloud). Expected: `build/app/outputs/flutter-apk/app-debug.apk` built with no error.
3. Start the emulator, check `flutter devices` lists `emulator-5554`.
4. `flutter install -d emulator-5554` (or `adb install -r build/app/outputs/flutter-apk/app-debug.apk`).
5. `adb shell pm clear ca.mun.mzahmed.lookout` for a clean first run, then open the app and sign in.

## 1. Criterion 9: Check now, Sony notification text
1. Watches tab: open the Sony WH-1000XM5 watch (sample data, target $150).
2. Tap "Check now". Expected: spinner shows, button disabled, then the screen updates ("Last check" is now).
3. If the Android 13 permission dialog shows (first saved watch), tap Allow. If you skipped it, tap "Turn on" in the Watches banner.
4. Pull down the shade. Expected: channel "Lookout alerts", title `Sony WH-1000XM5: $<value>`, body a reason such as "At or below your $150 target" or "Lowest in N days, P% below median".
5. If no alert shows, the value is above target and not a deal: that is correct, not a bug. Try a watch whose target is above the current price.

## 2. Criterion 10: tapping opens /watches/<id>
Warm:
1. With the app open on the Boards tab, send it to the background (Home button).
2. Tap the Sony notification. Expected: Lookout comes forward on the Sony watch details screen (not Watches list).

Cold:
1. `adb shell am force-stop ca.mun.mzahmed.lookout`.
2. Trigger another alert (section 3 force-run, with the app closed), then tap the notification.
3. Expected: app starts and lands on the watch details screen; Back goes to Watches.
4. Signed out case: sign out, tap a notification. Expected: Sign in first, then the watch opens.

## 3. Criterion 11: background run with the app swiped away
1. Open the app once so the task is registered. Swipe it away from Recents (`adb shell am force-stop ca.mun.mzahmed.lookout` is equivalent).
2. List the job: `adb shell dumpsys jobscheduler | grep -B2 -A12 ca.mun.mzahmed.lookout`. Expected: one job for the package (the periodic `lookout.daily`) with constraints connected network and battery not low.
3. Force-run it. Take the job id N and the service from step 2, then:
   `adb shell cmd jobscheduler run -f ca.mun.mzahmed.lookout N`
   (`-f` ignores constraints and the period.) If the id is unclear, also try
   `adb shell cmd jobscheduler run -f ca.mun.mzahmed.lookout 0`.
4. Watch the log: `adb logcat -s flutter WM-WorkerWrapper WM-Processor`. Expected: the worker starts and ends with success, no crash. The 20 h rule applies, so watches checked in the last 20 h are skipped. To force fresh checks, wait or edit a watch so its last check is old (or use Check now earlier than 20 h ago and accept the skip).
5. Expected result: the app was not running, yet an alert shows in the shade for a watch that meets its condition, and Lookout "Last check" is updated on open.
6. Run step 3 twice within 20 h. Expected: no second check added for the same watch (chart point count unchanged).
7. Idempotence of the job itself: `adb shell dumpsys jobscheduler | grep -c ca.mun.mzahmed.lookout` after reopening the app several times does not grow (unique task, keep policy).

## 4. Criterion 12: lost value gives Needs attention once
1. Create or pick a page or price watch whose locator can be broken (use a test page you control, or turn on airplane mode for a failure test, which must NOT change anything: transient failures do nothing).
2. With network on, make the value disappear from the page (or point the watch at a page without the value), then force-run the job (section 3 step 3).
3. Expected: the watch shows status Needs attention with the banner "Lookout could not find the value on the page. Confirm it again."; one notification titled `<short title>: needs attention`, body "Open Lookout to fix this watch."
4. Force-run again. Expected: no second needs-attention notification.
5. Tap "Confirm value", confirm again, then force-run when the value is back. Expected: the watch becomes active again.
6. Airplane mode check: force-run offline. Expected: no status change and no notification.
