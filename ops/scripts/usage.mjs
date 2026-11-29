// Usage budget for the autonomous team (ADR-0005). Run through ops/scripts/usage.sh.
//   usage.sh status           what we know about the 5-hour window and this run's cost
//   usage.sh mark <event>     log sprint-start | sprint-end | mini-end | limit-hit to .ops-state/USAGE.tsv
//   usage.sh decide           FULL_SPRINT | MINI_SPRINT | WRAP_UP, with the reason
// Sources, best first:
//   1. .ops-usage.json written by the status line (real 5-hour used % and reset time), if fresh.
//   2. Transcript estimate: weighted tokens this run has used (session + subagent transcripts), compared
//      with a budget learned from earlier runs that were stopped by the limit (limit-hit rows).
// The weights only need to be consistent with each other; they are not prices.
import { existsSync, readFileSync, readdirSync, statSync, appendFileSync } from 'node:fs';
import { join } from 'node:path';
import { homedir } from 'node:os';
import { execSync } from 'node:child_process';

const ROOT = execSync('git rev-parse --show-toplevel').toString().trim();
const COMMON = execSync('git rev-parse --path-format=absolute --git-common-dir').toString().trim();
const MAIN = join(COMMON, '..');
const STATE_DIR = join(MAIN, '.ops-state');
const LOG = join(STATE_DIR, 'USAGE.tsv');
const PROBE = [join(ROOT, '.ops-usage.json'), join(MAIN, '.ops-usage.json')].find(existsSync);
const RUN_ID_FILE = join(MAIN, '.ops-run-id');
const SAFETY_PCT = 8;            // keep this much of the window spare for the hand-off
const DEFAULT_SPRINT_PCT = 30;   // until we have measured sprints
const MINI_FRACTION = 0.35;      // a mini sprint costs about this share of a full one
const PROBE_MAX_AGE_S = 15 * 60;
const MODEL_WEIGHT = (m = '') => (/opus/i.test(m) ? 5 : /haiku/i.test(m) ? 1 : 3);

const now = () => Math.floor(Date.now() / 1000);
const runId = () => (existsSync(RUN_ID_FILE) ? readFileSync(RUN_ID_FILE, 'utf8').trim() : 'local');
const runStart = () => {
  const m = runId().match(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z/);
  return m ? Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) / 1000 : now() - 6 * 3600;
};

function probe() {
  if (!PROBE) return null;
  try {
    const p = JSON.parse(readFileSync(PROBE, 'utf8'));
    const five = p.five_hour;
    if (!five || typeof five.used_percentage !== 'number') return null;
    if (now() - (p.written_at || 0) > PROBE_MAX_AGE_S) return null;
    if (five.resets_at && five.resets_at < now()) return null;   // window already reset
    return { used: five.used_percentage, resets_at: five.resets_at || null, age_s: now() - p.written_at };
  } catch { return null; }
}

// Weighted tokens from transcripts newer than `since` (epoch s), deduplicated by API message id.
function transcriptCost(since) {
  const base = join(homedir(), '.claude', 'projects');
  if (!existsSync(base)) return 0;
  const files = [];
  const walk = (d, depth) => {
    for (const e of readdirSync(d, { withFileTypes: true })) {
      const p = join(d, e.name);
      if (e.isDirectory() && depth < 3) walk(p, depth + 1);
      else if (e.isFile() && e.name.endsWith('.jsonl') && statSync(p).mtimeMs / 1000 >= since) files.push(p);
    }
  };
  walk(base, 0);
  const seen = new Set();
  let cost = 0;
  for (const f of files) {
    for (const line of readFileSync(f, 'utf8').split('\n')) {
      if (!line.includes('"usage"')) continue;
      let j; try { j = JSON.parse(line); } catch { continue; }
      const u = j?.message?.usage; if (!u) continue;
      const t = Date.parse(j.timestamp || '') / 1000; if (!(t >= since)) continue;
      const id = j.message.id || j.requestId || line.slice(0, 64); if (seen.has(id)) continue; seen.add(id);
      const input = (u.input_tokens || 0) + 1.25 * (u.cache_creation_input_tokens || 0) + 0.1 * (u.cache_read_input_tokens || 0);
      cost += MODEL_WEIGHT(j.message.model) * (input + 5 * (u.output_tokens || 0)) / 1000;
    }
  }
  return Math.round(cost);
}

function readLog() {
  if (!existsSync(LOG)) return [];
  return readFileSync(LOG, 'utf8').split('\n').slice(1).filter(Boolean).map((l) => {
    const [utc, run, event, cost, pct] = l.split('\t');
    return { utc, run, event, cost: +cost, pct: pct === '' || pct === undefined ? null : +pct };
  });
}

const median = (a) => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };

function sprintStats(rows) {
  // Cost and % of each finished sprint = end row minus the matching start row of the same run.
  const costs = [], pcts = [];
  rows.forEach((r, i) => {
    if (r.event !== 'sprint-end') return;
    for (let k = i - 1; k >= 0; k--) {
      const s = rows[k];
      if (s.run !== r.run) continue;
      if (s.event === 'sprint-start') {
        costs.push(r.cost - s.cost);
        if (r.pct !== null && s.pct !== null && r.pct >= s.pct) pcts.push(r.pct - s.pct);
        break;
      }
    }
  });
  const budgets = rows.filter((r) => r.event === 'limit-hit' && r.cost > 0).map((r) => r.cost);
  return { sprintCost: median(costs), sprintPct: median(pcts), budget: median(budgets), n: costs.length };
}

function status() {
  const p = probe();
  const cost = transcriptCost(runStart());
  const st = sprintStats(readLog());
  return { source: p ? 'statusline' : 'estimate', five_hour_used_pct: p?.used ?? null,
    resets_at: p?.resets_at ? new Date(p.resets_at * 1000).toISOString() : null,
    run_cost_units: cost, median_sprint_cost: st.sprintCost, median_sprint_pct: st.sprintPct,
    learned_budget_units: st.budget, finished_sprints_measured: st.n };
}

function decide() {
  const s = status();
  if (s.source === 'statusline') {
    const remaining = 100 - s.five_hour_used_pct - SAFETY_PCT;
    const need = s.median_sprint_pct ?? DEFAULT_SPRINT_PCT;
    if (remaining >= need) return ['FULL_SPRINT', `5h window ${s.five_hour_used_pct}% used; a sprint needs ~${need}%`, s];
    if (remaining >= need * MINI_FRACTION) return ['MINI_SPRINT', `${Math.round(remaining)}% left after safety; enough for one small task`, s];
    return ['WRAP_UP', `only ${Math.max(0, Math.round(remaining))}% left after safety; window resets ${s.resets_at}`, s];
  }
  if (!s.learned_budget_units || !s.median_sprint_cost) {
    return ['FULL_SPRINT', 'no usage reading and no calibration yet: keep going (every step is pushed, so a limit stop loses little)', s];
  }
  const remaining = s.learned_budget_units * 0.92 - s.run_cost_units;
  if (remaining >= s.median_sprint_cost) return ['FULL_SPRINT', `estimate: ${Math.round(remaining)} units left, sprint ~${s.median_sprint_cost}`, s];
  if (remaining >= s.median_sprint_cost * MINI_FRACTION) return ['MINI_SPRINT', `estimate: ${Math.round(remaining)} units left, enough for one small task`, s];
  return ['WRAP_UP', `estimate: ${Math.max(0, Math.round(remaining))} units left, below a mini sprint`, s];
}

const [cmd, arg] = process.argv.slice(2);
if (cmd === 'status') {
  console.log(JSON.stringify(status(), null, 2));
} else if (cmd === 'mark') {
  if (!['sprint-start', 'sprint-end', 'mini-end', 'limit-hit'].includes(arg)) { console.error('mark sprint-start|sprint-end|mini-end|limit-hit'); process.exit(2); }
  if (!existsSync(STATE_DIR)) { console.error('no .ops-state worktree; run lock.sh first'); process.exit(1); }
  if (!existsSync(LOG)) appendFileSync(LOG, 'utc\trun\tevent\tcost_units\tfive_hour_pct\n');
  const s = status();
  appendFileSync(LOG, `${new Date().toISOString()}\t${runId()}\t${arg}\t${s.run_cost_units}\t${s.five_hour_used_pct ?? ''}\n`);
  console.log(`marked ${arg}: cost ${s.run_cost_units} units, 5h ${s.five_hour_used_pct ?? 'n/a'}%`);
} else if (cmd === 'decide') {
  const [verdict, why, s] = decide();
  console.log(`${verdict}: ${why}`);
  console.log(JSON.stringify(s));
} else {
  console.error('usage: usage.sh status | mark <event> | decide'); process.exit(2);
}
