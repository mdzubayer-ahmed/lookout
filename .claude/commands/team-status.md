---
description: Show the team's live status (lock, in-flight task, last runs, open PRs, owner blockers)
---
Run `bash ops/scripts/lock.sh show`, then read `.ops-state/STATE.md` and the last 10 lines of
`.ops-state/RUNLOG.md`, list open PRs with `bash ops/scripts/pr.sh list` (if gh is authenticated), and
read docs/HUMAN_TASKS.md. Summarise in under 15 lines: what is in flight, what finished since yesterday,
what is blocked on me, and the next three tasks. Do not change anything.
