# Changelog

## Unreleased
- T12a: Sign-in, watches, checks and boards can be stored in Firebase (build switch `LOOKOUT_BACKEND`); the default build still uses on-phone sample data, and a signed-in user no longer sees Sign in flash at start.
- T14: Hardening: app data is excluded from backup, cleartext traffic and user-added certificates are blocked on Android, and a few input and download checks are stricter (no screen changes).
- T08: A small model on your phone fills the watch card and re-finds a lost value; download it in Settings (Wi-Fi only by default).
