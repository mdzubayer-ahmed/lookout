# ADR-0007: Background checks: isolate, budget and delivery

Status: accepted (2026-11-30). Owner: flutter-developer. Related: ADR-0001, ADR-0003, ADR-0006.

## Context
SPEC 4.4 and 4.5 ask for one daily check of every watch while the app is closed, alerts with repeat and
quiet-hours rules, and a Check now button that does the same work for one watch.

## Decision
1. One unique periodic WorkManager task `lookout.daily`, 24 h, network connected, battery not low, policy
   `keep` (registering again on every start never resets the schedule).
2. The top-level `callbackDispatcher` (lib/data/services/background_dispatcher.dart,
   `@pragma('vm:entry-point')`) builds its own `ProviderContainer`, runs `WatchCheckRunner.runDaily()`,
   disposes the container and always returns true (a failed run is retried by the next day's run, not early).
   It must not reach lib/ui, lib/routing, Material or any model code: `test/architecture/background_imports_test.dart`
   walks its import graph. The model is never loaded in the background (SPEC 4.4).
3. Pages are read only through `SourceRepository.read`, which uses `ExtractionService.analyzeReadAsync`
   (a killable isolate for large pages, ADR-0006). The runner never sees or logs page text; errors in the
   task are swallowed without printing.
4. Budget: no new check starts after 7.5 minutes, and one watch is cut off after 60 s (injected clock); one page read has a 60 s safety timeout;
   One watch's steps also check the 60 s deadline before saving a check, before changing its status and before
   delivering a notice. Dart cannot cancel a running future, so a step already in flight when the deadline passes
   (one repository write) can still finish; nothing new starts after it.
   One failing watch never stops the others. A watch checked in the last 20 h is skipped, and a scheduled
   check has the id `<watchId>_<yyyy-MM-dd>` (UTC), so two runs on one day save one check. Check now uses
   `<watchId>_<microseconds>` and ignores the 20 h rule.
5. Lost values: transient failures (timeout, network, DNS, HTTP status) change nothing. Any other failure
   makes an active watch Needs attention and sends "needs attention" once, on the transition only.
6. Alerts: `AlertPolicy` (pure) decides, `AlertCenter` applies Repeat alert after (default 3 days),
   the board target-day key, notification permission and quiet hours (default 22:00 to 08:00 local).
   Last-alert times are in `SettingsRepository` on `SharedPreferencesAsync`, which reads from disk on every call,
   so the app and the background isolate agree. Nothing goes to Firestore.
   `WatchCheckRunner`, `AlertCenter` and `firstValue` live in `lib/data/repositories/` (orchestration over repositories; no separate `checks/` folder).
   Quiet-hours edges across a daylight-saving change (Nov 1 2026, Mar 14 2027) are not unit tested: the Dart VM
   reads the zone once at start, so a test cannot set it. `quietHoursEnd` builds the end with the local
   `DateTime` constructor, which the platform resolves for that day.
7. Held alerts (owner decision D18): an alert raised in quiet hours is scheduled with
   `flutter_local_notifications` `zonedSchedule` at the end of quiet hours, in UTC,
   `AndroidScheduleMode.inexactAllowWhileIdle`. No exact-alarm permission; the plugin's boot receiver re-arms it
   after a reboot. Chosen over a delayed one-off WorkManager task because the notification text and route are
   already in the alarm, nothing has to run Dart when it fires, and the alert is not subject to WorkManager's
   battery deferral. The key is marked alerted when the alert is held, so a second run does not queue another.
8. Check now during quiet hours is held until 8 a.m. like any alert (D20).
9. Live pages (D19): until the Firebase slice (T12) the runner's source is `FakeSourceRepository`; build with
   `--dart-define=LOOKOUT_LIVE_SOURCES=true` for real pages. Until T12 the watches and checks are in-memory, so
   the background isolate rebuilds the fake seed and mirrors the fake signed-in user.
10. Notification payload is only the route. `routeForPayload` accepts `/watches/<id>` and `/boards/<id>` with an id of
    1 to 64 characters from A-Z a-z 0-9 _ - and opens Watches for anything else (including `/watches/new`).

## Consequences
- Android 13+ permission is asked once, after the first saved watch; the Watches banner "Turn on" asks again
  (Android stops showing the dialog after two refusals; then the user must use system settings).
- A tap while signed out lands on Sign in; the target route is not kept (T12 can add it with the auth gate).
- Board target checks and `BoardAlertRunner` are built on `AlertCenter` in T10b.

## Firebase backends (T12a notes)
- Cold Firebase init + auth restore time and RSS in the background isolate, and the APK size delta of
  firebase_auth/cloud_firestore, are not measured yet; measure on device (H8/H15). No number is quoted until then.
- The run never calls `firestore.terminate()`: FlutterFire shares one Firestore instance per process across engines
  and WorkManager runs in the app's process, so it would cut the open app's live listeners.
- `myBoards` opens 2B+1 listeners (members and targets per board, plus the collection group). Accepted for B <= 5;
  follow-up in T14 (count aggregates or denormalised counts).
