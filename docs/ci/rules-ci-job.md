# Rules CI job (for the owner to add)

Agents may not edit `.github/`. To run the rules tests in CI, the owner can add this file as
`.github/workflows/rules.yml`. It is one lean job and runs only when the rules or their tests change.
It uses the demo project id, no secrets and no deploy.

```yaml
name: rules
on:
  pull_request:
    paths:
      - firestore.rules
      - firebase.json
      - test/rules/**
  push:
    branches: [main]
    paths:
      - firestore.rules
      - firebase.json
      - test/rules/**
permissions:
  contents: read
jobs:
  rules-tests:
    runs-on: ubuntu-latest
    timeout-minutes: 10
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 20
          cache: npm
          cache-dependency-path: test/rules/package-lock.json
      - uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: 17
      - run: npm --prefix test/rules ci
      - run: npx --yes firebase-tools@13.29.1 emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test"
```

Deploying the rules stays an owner gate (H7): `firebase deploy --only firestore:rules` with the real
project, run by the owner after the security review.
