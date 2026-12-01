# Sprint S<NN>: <sprint goal in one line>

- Started: <UTC> · Run: <run id> · Usage decision at start: <FULL_SPRINT | MINI_SPRINT> (<reason>)
- Next step if handed off: <label, track> (filled at every wrap-up)
- Capacity: <1-3 items; independent items run in parallel worktrees>

## 1. Planning
| Item | Branch | Owner agents | Depends on | Track |
|---|---|---|---|---|
| T## <name> | feature/<name> | <dev>, <ui>, <qa> | T## | A |

**Acceptance criteria** (copied from ops/BACKLOG.md, each must be proved by a test or a visible check):
- T##: ...

**Definition of Done** (every item):
1. Design notes from ui-ux-specialist followed (UI items); architecture interfaces from software-architect followed.
2. Code built by the developer agent(s); at least one new test per item; `bash ops/scripts/gate.sh` passes.
3. qa-test-engineer test report: criteria → test names, all green.
4. Reviews: code-reviewer APPROVE; security-specialist APPROVE (every sprint, whole sprint diff);
   ui-ux-specialist APPROVE (UI items); performance-engineer APPROVE (model, parsing, background, lists).
5. bug-hunter pass: no open critical/high bugs in the sprint's code.
6. Documentation by docs-writer after the reviews: docs/features/<item>.md, ARCHITECTURE, README,
   DEMO_STEPS and a CHANGELOG line, checked for accuracy by code-reviewer.
7. Bookkeeping: BACKLOG status `done`, PLAN slice ticked, REQUIREMENTS items ticked.
8. PR opened with emulator steps, CI green, merged with a merge commit, branch kept.

## 2. Stand-up log
| UTC | Agent | Done | Next | Blocked |
|---|---|---|---|---|

## 3. Review
| Item | Criteria met | Evidence | Verdicts (code / security / UI / perf / QA) | PR |
|---|---|---|---|---|

**Owner demo steps** (emulator):
1. ...

## 4. Retrospective
- Went well:
- Went badly:
- Action items (max 3):

## 5. Metrics
- Items planned / done: <n> / <n> · PRs merged: <links>
- Usage: start <pct or units> → end <pct or units> · Wall time: <minutes>
- Usage decision for the next cycle: <FULL_SPRINT | MINI_SPRINT | WRAP_UP> (<reason>)
