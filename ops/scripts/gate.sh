#!/usr/bin/env bash
# Quality gate. Same checks as CI. Run before saying any task is done.
#   bash ops/scripts/gate.sh          analyze, format, architecture/privacy guards, secret scan, tests
#   bash ops/scripts/gate.sh --rules  also run Firestore rules tests on the emulator
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
fail=0
step() { printf '\n== %s\n' "$1"; }
bad() { echo "FAIL: $1"; fail=1; }

step "flutter pub get"
flutter pub get >/dev/null || bad "pub get"

step "dart format (check only)"
fmt_dirs="$(ls -d lib test 2>/dev/null | tr '\n' ' ')"
# shellcheck disable=SC2086
dart format --output=none --set-exit-if-changed $fmt_dirs >/dev/null || bad "run: dart format $fmt_dirs"

step "flutter analyze (must be clean)"
flutter analyze || bad "analyzer issues"

step "architecture guard: no platform packages under lib/ui"
if [ -d lib/ui ] && grep -rnE "package:(firebase_[a-z_]+|cloud_firestore|http|flutter_edge_ai[a-z_]*|workmanager|flutter_local_notifications|flutter_secure_storage)/" lib/ui; then
  bad "lib/ui imports a platform package (move it behind a repository/service)"
fi

step "privacy guard: no cloud AI SDKs (ADR-0003)"
if grep -rnE "package:(openai|dart_openai|anthropic[a-z_]*|google_generative_ai|firebase_vertexai|firebase_ai|langchain[a-z_]*)/" lib 2>/dev/null; then
  bad "cloud AI SDK imported under lib/"
fi

step "secret scan (tracked files)"
if git ls-files -z | xargs -0 grep -nIE "(sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|xox[baprs]-[A-Za-z0-9-]{10,}|-----BEGIN (RSA |EC |OPENSSH |)PRIVATE KEY-----)" -- 2>/dev/null; then
  bad "possible secret in tracked files"
fi
# Google API keys are allowed only in the generated Firebase client config files.
if git ls-files -z | grep -zvE "(^|/)(firebase_options\.dart|google-services\.json|GoogleService-Info\.plist)$" | xargs -0 grep -nIE "AIza[0-9A-Za-z_-]{35}" -- 2>/dev/null; then
  bad "Google API key outside the Firebase config files"
fi

step "flutter test"
if [ -d test ] && find test -name '*_test.dart' | grep -q .; then
  flutter test || bad "tests failing"
else
  echo "no Dart tests yet"
fi

if [ "${1:-}" = "--rules" ] && [ -f test/rules/package.json ]; then
  step "firestore rules tests (emulator)"
  npm --prefix test/rules ci >/dev/null && \
    firebase emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test" || bad "rules tests"
fi

echo
if [ "$fail" -ne 0 ]; then echo "GATE: FAILED"; exit 1; fi
echo "GATE: PASSED"
