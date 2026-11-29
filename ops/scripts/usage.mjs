// Usage budget for the autonomous team (ADR-0005). Run through ops/scripts/usage.sh.
//   usage.sh status           what we know about the 5-hour window and this run's cost
//   usage.sh mark <event>     log sprint-start | sprint-end | mini-end | limit-hit to .ops-state/USAGE.tsv
//   usage.sh decide           FULL_SPRINT | MINI_SPRINT | WRAP_UP, with the reason (never fails)
// Sources, best first:
//   1. .ops-usage.json written by the status line (real 5-hour used % and reset time), if fresh.
//   2. Estimate: weighted tokens used in the current 5-hour window (this run plus earlier runs since the
//      last limit hit, from USAGE.tsv), compared with a budget learned from windows that ended in a limit
//      hit. The weights only need to be consistent with each other; they are not prices.
// Safety rules: with only an estimate, the first decide of a run never says WRAP_UP (a limit stop is cheap
// because everything is pushed), and any error means FULL_SPRINT, so a broken estimate cannot stall the team.
import { existsSync, readFileSync, readdirSync, statSync, appendFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { homedir } from 'node:os';
import { execSync } from 'node:child_process';

const sh = (c) => execSync(c, { stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim();
const DEADLINE = 1796700540;   // code deadline 2026-12-08T03:29Z; wrap up an hour before it
const ROOT = sh('git rev-parse --show-toplevel');
const COMMON = sh('git rev-parse --path-format=absolute --git-common-dir');
const MAIN = resolve(COMMON, '..');
const STATE_DIR = join(MAIN, '.ops-state');
const LOG = join(STATE_DIR, 'USAGE.tsv');
const RUN_ID_FILE = join(MAIN, '.ops-run-id');
const CONFIG_DIR = process.env.CLAUDE_CONFIG_DIR || join(homedir(), '.claude');
const SAFETY_PCT = 8;            // keep this much of the window spare for the hand-off
const DEFAULT_SPRINT_PCT = 30;   // until we have measured sprints
const MINI_FRACTION = 0.35;      // a mini sprint costs about this share of a full one
const PROBE_MAX_AGE_S = 15 * 60;
const WINDOW_S = 5 * 3600;
const MODEL_WEIGHT = (m = '') => (/opus/i.test(m) ? 5 : /haiku/i.test(m) ? 1 : 3);

const now = () => Math.floor(Date.now() / 1000);
const runId = () => (existsSync(RUN_ID_FILE) ? readFileSync(RUN_ID_FILE, 'utf8').trim() : 'local');
const runStart = () => {
  const m = runId().match(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z/);
  const t = m ? Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) / 1000 : 0;
  return t && now() - t < 12 * 3600 ? t : now() - WINDOW_S;   // a stale id never widens the window
};
// Claude Code names a project's transcript folder after its path with every non-alphanumeric as '-'.
const slug = (p) => p.replace(/[^A-Za-z0-9]/g, '-');

function probe() {
  let best = null;
  for (const f of new Set([join(COMMON, 'ops-usage.json'), join(ROOT, '.ops-usage.json'), join(MAIN, '.ops-usage.json')])) {
    try {
      const p = JSON.parse(readFileSync(f, 'utf8'));
      const five = p.five_hour;
      if (!five || typeof five.used_percentage !== 'number') continue;
      if (now() - (p.written_at || 0) > PROBE_MAX_AGE_S) continue;
      if (five.resets_at && five.resets_at < now()) continue;      // that window already reset
      if (!best || p.written_at > best.written_at) best = { used: five.used_percentage, resets_at: five.resets_at || null, written_at: p.written_at };
    } catch { /* missing or unreadable: ignore */ }
  }
  return best;
}

// Weighted tokens from this project's transcripts since `since` (epoch s). Per API message id the
// largest entry wins (streamed blocks repeat the id with growing output counts).
function transcriptCost(since) {
  const base = join(CONFIG_DIR, 'projects');
  const wanted = new Set([slug(ROOT), slug(MAIN), slug(resolve(MAIN, '..'))]);   // parent: sessions opened one folder up
  const files = [];
  const walk = (d, depth) => {
    let entries = [];
    try { entries = readdirSync(d, { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      const p = join(d, e.name);
      try {
        if (e.isDirectory() && depth < 3) walk(p, depth + 1);
        else if (e.isFile() && e.name.endsWith('.jsonl') && statSync(p).mtimeMs / 1000 >= since) files.push(p);
      } catch { /* vanished or unreadable */ }
    }
  };
  let projects = [];
  try { projects = readdirSync(base, { withFileTypes: true }).filter((e) => e.isDirectory() && wanted.has(e.name)); } catch { return 0; }
  for (const p of projects) walk(join(base, p.name), 1);
  const perId = new Map();
  for (const f of files) {
    let text = '';
    try { text = readFileSync(f, 'utf8'); } catch { continue; }
    for (const line of text.split('\n')) {
      if (!line.includes('"usage"')) continue;
      let j; try { j = JSON.parse(line); } catch { continue; }
      const u = j?.message?.usage; if (!u) continue;
      const t = Date.parse(j.timestamp || '') / 1000; if (!(t >= since)) continue;
      const input = (u.input_tokens || 0) + 1.25 * (u.cache_creation_input_tokens || 0) + 0.1 * (u.cache_read_input_tokens || 0);
      const c = MODEL_WEIGHT(j.message.model) * (input + 5 * (u.output_tokens || 0)) / 1000;
      const id = j.message.id || j.requestId || `${f}:${t}`;
      perId.set(id, Math.max(perId.get(id) || 0, c));
    }
  }
  let cost = 0; for (const c of perId.values()) cost += c;
  return Math.round(cost);
}

function readLog() {
  try {
    return readFileSync(LOG, 'utf8').split('\n').slice(1).filter(Boolean).map((l) => {
      const [utc, run, event, cost, pct] = l.split('\t');
      return { t: Date.parse(utc) / 1000, run, event, cost: +cost || 0, pct: pct === '' || pct === undefined ? null : +pct };
    }).filter((r) => r.t > 0);
  } catch { return []; }
}

const median = (a) => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };

// Cost of a 5-hour window ending at index `end` (exclusive): for each run seen since the previous
// limit hit and within 5 hours before rows[end-1], take that run's largest recorded cost, and add them up.
function windowCost(rows, endIdx, endT) {
  const perRun = new Map();
  for (let k = endIdx - 1; k >= 0; k--) {
    const r = rows[k];
    if (r.event === 'limit-hit' || endT - r.t > WINDOW_S) break;
    perRun.set(r.run, Math.max(perRun.get(r.run) || 0, r.cost));
  }
  let sum = 0; for (const c of perRun.values()) sum += c;
  return sum;
}

function stats(rows) {
  const costs = [], pcts = [], budgets = [];
  rows.forEach((r, i) => {
    if (r.event === 'sprint-end') {
      for (let k = i - 1; k >= 0; k--) {             // pair with this run's own sprint-start only
        const s = rows[k];
        if (s.run !== r.run) continue;
        if (s.event === 'sprint-end' || s.event === 'mini-end' || s.event === 'limit-hit') break;
        if (s.event === 'sprint-start') {
          costs.push(r.cost - s.cost);
          if (r.pct !== null && s.pct !== null && r.pct >= s.pct) pcts.push(r.pct - s.pct);
          break;
        }
      }
    }
    if (r.event === 'limit-hit') budgets.push(windowCost(rows, i + 1, r.t));
  });
  return { sprintCost: median(costs), sprintPct: median(pcts),
    budget: budgets.length ? Math.max(...budgets) : null, n: costs.length };
}

function status() {
  const p = probe();
  const rows = readLog();
  const runCost = transcriptCost(runStart());
  // Earlier runs in the current window: rows since the last limit hit and within the last 5 hours.
  const me = runId();
  const others = windowCost(rows.filter((r) => r.run !== me), rows.filter((r) => r.run !== me).length, now());
  const st = stats(rows);
  const marksThisRun = rows.filter((r) => r.run === me && r.event !== 'limit-hit').length;
  return { source: p ? 'statusline' : 'estimate', five_hour_used_pct: p?.used ?? null,
    resets_at: p?.resets_at ? new Date(p.resets_at * 1000).toISOString() : null,
    run_cost_units: runCost, window_cost_units: runCost + others, median_sprint_cost: st.sprintCost,
    median_sprint_pct: st.sprintPct, learned_budget_units: st.budget, finished_sprints_measured: st.n,
    marks_this_run: marksThisRun };
}

function decide() {
  if (now() >= DEADLINE - 3600) return ['WRAP_UP', 'less than an hour to the code deadline: no new work', {}];
  const s = status();
  const first = s.marks_this_run === 0;
  let verdict, why;
  if (s.source === 'statusline') {
    const remaining = 100 - s.five_hour_used_pct - SAFETY_PCT;
    const need = s.median_sprint_pct ?? DEFAULT_SPRINT_PCT;
    if (remaining >= need) [verdict, why] = ['FULL_SPRINT', `5h window ${s.five_hour_used_pct}% used; a sprint needs ~${need}%`];
    else if (remaining >= need * MINI_FRACTION) [verdict, why] = ['MINI_SPRINT', `${Math.round(remaining)}% left after safety; enough for one small task`];
    else [verdict, why] = ['WRAP_UP', `only ${Math.max(0, Math.round(remaining))}% left after safety; window resets ${s.resets_at}`];
  } else if (!s.learned_budget_units || !s.median_sprint_cost) {
    [verdict, why] = ['FULL_SPRINT', 'no usage reading and no calibration yet: keep going (every step is pushed, so a limit stop loses little)'];
  } else {
    const remaining = s.learned_budget_units * 0.92 - s.window_cost_units;
    if (remaining >= s.median_sprint_cost) [verdict, why] = ['FULL_SPRINT', `estimate: ${Math.round(remaining)} units left in the window, a sprint is ~${s.median_sprint_cost}`];
    else if (remaining >= s.median_sprint_cost * MINI_FRACTION) [verdict, why] = ['MINI_SPRINT', `estimate: ${Math.round(remaining)} units left, enough for one small task`];
    else [verdict, why] = ['WRAP_UP', `estimate: ${Math.max(0, Math.round(remaining))} units left, below a mini sprint`];
  }
  if (first && verdict === 'WRAP_UP' && s.source === 'estimate') [verdict, why] = ['MINI_SPRINT', `${why}; but this is the run's first check, so try one small task (a limit stop is cheap)`];
  return [verdict, why, s];
}

const [cmd, arg] = process.argv.slice(2);
try {
  if (cmd === 'status') {
    console.log(JSON.stringify(status(), null, 2));
  } else if (cmd === 'mark') {
    if (!['sprint-start', 'sprint-end', 'mini-end', 'limit-hit'].includes(arg)) { console.error('mark sprint-start|sprint-end|mini-end|limit-hit'); process.exit(2); }
    if (!existsSync(STATE_DIR)) { console.error('no .ops-state worktree; run lock.sh first'); process.exit(1); }
    if (!existsSync(LOG)) appendFileSync(LOG, 'utc\trun\tevent\tcost_units\tfive_hour_pct\n');
    const s = status();
    appendFileSync(LOG, `${new Date().toISOString()}\t${runId()}\t${arg}\t${s.run_cost_units}\t${s.five_hour_used_pct ?? ''}\n`);
    console.log(`marked ${arg}: run cost ${s.run_cost_units} units, 5h ${s.five_hour_used_pct ?? 'n/a'}%`);
  } else if (cmd === 'decide') {
    const [verdict, why, s] = decide();
    console.log(`${verdict}: ${why}`);
    console.log(JSON.stringify(s));
  } else {
    console.error('usage: usage.sh status | mark <event> | decide'); process.exit(2);
  }
} catch (e) {
  if (cmd === 'decide') {
    console.log(now() >= DEADLINE - 3600 ? 'WRAP_UP: less than an hour to the code deadline' : `FULL_SPRINT: usage check failed (${e.message}); keep going`);
    process.exit(0);
  }
  throw e;
}
