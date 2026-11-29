# Roadmap: Nov 29 to Dec 7, 2026

Hard deadline: code, ZIP and release APK on **Mon Dec 7, 11:59 p.m.** Internal: release candidate on
**Sun Dec 6**. Each row is one feature branch and one PR, merged with a merge commit. Task detail and
status live in `ops/BACKLOG.md`.

| # | Target day | Branch | Outcome | Lead agents |
|---|---|---|---|---|
| 0 | Sun Nov 29 | feature/agent-team-setup | Agent team, ops loop, CI, docs | release-manager |
| 1 | Sun Nov 29 | feature/spec-and-plan | SPEC.md, design/DESIGN.md, PLAN.md with access table | product-planner, ui-ux-specialist, software-architect |
| 2 | Mon Nov 30 | feature/skeleton | Slice 0: routes, theme tokens, shell with bottom nav, placeholders | flutter-developer, ui-ux-specialist |
| 3 | Mon Nov 30 | feature/sign-in | Auth repository (fake), auth gate, sign in / create account / sign out | flutter-developer |
| 4 | Tue Dec 1 | feature/watches | Watches list, filters, watch details with chart, pause/delete (fake data) | flutter-developer, ui-ux-specialist |
| 5 | Tue Dec 1 | feature/deal-score | Deal score domain + reasons + tests | flutter-developer, qa-test-engineer |
| 6 | Tue Dec 1 | feature/watch-engine | Page fetch (SSRF-safe), JSON-LD/microdata/text candidates, verification, Confirm value screen | flutter-developer, security-specialist |
| 7 | Wed Dec 2 | feature/new-watch-ai | Tier-0 parser, New watch screen, watch card editing, AI repository with cascade | on-device-ai-engineer, flutter-developer |
| 8 | Wed Dec 2 | feature/on-device-llm | flutter_edge_ai service: download, ABI-aware model, tool call, re-find value | on-device-ai-engineer, performance-engineer |
| 9 | Wed Dec 2 | feature/daily-checks | WorkManager runner, notifications, quiet hours, deep links, Check now | flutter-developer, performance-engineer |
| 10 | Thu Dec 3 | feature/boards | Boards, join codes, targets, member checks, 2-member alert rule (fake) | flutter-developer |
| 11 | Thu Dec 3 | feature/settings | Settings screen: alerts, model status, Ticketmaster key (secure), account | flutter-developer, security-specialist |
| 12 | Thu Dec 3 | feature/firebase | Firebase services and repositories replace fakes (needs owner's project id) | firebase-engineer |
| 13 | Fri Dec 4 | feature/rules | firestore.rules from the access table + emulator tests + auditor | firebase-engineer, security-specialist |
| 14 | Fri Dec 4 | feature/hardening | Security audit fixes, performance budgets, bug bash fixes | security-specialist, performance-engineer, bug-hunter |
| 15 | Sat Dec 5 | feature/optional-ask-lookout | Optional: Ask Lookout, change filter (only if 0–14 are merged) | on-device-ai-engineer |
| 16 | Sun Dec 6 | feature/release | Docs, demo script (steps only), release APK via CI, submission checklist | release-manager, docs-writer |

Buffer: Mon Dec 7 is reserved for fixes found during the owner's emulator run-through.

## Scope guard
If we fall behind, cut in this order: optional features -> flight fares -> embeddings change filter ->
Tier-2 model (keep Tier 0 + Tier 1). Never cut a core feature, tests, rules, or Git practice.
