# Firestore rules tests

Emulator tests for `/firestore.rules` (mocha + `@firebase/rules-unit-testing`). They use the demo
project id `demo-lookout`, so nothing here touches a real Firebase project and nothing is deployed.

## Run

Needs Node 18+ and Java 11+. From the repo root:

```bash
npm --prefix test/rules ci
firebase emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test"
```

If the Firebase CLI is not installed globally, use the pinned npx form (same command otherwise):

```bash
npx --yes firebase-tools@13.29.1 emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test"
```

The emulator listens on 127.0.0.1:8080 (see `/firebase.json`). Stop any stale emulator first
(`pkill -f cloud-firestore-emulator`) if the port is taken.

## Files

- `helpers.js`: environment setup, valid document builders, seed data (boards b1 and b2).
- `user-data.test.js`: `users/{uid}/watches` and their checks, unknown paths.
- `boards.test.js`: boards, members, names (reservation docs), joinCodes, targets, board checks.
