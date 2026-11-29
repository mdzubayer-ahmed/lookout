#!/usr/bin/env bash
# Pull requests through the GitHub REST API (`gh api`). `gh pr` uses GraphQL, which cloud sessions block.
#   pr.sh list                      open PRs: number, branch, title
#   pr.sh open "<title>" <bodyfile> open a PR from the current branch into main (reuses an open one)
#   pr.sh status <n>                CI check runs for the PR head
#   pr.sh wait <n> [seconds]        wait for checks (default 540 s); exit 0 green, 1 red, 2 still running
#   pr.sh logs <n>                  names and URLs of failed check runs
#   pr.sh comment <n> <bodyfile>    add a comment (reviewer verdicts)
#   pr.sh merge <n>                 merge with a MERGE COMMIT if checks are green; never deletes the branch
set -euo pipefail

remote="$(git remote get-url origin | sed -E 's#\.git$##; s#:#/#g')"
REPO="${GH_REPO:-$(echo "$remote" | awk -F/ '{print $(NF-1)"/"$NF}')}"
api() { gh api -H "Accept: application/vnd.github+json" "$@"; }

checks_state() { # prints: green | red | pending | none
  local sha="$1"
  local runs
  runs="$(api "repos/$REPO/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | "\(.status) \(.conclusion)"')"
  if [ -z "$runs" ]; then echo none; return; fi
  if echo "$runs" | grep -qvE "^completed "; then echo pending; return; fi
  if echo "$runs" | grep -qvE "^completed (success|skipped|neutral)$"; then echo red; return; fi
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
    owner="${REPO%%/*}"
    existing="$(api "repos/$REPO/pulls?state=open&head=$owner:$branch" --jq '.[0].number // empty')"
    if [ -n "$existing" ]; then echo "PR #$existing already open for $branch"; exit 0; fi
    git push -q -u origin "$branch"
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
    n="$1"; sha="$(head_sha "$n")"
    state="$(checks_state "$sha")"
    if [ "$state" != "green" ]; then echo "refusing to merge: CI is $state"; exit 1; fi
    branch="$(api "repos/$REPO/pulls/$n" --jq '.head.ref')"
    api -X PUT "repos/$REPO/pulls/$n/merge" -f merge_method=merge -f sha="$sha" \
      -f commit_title="Merge pull request #$n from $branch" --jq '"merged: \(.merged) \(.sha)"'
    ;;
  *)
    echo "usage: pr.sh list|open|status|wait|logs|comment|merge" >&2; exit 2 ;;
esac
