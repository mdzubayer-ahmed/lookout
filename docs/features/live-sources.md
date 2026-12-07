# Live page reading on Confirm value and events parsing (B84, B85)

Branch `feature/live-sources-everywhere`. Owner bugs B84 and B85, found on the emulator with the Firebase backend.

## What it does for the user
- **Confirm value reads the real page.** With a real account (Firebase backend), Confirm value shows the price or
  status found on the link the user typed, not a sample price. Before this change it showed the wireframe 4 sample
  candidates for any link, even for a real account.
- **Events requests become the right watch.** "Tell me when the city events page updates" is a page watch. "Concert
  tickets under $80" and "event tickets" stay tickets watches. A request with a price or deal word is not turned into
  a tickets watch by the plural "events" alone.
- **A blank Link field says what to add.** Instead of "Fill this in", the Link field says: "Add the link of the page
  to watch. For events, use the venue, Ticketmaster or city events page." Lookout watches a page it is given; it does
  not search the web.

## How it works
View -> view model -> repository -> service:
- Confirm value (`lib/ui/confirm_value/`) asks `sourceRepositoryProvider` for candidates. That provider is in
  `lib/data/repositories/source_providers.dart`:
  ```dart
  final sourceRepositoryProvider = Provider<SourceRepository>((ref) {
    if (!ref.watch(appConfigProvider).liveSources) {
      return FakeSourceRepository(latency: const Duration(milliseconds: 400));
    }
    return ref.watch(runnerSourceProvider);
  });
  ```
  `runnerSourceProvider` (`lib/data/repositories/check_runner_providers.dart`) is the same chain the daily check uses:
  `TicketmasterSourceRepository` (event links, only when a key is saved in Settings) wrapping `PageSourceRepository`
  (`PageFetchService` + `ExtractionService`, ADR-0006). Confirm value and the daily check therefore read the same way.
- When live sources are on is decided in `lib/data/services/app_config.dart`:
  ```dart
  static bool parseLiveSources(String? raw, Backend backend) {
    if (backend == Backend.firebase) return true;
    return raw?.trim().toLowerCase() == 'true';
  }
  ```
  `AppConfig.fromEnvironment` passes `LOOKOUT_LIVE_SOURCES` and the backend to it. The `firebase` backend is always
  live (`LOOKOUT_LIVE_SOURCES=false` cannot turn it off). The `fake` and `emulator` backends stay on sample data
  unless built with `--dart-define=LOOKOUT_LIVE_SOURCES=true`. Owner decision D44 (live sources on by default once D21
  is closed); this branch applies it to the `firebase` backend.
- Events parsing is in `lib/domain/intent_parser.dart` (no model needed). `_pageCue` now counts `updates` as well as
  `update` and `updated`. `_ticketStrong` (tickets, concert, gig, festival, singular `event`, tour) always means
  tickets. The plural `events` (via `_ticketCue`) means tickets only when the text has no money amount and no deal
  word.
- The blank Link copy is `NewWatchCopy.linkNeeded` in `lib/ui/new_watch/new_watch_copy.dart`, returned by
  `NewWatchCopy.errorText` for a missing Link field.

## Data
Reads: the watched page (fetched by the phone, https only) and, for event links with a saved key, the Ticketmaster API.
Writes: nothing new. A confirmed value is saved on the watch as before. Page text and prompts stay on the device
(ADR-0003).

## Limits
- Real pages go through the safe fetch (ADR-0006): https only, private addresses blocked, 10 s deadline, 2 MB cap,
  `text/html` only, and the HTML guard node bounds. Owner decision D21 (HTML guard residual findings, STATE.md) must
  be closed (attribute and end-tag bounds on feature/html-guard-attr-cap, with security re-review) before this
  branch merges; see ADR-0006 for the bounds.
- A page that needs JavaScript or that shows no price in its HTML gives no candidate; the user sees the normal
  "could not find a value" path on Confirm value.
- Ticketmaster is used only with a key saved in Settings.
- **D56 (pending owner confirmation):** the `linkNeeded` copy is the owner's wording, but `SPEC.md:79` still says
  "Fill this in" for blank fields. The owner is to confirm and update SPEC.md; this change did not edit it. The events
  sentence shows for every watch type, not only tickets; whether to limit it to tickets cards is also open in D56.

## Tests
- `test/bugs/live_sources_default_test.dart`, group "live sources default (B84)": on for Firebase when not given; off
  for fake and emulator when not given; `true` turns it on anywhere and `FALSE` cannot turn off Firebase; Confirm
  value uses `FakeSourceRepository` only without live sources and `TicketmasterSourceRepository` with them.
- Same file, group "events requests (B85)": `events` makes an events watch; a page-update request about an events page
  stays a page watch; a bare `events` with a price or deal word stays a price watch; a singular `event` with a price
  or deal word stays tickets; a missing link asks for the page instead of "Fill this in".
