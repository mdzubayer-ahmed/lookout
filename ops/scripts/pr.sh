#!/usr/bin/env bash
# Pull requests through the GitHub REST API (`gh api`). `gh pr` uses GraphQL, which cloud sessions block.
# Agents call this script instead of running `gh` directly (direct `gh` is blocked by the guard hook).
#   pr.sh list                      open PRs: number, branch, title
#   pr.sh open "<title>" <bodyfile> open a PR from the current feature/* branch into main
#   pr.sh status <n>                CI check runs for the PR head
#   pr.sh wait <n> [seconds]        wait for checks (default 540 s); 0 green, 1 red/broken, 2 still running
#   pr.sh logs <n>                  failed check runs with URLs
#   pr.sh comment <n> <bodyfile>    add a comment (reviewer verdicts)
#   pr.sh merge <n>                 merge with a MERGE COMMIT when policy, paths and CI allow it
set -euo pipefail

remote="$(git remote get-url origin | sed -E 's#\.git$##; s#:#/#g')"
REPO="${GH_REPO:-$(echo "$remote" | awk -F/ '{print $(NF-1)"/"$NF}')}"
REQUIRED_CHECKS=("analyze-test-guards" "firestore-rules" "secret-scan")
# Changes to the team's own guardrails need the owner's review and merge.
PROTECTED_RE='^(\.github/|\.claude/|ops/scripts/|ops/POLICY$|\.gitleaks\.toml$|\.mcp\.json$)'
api() { gh api -H "Accept: application/vnd.github+json" "$@"; }

checks_state() { # prints: green | red | pending | missing | broken
  local sha="$1" runs suites name
  suites="$(api "repos/$REPO/commits/$sha/check-suites" --jq '.check_suites[] | select(.app.slug=="github-actions") | .conclusion // "null"')"
  if echo "$suites" | grep -q "startup_failure"; then echo broken; return; fi
  runs="$(api "repos/$REPO/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)|\(.status)|\(.conclusion)"')"
  for name in "${REQUIRED_CHECKS[@]}"; do
    if ! echo "$runs" | grep -q "^$name|"; then echo missing; return; fi
  done
  if echo "$runs" | grep -qvE "\|completed\|"; then echo pending; return; fi
  if echo "$runs" | grep -qvE "\|completed\|(success|skipped|neutral)$"; then echo red; return; fi
  echo green
}

head_sha() { api "repos/$REPO/pulls/$1" --jq '.head.sha'; }

cmd="${1:-list}"; shift || true
case "$cmd" in
  list)
    api "repos/$REPO/pulls?state=open&per_page=50" --jq '.[] | "#\(.number)\t\(.head.ref)\t\(.title)"'
    ;;
  open)
    title="$1"; body="$2"; branch="$(git branch --show-current)"
    case "$branch" in feature/*) ;; *) echo "refusing: PRs come only from feature/* branches"; exit 1 ;; esac
    owner="${REPO%%/*}"
    existing="$(api "repos/$REPO/pulls?state=open&head=$owner:$branch" --jq '.[0].number // empty')"
    if [ -n "$existing" ]; then echo "PR #$existing already open for $branch"; exit 0; fi
    git push -q -u origin "refs/heads/$branch:refs/heads/$branch"
    api -X POST "repos/$REPO/pulls" -f title="$title" -f head="$branch" -f base=main -F body=@"$body" \
      --jq '"opened PR #\(.number): \(.html_url)"'
    ;;
  status)
    sha="$(head_sha "$1")"
    api "repos/$REPO/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.name)\t\(.status)\t\(.conclusion)"'
    echo "overall: $(checks_state "$sha")"
    ;;
  wait)
    n="$1"; limit="${2:-540}"; waited=0
    while :; do
      state="$(checks_state "$(head_sha "$n")")"
      case "$state" in
        green) echo "CI green"; exit 0 ;;
        red) echo "CI red"; exit 1 ;;
        broken) echo "CI broken (startup_failure): see docs/HUMAN_TASKS.md H13"; exit 1 ;;
      esac
      if [ "$waited" -ge "$limit" ]; then echo "CI still $state after ${waited}s"; exit 2; fi
      sleep 30; waited=$((waited + 30))
    done
    ;;
  logs)
    sha="$(head_sha "$1")"
    api "repos/$REPO/commits/$sha/check-runs?per_page=100" \
      --jq '.check_runs[] | select(.conclusion != "success" and .conclusion != "skipped") | "\(.name)\t\(.conclusion)\t\(.html_url)\n\(.output.summary // "")"'
    ;;
  comment)
    api -X POST "repos/$REPO/issues/$1/comments" -F body=@"$2" --jq '.html_url'
    ;;
  merge)
    n="$1"
    git fetch -q origin main
    policy="$(git show origin/main:ops/POLICY 2>/dev/null | tr -d '\r' | sed -n 's/^merge_policy=//p')"
    if [ "$policy" != "auto" ]; then echo "refusing: merge_policy on main is '${policy:-unset}' (owner merges)"; exit 1; fi
    touched="$(api "repos/$REPO/pulls/$n/files?per_page=100" --paginate --jq '.[].filename')"
    if echo "$touched" | grep -qE "$PROTECTED_RE"; then
      echo "refusing: PR #$n changes protected paths; the owner must review and merge it:"
      echo "$touched" | grep -E "$PROTECTED_RE"
      exit 1
    fi
    sha="$(head_sha "$n")"
    state="$(checks_state "$sha")"
    ci_required="$(git show origin/main:ops/POLICY 2>/dev/null | tr -d '\r' | sed -n 's/^ci_required=//p')"
    if [ "$state" != "green" ]; then
      # Fallback the owner can enable in ops/POLICY when GitHub Actions cannot start at all.
      if [ "${ci_required:-true}" = "false" ] && { [ "$state" = "broken" ] || [ "$state" = "missing" ]; }; then
        if [ "$(git rev-parse HEAD)" != "$sha" ]; then echo "refusing: check out the PR head $sha first, so the local gate tests exactly what merges"; exit 1; fi
        if [ -n "$(git status --porcelain)" ]; then echo "refusing: the working tree is not clean"; exit 1; fi
        echo "CI is $state and ci_required=false: running the full local gate on $sha"
        bash ops/scripts/gate.sh || { echo "refusing to merge: local gate failed"; exit 1; }
      else
        echo "refusing to merge: CI is $state"; exit 1
      fi
    fi
    branch="$(api "repos/$REPO/pulls/$n" --jq '.head.ref')"
    api -X PUT "repos/$REPO/pulls/$n/merge" -f merge_method=merge -f sha="$sha" \
      -f commit_title="Merge pull request #$n from $branch" --jq '"merged: \(.merged) \(.sha)"'
    ;;
  *)
    echo "usage: pr.sh list|open|status|wait|logs|comment|merge" >&2; exit 2 ;;
esac
