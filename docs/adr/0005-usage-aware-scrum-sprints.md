# ADR-0005: Usage-aware Scrum sprints

Status: accepted (2026-11-29). Owner: the owner asked for it; release-manager maintains it.

## Context
The owner wants version 1 finished as early as possible, so the team must use the whole 5-hour usage
window of the Claude subscription instead of doing one task per hourly run. Each cycle must be a full
software development cycle with every role (planning, design, development, test, security, review,
release, retrospective), like a real firm.

Facts (code.claude.com docs, Nov 2026):
- The 5-hour and 7-day usage (`rate_limits.five_hour.used_percentage`, `resets_at`) is given only to the
  **status line** script on stdin. No hook field, environment variable or CLI command exposes it, and it
  is not documented whether a cloud session runs the status line.
- Transcripts are JSONL files under `~/.claude/projects/<project>/`, with subagents under
  `<session>/subagents/`; assistant entries carry `message.usage` token counts.
- A `StopFailure` hook with matcher `rate_limit` fires when a session stops on a usage limit. A stopped
  routine run does not resume; runs are rejected until the window resets. Cron minimum interval: 1 hour.

## Decision
1. **Back-to-back sprints per run.** After each sprint the manager runs `ops/scripts/usage.sh decide`:
   FULL_SPRINT (1 to 3 items), MINI_SPRINT (one small item) or WRAP_UP (hand off). The decision uses
   the real 5-hour percentage when the status-line probe has written `.ops-usage.json` in the last 15
   minutes; otherwise a weighted token estimate of this run (transcripts) against a budget learned from
   runs the limit stopped (`limit-hit` rows in `ops/state:USAGE.tsv`). With no data yet it keeps going,
   because every step is pushed and a limit stop loses little.
2. **Full Scrum cycle each sprint** (ops/RUNBOOK.md section 4): planning (manager, product-planner,
   software-architect), design (ui-ux-specialist), parallel development tracks in separate git worktrees,
   test (qa-test-engineer, bug-hunter), reviews (code-reviewer always, security-specialist every sprint,
   ui-ux-specialist for screens, performance-engineer when relevant), release (release-manager), sprint
   review, retrospective, metrics and an owner brief. A new **scrum-master** agent (Haiku, cheap) keeps the
   record in `ops/state:sprints/S<NN>.md` and `METRICS.md`. Definition of Done is in ops/templates/SPRINT.md.
3. **Fast resume after a reset.** The StopFailure hook logs the limit hit and releases the lock at once.
   Two routines (:17 and :47) mean a new run starts within 30 minutes of the reset. Runs take the lock
   before reading anything or installing Flutter, so a run that finds the lock busy costs almost nothing.

4. **Guardrails hold for longer, parallel runs.** Worktrees live inside the repo under `.wt/` (git- and
   analyzer-ignored) so the deny rules (now also `**/`-prefixed) and the guard hook cover them; the main
   checkout stays on main. Git and Claude hooks run from a copy of origin/main's `ops/hooks` kept in the git
   dir (installed by cloud-setup.sh, absolute `core.hooksPath`), and `pr.sh` re-runs itself from origin/main,
   so a branch cannot weaken the checks that guard it. The deadline is enforced in usage.sh (wrap up an hour
   before), pr.sh (open, merge) and pre-push. Heartbeat refuses once the lock is released, so a leftover
   process cannot re-take it.

## Consequences
- Throughput follows the usage window instead of the clock; the owner sees one brief per sprint.
- The estimate is approximate until the first limit hit calibrates it, and the status-line probe may
  never run in the cloud. Both only affect how cleanly a run stops, not correctness.
- Parallel tracks can conflict in shared files (router, providers); the release step merges main into
  each branch and re-runs the gate before its PR.
