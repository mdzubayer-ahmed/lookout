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
fmt_dirs=()
for d in lib test; do [ -d "$d" ] && fmt_dirs+=("$d"); done
if [ "${#fmt_dirs[@]}" -gt 0 ]; then
  dart format --output=none --set-exit-if-changed "${fmt_dirs[@]}" >/dev/null || bad "run: dart format ${fmt_dirs[*]}"
fi

step "flutter analyze (must be clean)"
flutter analyze || bad "analyzer issues"

step "architecture guard: no platform packages under lib/ui"
if [ -d lib/ui ] && git grep -nE "package:(firebase_[a-z_]+|cloud_firestore|http|dio|flutter_edge_ai[a-z_]*|workmanager|flutter_local_notifications|flutter_secure_storage|shared_preferences)/" -- lib/ui; then
  bad "lib/ui imports a platform package (move it behind a repository/service)"
fi

step "privacy guard: no cloud AI, analytics or crash SDKs (ADR-0003)"
banned_pkgs='openai|anthropic|gemini|generative|googleai|vertexai|firebase_ai|langchain|mistral|groq|cohere|huggingface|crashlytics|analytics|sentry|bugsnag|datadog|mixpanel|amplitude'
if [ -f pubspec.lock ] && grep -nE "^  [a-z0-9_]*(${banned_pkgs})[a-z0-9_]*:" pubspec.lock; then
  bad "banned package in pubspec.lock"
fi
if git grep -nIiE "(api\.openai\.com|generativelanguage\.googleapis\.com|api\.anthropic\.com|aiplatform\.googleapis\.com|api\.mistral\.ai|api\.groq\.com|api-inference\.huggingface\.co)" -- lib; then
  bad "cloud AI endpoint referenced under lib/"
fi

step "secret scan (tracked files)"
if git grep -nIE "(sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40,}|xox[baprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|-----BEGIN ([A-Z]+ )?PRIVATE KEY-----)" -- . ':!ops/scripts/gate.sh'; then
  bad "possible secret in tracked files"
fi
# Google API keys are allowed only in the two generated Firebase client config files.
if git grep -nIE "AIza[0-9A-Za-z_-]{35}" -- . ':!lib/firebase_options.dart' ':!android/app/google-services.json'; then
  bad "Google API key outside the Firebase config files"
fi

step "guard hook regression tests"
if command -v node >/dev/null 2>&1; then
  node ops/hooks/guard-bash.test.mjs || bad "guard hook tests"
else
  echo "node not found; skipped"
fi

step "usage budget regression tests"
if command -v node >/dev/null 2>&1; then
  node ops/scripts/usage.test.mjs || bad "usage tests"
else
  echo "node not found; skipped"
fi

step "flutter test"
if [ -d test ] && [ -n "$(find test -name '*_test.dart' -print -quit)" ]; then
  flutter test || bad "tests failing"
else
  echo "no Dart tests yet"
fi

if [ "${1:-}" = "--rules" ] && [ -f test/rules/package.json ]; then
  step "firestore rules tests (emulator)"
  if npm --prefix test/rules ci >/dev/null; then
    firebase emulators:exec --only firestore --project demo-lookout "npm --prefix test/rules test" || bad "rules tests"
  else
    bad "npm ci in test/rules"
  fi
fi

echo
if [ "$fail" -ne 0 ]; then echo "GATE: FAILED"; exit 1; fi
echo "GATE: PASSED"
