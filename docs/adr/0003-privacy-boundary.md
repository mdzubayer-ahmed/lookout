# ADR-0003: AI privacy boundary

Status: accepted (2026-11-29). Owner: security-specialist.

## Decision
All AI inference runs on the device. No request text, page text, prompt, model output or embedding is
ever sent to a server we or a third party run. There is no cloud LLM fallback.

Allowed network traffic, and nothing else:
| Traffic | Why | Data |
|---|---|---|
| Phone -> watched website / Ticketmaster API | read the value | the URL; API key in the query for Ticketmaster only |
| Phone <-> Firebase Auth / Firestore | course requirement; sync and boards | email, watch title/source/condition, numeric checks |
| Phone -> model host (one-time) | download the model file | none beyond the HTTP request |

The free-text request typed by the user is **not** stored in Firestore. What syncs is only the validated
card fields after the user confirms them: title, source URL and kind, condition kind and threshold,
status, and the numeric checks. Model output is never synced as free text. Settings, quiet hours and the Ticketmaster key stay on the device
(shared_preferences / flutter_secure_storage).

## Enforcement
- `android:allowBackup="false"` and `android:fullBackupContent="false"` in the manifest (Android Auto Backup
  would otherwise copy app data, including settings, to Google Drive).
- The model file is downloaded over https from a pinned URL and verified against a pinned SHA-256 before it is
  loaded; a mismatch deletes the file.
- No analytics, crash-reporting or cloud-AI packages: gate.sh fails on them in pubspec.lock and on cloud-AI
  endpoints under lib/.
- security-specialist reviews every PR that adds a dependency or a network call.
- Android `network_security_config.xml`: cleartext traffic disabled.
