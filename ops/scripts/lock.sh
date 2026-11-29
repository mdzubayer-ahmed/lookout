#!/usr/bin/env bash
# Run lock for the autonomous team, stored on the `ops/state` branch.
#   lock.sh acquire    exit 0 = acquired, 3 = held by a live run, 4 = lost a push race
#   lock.sh heartbeat  extend our lock (re-acquires if it expired and nobody took it)
#   lock.sh release    remove our lock
#   lock.sh show       print the current lock
# The ops/state branch is checked out as a worktree in .ops-state/ (gitignored).
set -euo pipefail

TTL_SECONDS="${LOCK_TTL_SECONDS:-4500}"   # 75 minutes
ROOT="$(git rev-parse --show-toplevel)"
WT="$ROOT/.ops-state"
RUN_ID_FILE="$ROOT/.ops-run-id"
cd "$ROOT"

run_id() {
  if [ ! -s "$RUN_ID_FILE" ]; then
    printf '%s-%s\n' "$(date -u +%Y%m%dT%H%M%SZ)" "$RANDOM$RANDOM" > "$RUN_ID_FILE"
  fi
  cat "$RUN_ID_FILE"
}

sync_worktree() {
  git fetch -q origin ops/state
  if [ -e "$WT/.git" ]; then
    git -C "$WT" checkout -q -B ops/state origin/ops/state
    git -C "$WT" reset -q --hard origin/ops/state
  else
    git worktree prune
    git worktree add -q -B ops/state "$WT" origin/ops/state
  fi
}

read_lock() {
  LOCK_RUN_ID=""; LOCK_EXPIRES=0; LOCK_EXPIRES_UTC=""
  if [ -f "$WT/LOCK" ]; then
    # tr strips CR in case a Windows checkout converted line endings
    LOCK_RUN_ID="$(tr -d '\r' < "$WT/LOCK" | sed -n 's/^run_id=//p')"
    LOCK_EXPIRES="$(tr -d '\r' < "$WT/LOCK" | sed -n 's/^expires_epoch=//p')"
    LOCK_EXPIRES_UTC="$(tr -d '\r' < "$WT/LOCK" | sed -n 's/^expires_utc=//p')"
  fi
  LOCK_EXPIRES="${LOCK_EXPIRES:-0}"
}

write_and_push() {
  local message="$1"
  git -C "$WT" add -A
  git -C "$WT" commit -q -m "$message" || true
  if ! git -C "$WT" push -q origin ops/state 2>/dev/null; then
    return 1
  fi
}

take_lock() {
  local me now exp
  me="$(run_id)"; now="$(date -u +%s)"; exp=$((now + TTL_SECONDS))
  {
    echo "run_id=$me"
    if [ -n "${CLAUDE_CODE_REMOTE:-}" ]; then echo "host=cloud"; else echo "host=local"; fi
    echo "heartbeat_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "expires_epoch=$exp"
    echo "expires_utc=$(date -u -d "@$exp" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo "+${TTL_SECONDS}s")"
  } > "$WT/LOCK"
  write_and_push "ops: lock $1 by $me"
}

cmd="${1:-show}"
sync_worktree
read_lock
now="$(date -u +%s)"
me="$(run_id)"

case "$cmd" in
  acquire)
    if [ -n "$LOCK_RUN_ID" ] && [ "$LOCK_RUN_ID" != "$me" ] && [ "$LOCK_EXPIRES" -gt "$now" ]; then
      echo "LOCKED by $LOCK_RUN_ID until $LOCK_EXPIRES_UTC. Another run is active; stop now."
      exit 3
    fi
    if take_lock acquired; then
      echo "ACQUIRED run_id=$me (state worktree: .ops-state/)"
    else
      echo "LOST RACE: someone else pushed ops/state first. Stop now."
      exit 4
    fi
    ;;
  heartbeat)
    if [ -n "$LOCK_RUN_ID" ] && [ "$LOCK_RUN_ID" != "$me" ] && [ "$LOCK_EXPIRES" -gt "$now" ]; then
      echo "LOCK STOLEN: held by $LOCK_RUN_ID. Finish the current push and stop."
      exit 3
    fi
    take_lock heartbeat && echo "HEARTBEAT ok" || { echo "HEARTBEAT push failed"; exit 4; }
    ;;
  release)
    if [ "$LOCK_RUN_ID" = "$me" ]; then
      rm -f "$WT/LOCK"
    fi
    if write_and_push "ops: release lock and hand off ($me)"; then
      echo "RELEASED"
    else
      git -C "$WT" pull -q --rebase origin ops/state && git -C "$WT" push -q origin ops/state && echo "RELEASED (after rebase)"
    fi
    rm -f "$RUN_ID_FILE"
    ;;
  show)
    if [ -f "$WT/LOCK" ]; then cat "$WT/LOCK"; else echo "no lock"; fi
    ;;
  *)
    echo "usage: lock.sh acquire|heartbeat|release|show" >&2; exit 2
    ;;
esac
