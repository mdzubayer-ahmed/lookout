// Claude Code PreToolUse guard for the Bash tool. Exit code 2 blocks the command and tells the agent why.
// Defence in depth only: the real boundary is GitHub rulesets on main (docs/HUMAN_TASKS.md H12).
let raw = '';
process.stdin.on('data', (d) => (raw += d)).on('end', () => {
  let cmd = '';
  try { cmd = String(JSON.parse(raw)?.tool_input?.command ?? ''); } catch { process.exit(0); }
  const rules = [
    [/\bgit\b[^;&|]*\bpush\b[^;&|]*(--force|\s-f\b|--mirror|--delete|\s-d\b|--no-verify|--all\b|--tags\b|\s\+\S|\s:\S|:(refs\/heads\/)?main\b|\smain\b)/, 'force pushes, deletions and pushes to main are not allowed; push your feature/* branch only'],
    [/\bgit\b[^;&|]*--no-verify\b/, '--no-verify is not allowed'],
    [/\bgit\s+(branch\s+(-D|--delete|-d)\b|update-ref\s+-d\b|tag\b|config\b[^;&|]*core\.hooksPath)/, 'deleting branches, tagging and changing git hooks are not allowed'],
    [/(^|[;&|(]\s*)gh\s+(?!auth\s+status)/, 'use bash ops/scripts/pr.sh instead of gh directly'],
    [/api\.github\.com/, 'direct GitHub API calls are not allowed; use bash ops/scripts/pr.sh'],
    [/\bfirebase\s+(deploy|projects:create|projects:delete|use\b|login\b|logout\b)/, 'Firebase deploys, project changes and logins are owner-only'],
    [/\bflutterfire\s+configure\b/, 'flutterfire configure is owner-only (docs/HUMAN_TASKS.md H6)'],
    [/\b(curl|wget)\b[^;&]*\|\s*(sudo\s+)?(ba|z)?sh\b/, 'piping downloads into a shell is not allowed'],
    [/(>|\btee\b|\bsed\s+-i\b|\bcp\b|\bmv\b|\brm\b)[^;&|]*\s\.?\/?(\.github|\.claude|ops\/scripts|ops\/hooks|ops\/POLICY)\b/, 'protected paths (.github, .claude, ops/scripts, ops/hooks, ops/POLICY) change only through an owner-reviewed PR'],
  ];
  for (const [re, why] of rules) {
    if (re.test(cmd)) { process.stderr.write(`Blocked by ops/hooks/guard-bash.mjs: ${why}\n`); process.exit(2); }
  }
  process.exit(0);
});
