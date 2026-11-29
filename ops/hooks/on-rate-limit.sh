#!/usr/bin/env bash
# StopFailure hook (matcher: rate_limit). Runs when a session stops because a usage limit was reached.
# Logs the hit (its cost calibrates the usage estimate) and releases the team lock right away, so the
# first scheduled run after the window resets can start instead of waiting for the lock to expire.
# Best effort: never fails loudly, never blocks longer than the hook timeout.
cd "${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" || exit 0
[ -f ops/scripts/lock.sh ] || exit 0
cat >/dev/null   # hook input JSON is not needed
if [ -d .ops-state ] || [ -d "$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/../.ops-state" ]; then
  bash ops/scripts/usage.sh mark limit-hit >/dev/null 2>&1 || true
  bash ops/scripts/lock.sh release >/dev/null 2>&1 || true
fi
exit 0
