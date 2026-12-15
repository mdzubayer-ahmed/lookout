# Demo steps

Device: Pixel 9a emulator `emulator-5554`. Steps only. Sections 0-13 use in-memory sample data (`--dart-define=LOOKOUT_BACKEND=fake`), so the data is the same on every start. The Firebase steps need your own Firebase project (T12b, section 14). Section 12 uses the Firebase emulator backend. For the default Settings values (10.1) and the permission dialog (5.3), start from a fresh install: `adb shell pm clear ca.mun.mzahmed.lookout`. Items marked **[owner setup]** need something only the owner can do.

## 0. Start
1. `flutter pub get`, then `flutter run -d emulator-5554 --dart-define=LOOKOUT_BACKEND=fake`. Expected: the Sign in screen.

## 1. Sign in (T03)
1. Tap "Sign in" with both fields empty. Expected: "Enter your email" and "Password must be at least 6 characters".
2. Type `ana@example.com` and `secret1`, tap "Sign in". Expected: "Wrong email or password." (no account yet).
3. Tap "Create an account". Expected: the Watches tab opens. This first account owns the sample board "Concerts in St. John's".
4. Settings tab, tap "Sign out". Expected: Sign in.
5. Type `ana@example.com`, tap "Forgot password?". Expected: "If an account exists for that email, a reset link is on its way."
6. Sign in again with `ana@example.com` and `secret1`. Expected: Watches.

## 2. Watches list (T04)
1. Watches tab. Expected: four sample cards: Sony WH-1000XM5 (Good deal), Jazz night tickets, MUN exam schedule page, Winter tires 205/55R16 ("! Needs attention").
2. Tap the "Deals" chip. Expected: only watches that are a good deal or at target.
3. Tap "Needs attention". Expected: Winter tires only.
4. Tap "All".

## 3. Watch details and deal score (T05)
1. Tap Sony WH-1000XM5. Expected: big value, status chip, 60-day chart with a dashed "median" line and a dotted "target $150" line, a "Why:" line (percent below the median), "Last check", "Source ... checks".
2. Tap Jazz night tickets. Expected: value "From $79" and a chart.
3. Tap MUN exam schedule page. Expected: no chart, "Last change: <date>".
4. On Sony, tap "Pause". Expected: chip "Paused", button now "Resume". Tap "Resume".
5. Tap "Edit". Change the target value, tap "Save". Expected: the target line moves.
6. Open MUN exam schedule page, tap "Edit", then "Delete watch", then confirm. Expected: back on Watches without that card.

## 4. New watch with on-device AI (T07, T08)
1. Watches tab, tap "+ Ask". Expected: "New watch", card hidden.
2. Type `Tell me when these headphones drop under $150 or are a real deal` and the link `https://www.bestbuy.ca/en-ca/product/sony-wh1000xm5`.
3. Tap "Create watch with on-device AI". Expected: "Reading your request on this phone..." then the card: Type Price, Source bestbuy.ca product page, Alert at most $150 or good deal, Checks about once a day.
4. Without the model downloaded, expected: "Using quick rules only. Download the model in Settings for better results." (the card still fills).
5. Tap "Edit", change the target, tap "Done". Tap "Next".

## 5. Confirm value and the watch engine (T06)
1. After "Next". Expected: "Opening the page...", then "Is this the price you mean?" with $129.99 highlighted, "Was $179.99", "In stock · Ships to NL", "Found in: product data (JSON-LD)", "The number appears in the page."
2. Tap "Pick another value". Expected: a sheet of numbered values. Choose one. Expected: the highlight moves.
3. Tap "Yes, save watch". Expected: Watches with "Watch saved" and the new card at the top.
   On a fresh install, the first saved watch opens the Android notification permission dialog (tap Allow). If it was refused, the Watches banner "Turn on" asks again.
4. Open the Winter tires watch (Needs attention). Expected: banner "Lookout could not find the value on the page. Confirm it again." Tap "Confirm value", then "Yes, use this value". Expected: back on the watch, status active.

## 6. On-device model download (T08) **[owner setup: model download needs network and about 284 MB to 629 MB; H15]**
1. Settings tab. Expected: Model row "<model>, Download (<size>)"; "Download on Wi-Fi only" is on.
2. Turn Wi-Fi off (mobile data stays on), tap Download. Expected: "Connect to Wi-Fi to download, or turn off Wi-Fi only."
3. Turn Wi-Fi on, tap Download. Expected: "Downloading N%" grows.
4. Optional resume check: turn Wi-Fi off partway, back on, tap Retry. Expected: the percent restarts near where it stopped.
5. Wait for "<model>, ready".
6. Watches, "+ Ask": type `let me know if those Sony headphones get cheap` and a link, tap "Create watch with on-device AI". Expected: a card with type, title, alert and target filled; no "quick rules only" line.
7. Airplane mode on, create another request. Expected: a card still fills.
8. Airplane mode off. Sign out and sign in again (the sample watches reset). Open a Needs attention watch, tap "Confirm value". Expected: the model's pick is highlighted (else the top candidate).
9. Optional eval: `flutter test integration_test/llm_eval_test.dart -d emulator-5554`. Expected: a line `EVAL SUMMARY ... usedModel=N modelFilled=N`. If `modelFilled` is 0, the `llm raw ...` lines show the model's reply (debug builds only).

## 7. Daily checks and notifications (T09)
The full procedure, with adb commands for the background run, is in [T09-emulator-steps.md](T09-emulator-steps.md). Short form:
1. Sign out and sign in again (the sample watches reset).
2. Open Sony WH-1000XM5, tap "Check now". Expected: spinner, then "Last check" is now.
3. Pull down the shade. Expected: channel "Lookout alerts", title `Sony WH-1000XM5: $<value>`, a reason body, only if the condition is met or it is a real deal.
4. Tap the notification with the app in the background. Expected: Lookout opens on that watch.
5. Force-run the daily job (T09-emulator-steps.md section 3). Expected: success in `adb logcat`, no duplicate check within 20 h.

## 8. Boards (T10)
1. Boards tab. Expected: "Concerts in St. John's", and two other boards with counts such as "8 members · 3 targets".
2. Tap "+ Create board", enter a board name and your name, tap "Create". Expected: Board details with a new code "Join code: XXX-XXX".
3. Tap "Share". Expected: "Join text copied. Paste it into a message." (the code goes to the clipboard).
4. Back to Boards. Tap "Join with code", enter `K7P-29Q` and a name, tap "Join". Expected: "You are already on this board." and the board opens. Back to Boards, "Join with code" again, enter `ZZZ-ZZZ` and a name. Expected: "That code does not match a board." Back to Boards, "Join with code" again, enter `K7P-29Q` and leave the name blank. Expected: "You are already on this board." and the board opens.
5. Open "Concerts in St. John's". Expected: targets (Jazz night, Comedy, Hockey) with "seen by N", "Members (8)".
6. Tap "Members (8)". Expected: names with an "Owner" tag and "Remove" per member.
7. Sign out, create a second account (`sam@example.com`, `secret2`). Boards is empty. Tap "Join with code", enter `K7P-29Q` and a name. Expected: the board opens as a member (no "+ Add target", "Leave board" in Members).

## 9. Board targets (T10b)
1. As the first account, open "Concerts in St. John's", tap "+ Add target". Expected: "New target"; types limited to price, tickets, stock.
2. Type a request and link, tap "Create watch with on-device AI", then "Next". Expected: Confirm value with the button "Yes, add target".
3. Tap "Yes, add target". Expected: back on the board with the new target listed.
4. Tap the Jazz night target. Expected: "Shared history" sheet with a chart and checks.
5. Tap "Add my check". Expected: a new check from you; the button reads "Checked today".
6. As owner, delete a check (confirm "Delete this check?") and tap "Remove target" (confirm). Expected: it disappears.

## 10. Settings (T11)
1. Settings tab (fresh install). Expected: Alerts (Quiet hours "10 p.m. to 8 a.m.", Repeat alert after "3 days"), On-device AI, Sources (Ticketmaster key "Not set"), Account (your email, "Sign out").
2. Tap Quiet hours, pick start and end times. Expected: the row shows the new range.
3. Tap "Repeat alert after", choose 5 days. Expected: "5 days".
4. Tap "Ticketmaster key", type a test string of 8+ letters and digits, such as `testkey12345` (not a real key), tap "Save". Expected: "Saved securely". Tap again, "Remove key". Expected: "Not set". The key is never shown again.
5. Toggle "Download on Wi-Fi only".
6. Tap "Sign out". Expected: Sign in.

## 11. Rules and tests (for the video requirements)
1. `flutter test`. Expected: "All tests passed!".
2. `firebase emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test"` (run `npm --prefix test/rules ci` once first). Expected: all rules tests passing, including denied requests.
3. Firebase console data changing while the app runs: set up your own Firebase project (see README), run with `--dart-define=LOOKOUT_BACKEND=firebase`, create a watch, and watch `users/{uid}/watches` in the Firestore console.

## 12. Firebase repositories (T12a)
Fake backend:
1. `flutter run -d emulator-5554 --dart-define=LOOKOUT_BACKEND=fake`. Expected: sign in shows the sample watches and boards.

Emulator backend (needs Node, Java and the Firebase CLI):
1. In a terminal: `firebase emulators:start --only firestore,auth --project demo-lookout`. Wait for "All emulators ready".
2. In another terminal: `flutter run -d emulator-5554 --dart-define=LOOKOUT_BACKEND=emulator` (debug build).
3. Sign in screen: create an account with any email and a password of 6+ characters. Expected: the Watches tab opens empty.
4. New watch: create a watch. Expected: it appears in Watches. Stop the app and run it again with the same command. Expected: no Sign in flash, the watch is still there.
5. Settings: sign out, create a second account. Expected: Watches and Boards are empty.
   Expected also: the first account's watch is not shown (the cache is wiped at sign-out).
6. Wrong password on sign in. Expected: "Wrong email or password.", no Firebase text.

## 13. Sign-out clears held alerts (T14 part 8)
1. Fresh install (or Android Settings > Apps > Lookout > Clear storage), sign in, allow notifications. Do this before section 7, or more than "Repeat alert after" days after it (last-alert keys survive sign-out, so an earlier Sony alert would suppress this one). Settings, Quiet hours: set a range that covers the current time and ends 2 minutes from now.
2. Open Sony WH-1000XM5, tap "Check now". Expected: no notification now (held for quiet hours).
3. Settings, tap "Sign out". Expected: Sign in.
4. Wait until the quiet-hours end. Expected: no Lookout notification appears.
5. Control: repeat steps 1-2 without signing out. Expected: the Sony notification appears at the quiet-hours end.

## 14. Live page on Confirm value (B84, B85)
Needs internet on the emulator. Needs your own Firebase project (see README) and `--dart-define=LOOKOUT_BACKEND=firebase`.
1. `flutter run -d emulator-5554` (or install the release APK; the first sign-in needs internet). Expected: Sign in.
2. Sign in or create an account. Expected: the Watches tab opens.
3. Tap New watch. Type "Tell me when the price drops under $50", leave the Link field empty and tap "Create watch with on-device AI". Expected: the card's Source row reads "Fill this in" with "Add the link to the page to watch. For events, use the venue, Ticketmaster or city events page." under it, and Next is disabled.
4. Paste the https link of a real product page that shows a price, tap "Create watch with on-device AI" (or the manual path if the model is not downloaded). Expected: a watch card.
5. Tap Next. Expected: Confirm value highlights the price that is on the real page (not a sample price); "Pick another value" lists other numbers found on that page.
6. Tap "Yes, save watch". Expected: "Watch saved", then Watches lists the watch with that value.
7. Tap New watch, type "Tell me when the city events page updates", paste a real https page link and tap "Create watch with on-device AI". Expected: Type reads "Page change", not "Tickets".
8. Replace the request with "Concert tickets under $80" and tap Create again. Expected: Type reads "Tickets".

## 15. Ask Lookout: link without https:// (#67)
1. Watches tab, tap "+ Ask". Expected: "Ask Lookout" chat.
2. Send `tell me when the Sony WH-1000XM5 drops below $300`. Expected: a card and Lookout asks for the link ("Send me the link to the page to watch (costco.ca/product is fine, no https:// needed)...").
3. Send `bestbuy.ca/site/sony/123`. Expected: the card's Source row reads "bestbuy.ca product page".
