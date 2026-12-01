# Changelog

## Unreleased
- T12a: Sign-in, watches, checks and boards can be stored in Firebase (build switch `LOOKOUT_BACKEND`); the default build still uses on-phone sample data, and a signed-in user no longer sees Sign in flash at start.
- T14: Hardening part 2: a late model load is closed, a price limit is taken only from numbers written as prices, odd characters in titles are cleaned the way the server expects, a bad resume of the model download restarts, and Settings keeps working if one setting cannot be read (no screen changes).
- T14: Hardening: app data is excluded from backup, cleartext traffic and user-added certificates are blocked on Android, and a few input and download checks are stricter (no screen changes).
- T08: A small model on your phone fills the watch card and re-finds a lost value; download it in Settings (Wi-Fi only by default).
