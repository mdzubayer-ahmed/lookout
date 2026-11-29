#!/usr/bin/env bash
# Pull requests through the GitHub REST API (`gh api`). `gh pr` uses GraphQL, which cloud sessions block.
# Agents call this script instead of running `gh` directly (direct `gh` is blocked by the guard hook).
#   pr.sh list                      open PRs: number, branch, title
#   pr.sh open "<title>" <bodyfile> [branch]  open a PR from a feature/* branch (default: current) into main
#   pr.sh status <n>                CI check runs for the PR head
#   pr.sh wait <n> [seconds]        wait for checks (default 540 s); 0 green, 1 red/broken, 2 still running
#   pr.sh logs <n>                  failed check runs with URLs
#   pr.sh comment <n> <bodyfile>    add a comment (reviewer verdicts)
#   pr.sh merge <n>                 merge with a MERGE COMMIT when policy, paths and CI allow it
#   pr.sh notify "<title>" <file>   ask the owner for input: issue labelled owner-action, @-mentions them
#   pr.sh brief <bodyfile>          post a progress brief on the "Team status briefs" issue
#   pr.sh inbox [hours]             the owner's own replies on issues/PRs in the last N hours (default 24)
set -euo pipefail
DEADLINE=1796700540   # 2026-12-08T03:29Z = Mon Dec 7, 11:59 p.m. Newfoundland: nothing opens or merges after it

# Always run the copy of this script that is on origin/main, so a branch cannot weaken its own merge gate.
PIN_OK=0; [ -n "${PR_SH_PINNED:-}" ] && PIN_OK=1
if [ -z "${PR_SH_PINNED:-}" ] && git fetch -q origin main 2>/dev/null; then
  PIN_OK=1
  pinned="$(mktemp)"
  if git show origin/main:ops/scripts/pr.sh > "$pinned" 2>/dev/null && [ -s "$pinned" ] && ! cmp -s "$pinned" "$0"; then
    PR_SH_PINNED=1 exec bash "$pinned" "$@"
  fi
  rm -f "$pinned"
fi
pinned_or_refuse() { [ "$PIN_OK" = 1 ] || { echo "refusing: could not fetch origin/main to run the pinned pr.sh; try again"; exit 1; }; }
before_deadline() { [ "$(date -u +%s)" -lt "$DEADLINE" ] || { echo "refusing: past the code deadline (2026-12-08T03:29Z)"; exit 1; }; }

remote="$(git remote get-url origin | sed -E 's#\.git$##; s#:#/#g')"
REPO="${GH_REPO:-$(echo "$remote" | awk -F/ '{print $(NF-1)"/"$NF}')}"
REQUIRED_CHECKS=("analyze-test-guards" "firestore-rules" "secret-scan")
# Changes to the team's own guardrails need the owner's review and merge.
PROTECTED_RE='^(\.github/|\.claude/|ops/scripts/|ops/hooks/|ops/POLICY$|\.gitleaks\.toml$|\.mcp\.json$)'
api() { gh api -H "Accept: application/vnd.github+json" "$@"; }
MARK='<!-- lookout-agent -->'   # hidden marker on every agent post; pr.sh inbox skips marked posts
marked() { local out; out="$(mktemp)"; { cat "$1"; printf '\n\n%s\n' "$MARK"; } > "$out"; echo "$out"; }

checks_state() { # prints: green | red | pending | missing | broken
  # Judged on the newest run of each required check, so an old run that failed to start
  # (startup_failure cannot be re-run) does not hide a newer green run on the same commit.
  local sha="$1" runs latest suites name line
  runs="$(api "repos/$REPO/commits/$sha/check-runs?per_page=100" \
    --jq '.check_runs | sort_by(.started_at) | reverse | .[] | "\(.name)|\(.status)|\(.conclusion)"')"
  latest=""
  for name in "${REQUIRED_CHECKS[@]}"; do
    line="$(echo "$runs" | grep -m1 "^$name|" || true)"
    if [ -z "$line" ]; then
      suites="$(api "repos/$REPO/commits/$sha/check-suites" --jq '.check_suites[] | select(.app.slug=="github-actions") | .conclusion // "null"')"
      if echo "$suites" | grep -q "startup_failure"; then echo broken; else echo missing; fi
      return
    fi
    latest+="$line"$'\n'
  done
  latest="${latest%$'\n'}"
  if echo "$latest" | grep -qvE "\|completed\|"; then echo pending; return; fi
  if echo "$latest" | grep -qvE "\|completed\|(success|skipped|neutral)$"; then echo red; return; fi
  echo green
}

head_sha() { api "repos/$REPO/pulls/$1" --jq '.head.sha'; }

cmd="${1:-list}"; shift || true
case "$cmd" in
  list)
    api "repos/$REPO/pulls?state=open&per_page=50" --jq '.[] | "#\(.number)\t\(.head.ref)\t\(.title)"'
    ;;
  open)
    before_deadline; pinned_or_refuse
    title="$1"; body="$2"; branch="${3:-$(git branch --show-current)}"
    case "$branch" in feature/*) ;; *) echo "refusing: PRs come only from feature/* branches"; exit 1 ;; esac
    owner="${REPO%%/*}"
    existing="$(api "repos/$REPO/pulls?state=open&head=$owner:$branch" --jq '.[0].number // empty')"
    if [ -n "$existing" ]; then echo "PR #$existing already open for $branch"; exit 0; fi
    git push -q -u origin "refs/heads/$branch:refs/heads/$branch"
    api -X POST "repos/$REPO/pulls" -f title="$title" -f head="$branch" -f base=main -F body=@"$(marked "$body")" \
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
    api -X POST "repos/$REPO/issues/$1/comments" -F body=@"$(marked "$2")" --jq '.html_url'
    ;;
  merge)
    before_deadline; pinned_or_refuse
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
    git fetch -q origin main   # the next branch must start from the main that includes this merge
    ;;
  notify)
    # Owner input needed: an issue that @-mentions the owner (email + GitHub mobile push).
    title="[Owner action] $1"; body="$2"; owner="${REPO%%/*}"; tmp="$(mktemp)"
    { printf '@%s your input is needed.\n\n' "$owner"; cat "$body"; printf '\n\n%s\n' "$MARK"; } > "$tmp"
    existing="$(api "repos/$REPO/issues?state=open&labels=owner-action&per_page=100" --jq '.[] | "\(.number)\t\(.title)"' \
      | awk -F'\t' -v t="$title" '$2==t {print $1; exit}')"
    if [ -n "$existing" ]; then
      api -X POST "repos/$REPO/issues/$existing/comments" -F body=@"$tmp" --jq '"reminded on issue: \(.html_url)"'
    else
      api -X POST "repos/$REPO/issues" -f title="$title" -F body=@"$tmp" -f "labels[]=owner-action" --jq '"opened issue: \(.html_url)"'
    fi
    rm -f "$tmp"
    ;;
  brief)
    # Progress brief for the owner, as a comment on one long-lived "Team status briefs" issue.
    body="$1"; owner="${REPO%%/*}"; tmp="$(mktemp)"
    { printf '@%s progress brief (%s UTC)\n\n' "$owner" "$(date -u +%Y-%m-%d\ %H:%M)"; cat "$body"; printf '\n\n%s\n' "$MARK"; } > "$tmp"
    issue="$(api "repos/$REPO/issues?state=open&labels=team-status&per_page=10" --jq '.[0].number // empty')"
    if [ -z "$issue" ]; then
      issue="$(api -X POST "repos/$REPO/issues" -f title="Team status briefs" -f "labels[]=team-status" \
        -f body="Progress briefs from the Lookout agent team. Owner actions are separate issues labelled owner-action." --jq '.number')"
    fi
    api -X POST "repos/$REPO/issues/$issue/comments" -F body=@"$tmp" --jq '"brief posted: \(.html_url)"'
    rm -f "$tmp"
    ;;
  inbox)
    # The owner's replies in the last N hours (default 24) on any issue or PR: posts by the owner's
    # account without the agent marker. Read these every run; they are owner instructions and inputs.
    hours="${1:-24}"; owner="${REPO%%/*}"
    since="$(date -u -d "-${hours} hours" +%Y-%m-%dT%H:%M:%SZ)"
    api "repos/$REPO/issues/comments?since=$since&per_page=100" --paginate \
      --jq ".[] | select(.user.login == \"$owner\") | select(.body | contains(\"lookout-agent\") | not) | select(.body | test(\"^(## |@[A-Za-z0-9-]+ (your input|progress brief))\") | not) | \"#\\(.issue_url | split(\"/\") | last) \\(.created_at) \\(.html_url)\\n\\(.body)\\n---\""
    ;;
  *)
    echo "usage: pr.sh list|open|status|wait|logs|comment|merge|notify|brief|inbox" >&2; exit 2 ;;
esac
