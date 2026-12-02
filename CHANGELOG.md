# Changelog

## Unreleased
- T14: With the model off, a new watch title keeps accented and non-Latin letters (for example "Pokémon cards", "École supplies") instead of cutting the word (B72).
- T14: Changing the Link field after Create now updates the watch card link, so Next saves the link the field shows; only the card link field is rebuilt (B73).
- T14: Hardening part 19: review follow-ups, a test and code comments only (no visible change).
- T14: Hardening part 18: a failing stream cancel while reading the first value from the database is dropped instead of becoming an uncaught error, also in the background checks (no visible change).
- T14: Hardening part 17: the Why text on an open Watch details screen now matches a fresh open and the alert after a new lower check (for example "lowest price in 70 days", not "100 days").
- T14: Hardening part 16: clearing old alert keys is cut off after 5 s so it cannot stall the daily checks, and it no longer deletes a key that was refreshed while it ran (no visible change).
- T14: Hardening part 15: a comma inside a number (for example "LEGO Titanic 9,090 pieces") no longer cuts the short title in notifications, and a failed clean-up of old alert keys no longer stops the daily checks.
- T14: Hardening part 14: reads of the first value from the database now share one 15 s limit that also stops listening when it expires, in Watch details, Confirm value, Boards and the background checks (no visible change).
- T14: Hardening part 13: Confirm value for a deleted watch now says "This watch no longer exists." instead of "No connection", and Watch details shows an error with Retry instead of spinning forever when offline.
- T14: Hardening part 12: a double tap on Save or Remove key in the Ticketmaster key dialog no longer closes Settings, and Edit refuses a target out of range or an alert the watch type does not allow.
- T14: Hardening part 11: a very long pre-filled link is cut without splitting an emoji or other surrogate pair (B65), and a new page watch no longer briefly shows "never checked" or "No change" while its first check is syncing (B66).
- T14: Hardening part 10: a very long link with accented characters is now refused up front as too long instead of failing at save, and member-name keys are capped at 120 units like the Firebase rules (B63, B64).
- T14: Board details now say "seen by 1 member today" (not "1 members"), and a member can open a board they are already on by entering its code with a blank name (B60, B61).
- T14: Signing out (or losing the session) now cancels held and shown alerts so the next account cannot see them (B59), and quiet hours that end on the daylight-saving fall-back night always end after now (B58).
- T14: Performance budgets measured and documented: the intent parser is far under its 5 ms budget; the on-device model is slower than its 1.5 s target on the x86_64 emulator, and phone numbers are left for the owner (no screen changes).
- T14: A request with an ambiguous space-grouped number, such as "tickets under 1 500 2 tickets", now gives no target instead of 1.0 (B57).
- T14: Hardening part 5: "under 2k" sets 2000, prices written like "1 500" are read as one number, Ticketmaster price ranges outside 0 to 100000 are ignored, and links from outside the app no longer drive navigation.
- T16: Release docs part 2: README, architecture map, demo steps and the course checklist now match main after the Firebase repositories (no screen changes).
- T14: Hardening part 4: signing out clears the phone's cached data so the next account cannot see it, a weak password shows the password-length message, and Edit checks title length in the view model.
- T08: the on-device model's replies are now read in FunctionGemma's own format, so the model fills watch cards (B53)
- T14: Model download follows Hugging Face's regional CDN, and FunctionGemma is pinned to a verified file.
- T14: Hardening part 3: off-sale tickets and stock watches no longer raise deal alerts or show under Deals, "Repeat alert after R days" matches the daily run, Edit accepts targets like "1,299" or "129,99", and titles are counted in characters with a stored cap.
- T16: Release docs part 1: README features and run/test steps, one consolidated list of emulator demo steps, and the course checklist ticked where main proves it (no screen changes).
- T12a: Sign-in, watches, checks and boards can be stored in Firebase (build switch `LOOKOUT_BACKEND`); the default build still uses on-phone sample data, and a signed-in user no longer sees Sign in flash at start.
- T14: Hardening part 2: a late model load is closed, a price limit is taken only from numbers written as prices, odd characters in titles are cleaned the way the server expects, a bad resume of the model download restarts, and Settings keeps working if one setting cannot be read (no screen changes).
- T14: Hardening: app data is excluded from backup, cleartext traffic and user-added certificates are blocked on Android, and a few input and download checks are stricter (no screen changes).
- T08: A small model on your phone fills the watch card and re-finds a lost value; download it in Settings (Wi-Fi only by default).
