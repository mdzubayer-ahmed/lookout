// Claude Code PreToolUse guard for the Bash tool. Exit code 2 blocks the command and tells the agent why.
// Defence in depth only: the real boundary is GitHub rulesets on main (docs/HUMAN_TASKS.md H12).
// Rules about commands (git push, gh, firebase) are checked per shell segment, after heredoc bodies are
// removed, so text that an agent writes into a file (for example STATE.md mentioning "push" and "main")
// is not mistaken for a command.

/** Removes heredoc bodies: everything between `<<EOF` / `<<'EOF'` / `<<-EOF` and the closing line. */
export function stripHeredocs(cmd) {
  const out = [];
  let end = null;
  for (const line of cmd.split('\n')) {
    if (end !== null) {
      if (line.trim() === end) end = null;
      continue;
    }
    out.push(line);
    const m = line.match(/<<-?\s*(['"]?)([A-Za-z_][A-Za-z0-9_]*)\1/);
    if (m) end = m[2];
  }
  return out.join('\n');
}

/** Splits a command line into simple command segments and drops leading `VAR=value` assignments. */
export function segments(cmd) {
  return stripHeredocs(cmd)
    .split(/\n|;|&&|\|\||\||\(|\)|`|\$\(/)
    .map((s) => s.trim().replace(/^(?:[A-Za-z_][A-Za-z0-9_]*=\S*\s+)+/, ''))
    .filter(Boolean);
}

const GIT = String.raw`^git\b(?:\s+-[Cc]\s+(?:"[^"]*"|'[^']*'|\S+))*\s+`;
const segmentRules = [
  [new RegExp(GIT + String.raw`push\b.*(--force|\s-f\b|--mirror|--delete|\s-d\b|--no-verify|--all\b|--tags\b|\s\+\S|\s:\S|:(refs/heads/)?main\b|\smain\b|refs/heads/main\b)`),
    'force pushes, deletions and pushes to main are not allowed; push your feature/* branch only'],
  [new RegExp(GIT + String.raw`.*--no-verify\b`), '--no-verify is not allowed'],
  [new RegExp(GIT + String.raw`(branch\s+(-D|--delete|-d)\b|update-ref\s+-d\b|tag\b|config\b.*core\.hooksPath)`),
    'deleting branches, tagging and changing git hooks are not allowed'],
  [/^gh\s+(?!auth\s+status\b)/, 'use bash ops/scripts/pr.sh instead of gh directly'],
  [/^(npx\s+(-y\s+)?(firebase-tools(@\S+)?|firebase)|firebase)\s+(deploy|projects:create|projects:delete|use|login|logout)\b/,
    'Firebase deploys, project changes and logins are owner-only'],
  [/^flutterfire\s+configure\b/, 'flutterfire configure is owner-only (docs/HUMAN_TASKS.md H6)'],
  [/^(?!bash ops\/scripts\/pr\.sh\b)(?:(?:bash|sh|zsh|dash|source|exec|\.)\s+)?\S*\bpr\.sh\b(?!\.)/, 'run pr.sh only as "bash ops/scripts/pr.sh ..." from the project root'],
];
const wholeRules = [
  [/api\.github\.com/, 'direct GitHub API calls are not allowed; use bash ops/scripts/pr.sh'],
  [/PR_SH_PINNED/, 'pr.sh must run from origin/main; do not set PR_SH_PINNED'],
  [/\bpr\.sh\b[\s\S]*\b(cd|pushd)\s|\b(cd|pushd)\s[\s\S]*\bpr\.sh\b|-C\s+\S+[\s\S]*\bpr\.sh\b/,
    'run pr.sh from the project root as "bash ops/scripts/pr.sh ..." (pass the branch name to open)'],
  [/\b(curl|wget)\b[^;&\n]*\|\s*(sudo\s+)?(ba|z)?sh\b/, 'piping downloads into a shell is not allowed'],
  [/(>>?|\btee\b(\s+-a)?|\bsed\s+-i\S*|\bcp\b|\bmv\b|\brm\b|\bchmod\b|\bln\b)[^;&|\n]*(^|[\s/'"=])(\.github|\.claude|ops\/scripts|ops\/hooks|ops\/POLICY|ops-hooks|\.git\/config)\b/,
    'protected paths (.github, .claude, ops/scripts, ops/hooks, ops/POLICY) change only through an owner-reviewed PR'],
];

/** Returns the reason a command is blocked, or null if it is allowed. */
export function check(cmd) {
  const stripped = stripHeredocs(cmd);
  for (const [re, why] of wholeRules) if (re.test(stripped)) return why;
  for (const seg of segments(cmd)) for (const [re, why] of segmentRules) if (re.test(seg)) return why;
  return null;
}

// Run as a hook when executed directly.
if (process.argv[1] && import.meta.url.endsWith(process.argv[1].replace(/\\/g, '/').split('/').pop())) {
  let raw = '';
  process.stdin.on('data', (d) => (raw += d)).on('end', () => {
    let cmd = '';
    try { cmd = String(JSON.parse(raw)?.tool_input?.command ?? ''); } catch { process.exit(0); }
    const why = check(cmd);
    if (why) { process.stderr.write(`Blocked by ops/hooks/guard-bash.mjs: ${why}\n`); process.exit(2); }
    process.exit(0);
  });
}
