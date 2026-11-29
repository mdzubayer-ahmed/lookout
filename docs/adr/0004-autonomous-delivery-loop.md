# ADR-0004: Autonomous delivery loop (computer can be off; resumes after usage limits)

Status: accepted (2026-11-29). Owner: release-manager.

## Context
The owner wants the team to keep working with their computer off, and to continue by itself when a
usage limit resets, with no command to restart it.

Facts about Claude Code cloud routines (code.claude.com/docs, Nov 2026):
- A routine starts a fresh cloud session on a cron schedule (minimum interval 1 hour), clones the repo,
  and loads CLAUDE.md/AGENTS.md, `.claude/agents`, `.claude/skills` and `.claude/settings.json`.
- When a usage limit is hit, the run **stops**; it does not pause and resume. Runs are rejected until the
  window resets. Overlap behaviour of long runs is not documented.
- Pushes to any branch name the prompt asks for are allowed; tags and branch deletion are blocked.
  `gh pr ...` (GraphQL) is blocked; `gh api` REST calls work for the attached repo.
- No Flutter SDK is preinstalled (Ubuntu 24.04, JDK 21 present). storage.googleapis.com and pub.dev are
  on the default allowlist.

## Decision
1. **Hourly routine, idempotent runs.** Every hour a run starts, does as much as it can, and saves
   progress in git. A run that dies on a usage limit loses at most the work since its last push, and
   the first run after the limit resets carries on. No restart command is ever needed.
2. **State outside main.** The `ops/state` branch (never merged) holds `STATE.md` (what is in flight,
   next action, blockers), `RUNLOG.md` (one line per run) and `LOCK`. Plans and code still go through PRs.
3. **Lock with expiry.** `ops/scripts/lock.sh acquire` writes `LOCK` (run id, expiry = now + 75 min) and
   pushes without force. A rejected push or a live lock means another run is active: exit at once. A run
   that died leaves a lock that expires, so the next run proceeds. `heartbeat` extends it after each task.
4. **Commit early, push often.** Every commit is a small meaningful unit (the history is graded, so no
   "wip" or squashed checkpoints) and is pushed right away, so a stopped run loses very little.
5. **Gates in code.** `ops/scripts/gate.sh` runs the same checks as CI. Merges happen only when CI and the
   reviewer agents pass, using `ops/scripts/pr.sh` (REST: create PR, wait for checks, merge with
   `merge_method=merge`, never delete the branch).
6. **Never block on the owner.** Owner-only tasks sit in `docs/HUMAN_TASKS.md`; the manager skips tasks
   that depend on them and works on the next unblocked task.
7. **CI on GitHub Actions** for every PR: analyze, test, architecture guard, secret scan, rules tests.
   Release APK is built by the `release` workflow on demand.

8. **Guardrails, in layers.** GitHub Free private repos cannot protect branches, so: (a) `.claude/settings.json`
   deny rules; (b) a PreToolUse guard hook that blocks force pushes, pushes to main, branch deletion,
   direct `gh`/GitHub API use, Firebase deploys and edits to protected paths; (c) a git pre-push hook that
   allows only fast-forward pushes to `feature/*` and `ops/state`; (d) `pr.sh merge` refuses PRs that change
   the guardrails themselves. These stop mistakes and simple prompt injection, but they are not a hard
   security boundary. The hard boundary is a GitHub ruleset on main (needs GitHub Pro, free with the
   Student Developer Pack; docs/HUMAN_TASKS.md H12).

## Consequences
- Throughput is bounded by the usage limit, not by the owner's computer.
- The owner can always see progress in `ops/state:STATE.md`, the PR list and CI.
- To pause the team: disable the routine at claude.ai/code/routines. To resume: enable it.
