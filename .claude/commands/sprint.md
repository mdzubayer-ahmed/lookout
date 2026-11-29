---
description: Run one engineering-manager cycle locally (same procedure as the hourly cloud routine)
---
Act as the engineering manager. Read AGENTS.md and ops/RUNBOOK.md, then follow the runbook from step 1
(skip step 2 on this Windows machine: Flutter is installed). Acquire the lock first; if another run holds
it, tell me who and stop. Delegate to the subagents in .claude/agents, run independent agents in
parallel, push after every meaningful commit, and finish with the hand-off (STATE.md, RUNLOG.md, release
the lock). Extra instructions from me for this cycle: $ARGUMENTS
