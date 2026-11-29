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

The free-text request typed by the user is **not** stored in Firestore: only the structured card (title,
source, condition). Settings, quiet hours and the Ticketmaster key stay on the device
(shared_preferences / flutter_secure_storage).

## Enforcement
- security-specialist reviews every PR that adds a dependency or a network call.
- `ops/scripts/gate.sh` fails on known cloud-AI SDK imports (openai, anthropic, google_generative_ai,
  firebase_vertexai, firebase_ai) under `lib/`.
- Android `network_security_config.xml`: cleartext traffic disabled.
