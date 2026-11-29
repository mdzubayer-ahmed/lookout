# Agent error log (facts only)

Agents append one entry whenever an agent's output was wrong and had to be corrected: what was wrong,
how it was found (test, reviewer, CI, emulator, owner), and how it was fixed. This is raw material for the
owner's own write-up; agents must not write the write-up itself.

| Date | Agent | What went wrong | How it was found | How it was fixed | Commit/PR |
|---|---|---|---|---|---|
| 2026-11-29 | manager (setup) | Planned to use `flutter_gemma` from the proposal; the package was discontinued and renamed `flutter_edge_ai`, and `.litertlm` models do not run on the x86_64 emulator the TA uses | Reading pub.dev and flutteredge.ai docs during setup research | ADR-0001: switch to `flutter_edge_ai`, FunctionGemma `.task` for x86_64, Qwen3 0.6B on arm64 | feature/agent-team-setup |
