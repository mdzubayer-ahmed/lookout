#!/usr/bin/env bash
# StopFailure hook (matcher: rate_limit). Runs when a session stops because a usage limit was reached.
# Only a session that holds the team lock does anything: it logs the hit (which calibrates the usage
# estimate) and releases the lock, so the first scheduled run after the window resets can start at once.
# Every other session (the owner's, a reviewer's, a run that found the lock busy) exits without changes.
# Best effort: never fails loudly, never prompts, never blocks past the hook timeout.
export GIT_TERMINAL_PROMPT=0
cat >/dev/null 2>&1   # hook input JSON is not needed
cd "${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}" 2>/dev/null || exit 0
[ -f ops/scripts/lock.sh ] || exit 0
main="$(cd "$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)/.." 2>/dev/null && pwd)" || exit 0
[ -s "$main/.ops-run-id" ] && [ -d "$main/.ops-state" ] || exit 0
mine="$(tr -d '\r\n' < "$main/.ops-run-id")"
git fetch -q origin "+refs/heads/ops/state:refs/remotes/origin/ops/state" 2>/dev/null || exit 0
holder="$(git show refs/remotes/origin/ops/state:LOCK 2>/dev/null | tr -d '\r' | sed -n 's/^run_id=//p')"
[ -n "$mine" ] && [ "$holder" = "$mine" ] || exit 0
timeout 30 bash ops/scripts/usage.sh mark limit-hit >/dev/null 2>&1 || true
bash ops/scripts/lock.sh release >/dev/null 2>&1 || true
exit 0
