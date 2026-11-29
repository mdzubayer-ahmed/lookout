// Claude Code status line that also records the subscription's 5-hour and 7-day usage.
// Claude Code passes `rate_limits.five_hour.used_percentage` and `.resets_at` (epoch seconds) to the
// status line on stdin (Pro/Max/Ultra, after the first API response). This is the only documented place
// where a session can see its usage, so we save it to <git common dir>/ops-usage.json for ops/scripts/usage.mjs.
// If a cloud session never runs the status line, usage.mjs falls back to a transcript token estimate.
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { execSync } from 'node:child_process';

let raw = '';
process.stdin.on('data', (d) => (raw += d)).on('end', () => {
  let input = {};
  try { input = JSON.parse(raw); } catch { /* keep going with an empty object */ }
  const dir = input?.workspace?.project_dir || process.env.CLAUDE_PROJECT_DIR || input?.cwd || process.cwd();
  const rl = input?.rate_limits || null;
  const five = rl?.five_hour || null;
  const week = rl?.seven_day || null;
  if (rl) {
    try {
      // Inside the git dir, so it can never be committed (branches cut before .gitignore had it included).
      const gitDir = execSync('git rev-parse --path-format=absolute --git-common-dir', { cwd: dir, stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim();
      writeFileSync(join(gitDir, 'ops-usage.json'), JSON.stringify({
        written_at: Math.floor(Date.now() / 1000),
        session_id: input?.session_id ?? null,
        model: input?.model?.id ?? null,
        five_hour: five, seven_day: week,
      }, null, 2));
    } catch { /* never break the status line */ }
  }
  const pct = (w) => (w && typeof w.used_percentage === 'number' ? `${Math.round(w.used_percentage)}%` : '?');
  const at = (w) => (w && w.resets_at ? new Date(w.resets_at * 1000).toISOString().slice(11, 16) + 'Z' : '?');
  const model = input?.model?.display_name || input?.model?.id || '';
  process.stdout.write(rl ? `Lookout · ${model} · 5h ${pct(five)} (resets ${at(five)}) · 7d ${pct(week)}` : `Lookout · ${model}`);
});
