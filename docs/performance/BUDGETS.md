# Performance budgets (T14, S11)

Budgets come from ADR-0001 (`docs/adr/0001-on-device-model-strategy.md`, "Budgets"). This page records what was
measured and what is still open. Nothing here is estimated: an unmeasured item says "owner to measure".

## How the cloud numbers were taken

`flutter test test/perf` (file `test/perf/perf_budgets_test.dart`). Each case warms up, then takes the median of
5 to 9 `Stopwatch` runs, in the Dart VM on the cloud runner (x86_64 Linux, JIT, no device). They are a regression
guard for the pure Dart hot paths. They say nothing about phone speed. The test asserts at most about 5x the
measured median (at least 50 ms on the sub-10 ms cases) so a shared runner does not flake (see B44).
Observed variance on the same runner: up to 3x between runs on the small cases (extraction of the largest fixture ran 1.4 to 4.6 ms; worst run 4.6 ms). Ceilings for medians under 10 ms are therefore at least 50 ms.

## Hot paths measured on the cloud runner

| Path | Workload | Budget or target | Median (run 1 / run 2) | CI ceiling | Verdict |
|---|---|---|---|---|---|
| Tier 0 intent parse | 61 fixture requests (`test/ai/fixtures.json`) | under 5 ms per request (ADR-0001) | 4.8 / 6.8 ms total, 0.08 / 0.11 ms per request | 50 ms total | Met (about 45x under budget) |
| Candidate extraction, small | largest HTML fixture, 612 B | none set | 2.8 / 1.4 ms | 50 ms | Documented |
| Candidate extraction, large | synthetic 200 KB page (largest fixture plus filler paragraphs) | none set | 63.8 / 62.1 ms | 320 ms | Documented |
| DealScore | 60 days of checks, 100 calls | none set | 1.4 / 1.5 ms (about 15 us per call) | 50 ms | Documented |
| Alert policy | 200 watches, 60 checks of history each | none set | 2.2 / 2.2 ms | 50 ms | Documented |
| Watches list view model | 200 watches with 60 checks each, fake repositories, cold container to 200 cards | none set | 88.6 / 85.1 ms | 450 ms | Documented |
| Background runner | `runDaily` over 50 fake watches, fake source | none set | 30.1 / 29.8 ms | 150 ms | Documented |

Notes:
- No hot-spot was found, so `lib/` is unchanged by this track.
- Extraction cost grows with page size. The run is synchronous in the test. In the app,
  `ExtractionService.analyzeAsync` moves pages above `isolateThreshold` to a killable isolate. The threshold in
  code is 16 KB (`lib/data/services/extraction_service.dart`), lower than the 200 KB the performance brief names,
  so pages above 200 KB are always in an isolate. The page fetch caps bodies at 2 MB
  (`PageFetchService.maxBytes`) and the extractor scans at most 2 MB. A 2 MB page was not timed here.
  Extrapolating from 200 KB is not a measurement.
- The runner figure is the fake source with no network. Real background time is dominated by page fetches and is
  bounded by the code: start cutoff 7 min 30 s, per-watch timeout 60 s (`WatchCheckRunner`).
- Runner and view model use in-memory fakes, so Firestore latency is not included.

## Budgets that need the Pixel 9a emulator

| Budget (ADR-0001) | Target | Measured | Verdict |
|---|---|---|---|
| App cold start, no model load | under 1.5 s | owner to measure | open |
| Tier 1 card fill, warm | under 1.5 s on a Pixel | see model rows below | open |
| Peak extra RAM, model loaded | under 600 MB | owner to measure | open |
| APK size, release, no model | under 40 MB | owner to measure | open |

Model numbers from the owner's emulator run of `integration_test/llm_eval_test.dart` (reported by the owner,
not re-run in the cloud): p50 2673 ms, p95 4669 ms, first call 14122 ms. The first call includes model load.
The Tier 1 "warm under 1.5 s" budget is not met on the emulator by these numbers (p50 2673 ms). The emulator is
x86_64 and ADR-0001 says Tier 2 is arm64 only, so this is not the Pixel number. Record as "documented, owner to
re-measure on a real arm64 Pixel". Do not report it as met.

Design properties that support the budgets (read from code, not timed): `maxTokens` is 1024
(`lib/data/services/llm_engine.dart`); the model idle close defaults to 60 s (`EdgeLlmService`); the daily task
is one `registerPeriodicTask` (24 h, network connected, battery not low, `keep` policy) in `BackgroundService`.
Exponential backoff is not set on that registration; that is a gap against the performance brief and is recorded
here rather than fixed in this track.

## Owner to measure on the Pixel 9a emulator

Start the emulator first (`flutter devices` shows `emulator-5554`).

1. Cold start (run 5 times, take the median of `TotalTime`; each run starts from a stopped process):
   ```
   flutter build apk --release
   adb install -r build/app/outputs/flutter-apk/app-release.apk
   adb shell am force-stop ca.mun.mzahmed.lookout
   adb shell am start -W -n ca.mun.mzahmed.lookout/.MainActivity
   ```
   The application id is `ca.mun.mzahmed.lookout` (`android/app/build.gradle.kts`). `TotalTime` is time to first frame. Compare against 1500 ms.
   Do this on the default `fake` backend, with no model installed.
2. Model first load, p50 and p95 latency:
   ```
   flutter test integration_test/llm_eval_test.dart -d emulator-5554
   ```
   Read the line `p50=...ms p95=...ms first=...ms`.
3. Peak RAM with the model loaded: load the model, then
   `adb shell dumpsys meminfo ca.mun.mzahmed.lookout` and note TOTAL PSS. Subtract the same reading before loading.
4. Background run duration: with a few watches saved,
   `adb shell cmd jobscheduler run -f ca.mun.mzahmed.lookout <jobId>` (find the id with
   `adb shell dumpsys jobscheduler | grep ca.mun.mzahmed.lookout`), then read the duration between the start and end
   of the run in `adb logcat`. Alternatively time "Check now" over the same watches.
5. APK size, per ABI, R8 on (the first command gives per-ABI sizes; `--analyze-size` is rejected with multiple ABIs, so the second gives the arm64 breakdown):
   ```
   flutter build apk --release --split-per-abi
   flutter build apk --release --target-platform android-arm64 --analyze-size
   ls -l build/app/outputs/flutter-apk/*.apk
   ```
   Compare the arm64-v8a size with 40 MB. Also confirm shrinking is on: `android/app/build.gradle.kts` has no explicit
   `isMinifyEnabled` or `isShrinkResources` in the release block, so check the build output for R8 and add them if
   the Flutter default does not apply. No model files are bundled (ADR-0001).

Fill the "Measured" column above with these numbers and the date.
