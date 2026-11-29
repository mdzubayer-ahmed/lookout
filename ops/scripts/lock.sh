#!/usr/bin/env bash
# Run lock for the autonomous team, stored on the `ops/state` branch.
#   lock.sh acquire    exit 0 = acquired; 3 = held by a live run; 4 = lost a push race
#   lock.sh heartbeat  extend our lock and push STATE/RUNLOG edits; exit 3 if another run holds it
#   lock.sh release    push STATE/RUNLOG edits and remove our lock
#   lock.sh show       print the current remote lock
# ANY non-zero exit from acquire or heartbeat means: stop work now.
# The ops/state branch is checked out as a worktree in <main checkout>/.ops-state/ (gitignored).
set -euo pipefail

TTL_SECONDS="${LOCK_TTL_SECONDS:-4500}"   # 75 minutes
COMMON_DIR="$(git rev-parse --path-format=absolute --git-common-dir)"
MAIN_CHECKOUT="$(dirname "$COMMON_DIR")"
WT="$MAIN_CHECKOUT/.ops-state"
RUN_ID_FILE="$MAIN_CHECKOUT/.ops-run-id"
REF="refs/remotes/origin/ops/state"

run_id() {
  if [ ! -s "$RUN_ID_FILE" ]; then
    printf '%s-%s\n' "$(date -u +%Y%m%dT%H%M%SZ)" "$RANDOM$RANDOM" > "$RUN_ID_FILE"
  fi
  tr -d '\r\n' < "$RUN_ID_FILE"
}

fetch_state() {
  # Explicit refspec: works in single-branch and shallow clones too.
  git fetch -q origin "+refs/heads/ops/state:$REF"
}

ensure_worktree() {
  if git -C "$WT" rev-parse --git-dir >/dev/null 2>&1; then return 0; fi
  git worktree prune
  git worktree add -q -B ops/state "$WT" "$REF"
}

# Reads the lock as it is on the remote (not the local copy).
read_remote_lock() {
  LOCK_RUN_ID=""; LOCK_EXPIRES=0; LOCK_EXPIRES_UTC=""
  local body
  body="$(git show "$REF:LOCK" 2>/dev/null | tr -d '\r' || true)"
  if [ -n "$body" ]; then
    LOCK_RUN_ID="$(printf '%s\n' "$body" | sed -n 's/^run_id=//p')"
    LOCK_EXPIRES="$(printf '%s\n' "$body" | sed -n 's/^expires_epoch=//p')"
    LOCK_EXPIRES_UTC="$(printf '%s\n' "$body" | sed -n 's/^expires_utc=//p')"
  fi
  case "$LOCK_EXPIRES" in ''|*[!0-9]*) LOCK_EXPIRES=0 ;; esac
}

held_by_other() { # true if a live lock belongs to another run
  [ -n "$LOCK_RUN_ID" ] && [ "$LOCK_RUN_ID" != "$(run_id)" ] && [ "$LOCK_EXPIRES" -gt "$(date -u +%s)" ]
}

write_lock_file() {
  local now exp
  now="$(date -u +%s)"; exp=$((now + TTL_SECONDS))
  {
    echo "run_id=$(run_id)"
    if [ -n "${CLAUDE_CODE_REMOTE:-}" ]; then echo "host=cloud"; else echo "host=local"; fi
    echo "heartbeat_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "expires_epoch=$exp"
    echo "expires_utc=$(date -u -d "@$exp" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "+${TTL_SECONDS}s")"
  } > "$WT/LOCK"
}

# Commit whatever is in the worktree (STATE.md, RUNLOG.md, LOCK) and push, rebasing on conflicts.
commit_and_push() {
  local msg="$1" i
  git -C "$WT" add -A
  git -C "$WT" diff --cached --quiet || git -C "$WT" commit -q -m "$msg"
  for i in 1 2 3; do
    if git -C "$WT" push -q origin ops/state 2>/dev/null; then return 0; fi
    fetch_state
    if ! git -C "$WT" rebase -q "$REF" 2>/dev/null; then
      git -C "$WT" rebase --abort 2>/dev/null || true
      return 1
    fi
  done
  return 1
}

cmd="${1:-show}"
# One lock.sh at a time on this machine (the background heartbeat and the manager's own heartbeat share
# the .ops-state worktree). mkdir is atomic everywhere, including Git Bash, which has no flock.
MUTEX="$COMMON_DIR/ops-lock.mutex"
for _ in $(seq 1 60); do
  if mkdir "$MUTEX" 2>/dev/null; then trap 'rmdir "$MUTEX" 2>/dev/null' EXIT; break; fi
  # A mutex older than 5 minutes was left by a killed process.
  if [ -n "$(find "$MUTEX" -maxdepth 0 -mmin +5 2>/dev/null)" ]; then rmdir "$MUTEX" 2>/dev/null; continue; fi
  sleep 1
done
[ -d "$MUTEX" ] || { echo "lock.sh busy (another lock.sh is running); try again"; exit 5; }
fetch_state
ensure_worktree
read_remote_lock
had_run_id=0; [ -s "$RUN_ID_FILE" ] && had_run_id=1
if [ "$cmd" = "acquire" ]; then me="$(run_id)"; else me="$( [ -s "$RUN_ID_FILE" ] && tr -d '\r\n' < "$RUN_ID_FILE" || echo none)"; fi

case "$cmd" in
  acquire)
    # Start from the remote state exactly (a previous run may have died mid-way).
    git -C "$WT" checkout -q ops/state
    git -C "$WT" reset -q --hard "$REF"
    if held_by_other; then
      echo "LOCKED by $LOCK_RUN_ID until $LOCK_EXPIRES_UTC. Another run is active; stop now."
      [ "$had_run_id" = 1 ] || rm -f "$RUN_ID_FILE"
      exit 3
    fi
    write_lock_file
    if git -C "$WT" add -A && git -C "$WT" commit -q -m "ops: lock acquired by $me" && git -C "$WT" push -q origin ops/state 2>/dev/null; then
      echo "ACQUIRED run_id=$me (state worktree: $WT)"
    else
      git -C "$WT" reset -q --hard "$REF"
      echo "LOST RACE: another run pushed ops/state first. Stop now."
      [ "$had_run_id" = 1 ] || rm -f "$RUN_ID_FILE"
      exit 4
    fi
    ;;
  heartbeat)
    # Only the run that holds the lock may extend it. After a release (by hand or by the usage-limit hook)
    # there is no run id or no lock, and a leftover process must not take the lock again.
    if [ "$me" = "none" ] || [ -z "$LOCK_RUN_ID" ]; then
      echo "NOT HOLDING the lock (released or never acquired). Push your feature branch and stop."
      exit 3
    fi
    if held_by_other; then
      echo "LOCK TAKEN by $LOCK_RUN_ID (ours expired). Push your feature branch and stop."
      exit 3
    fi
    write_lock_file
    if commit_and_push "ops: heartbeat by $me"; then echo "HEARTBEAT ok"; else echo "HEARTBEAT push failed; stop now."; exit 4; fi
    ;;
  release)
    if [ "$LOCK_RUN_ID" = "$me" ] || [ -z "$LOCK_RUN_ID" ]; then
      rm -f "$WT/LOCK"
    elif git cat-file -e "$REF:LOCK" 2>/dev/null; then
      git -C "$WT" checkout -q "$REF" -- LOCK   # not ours any more: leave the other run's lock alone
    fi
    if commit_and_push "ops: hand-off and release by $me"; then echo "RELEASED"; else echo "RELEASE push failed"; exit 4; fi
    rm -f "$RUN_ID_FILE"
    ;;
  show)
    git show "$REF:LOCK" 2>/dev/null | tr -d '\r' || echo "no lock"
    ;;
  *)
    echo "usage: lock.sh acquire|heartbeat|release|show" >&2; exit 2
    ;;
esac
