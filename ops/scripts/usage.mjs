// Usage budget for the autonomous team (ADR-0005, amended 2026-12-01). Run through ops/scripts/usage.sh.
//
//   usage.sh preflight               right after lock.sh acquire: opens a new 5-hour window if one has
//                                    started, logs run-start, prints GO or STOP (STOP = release and end)
//   usage.sh decide step <label> [n] before launching a step of n agents (default 1): CONTINUE | WRAP_UP
//   usage.sh decide sprint           before planning a sprint: FULL_SPRINT | MINI_SPRINT | WRAP_UP
//   usage.sh mark <event> [label]    step-end <label> | sprint-start | sprint-end | mini-end | wrap-up | limit-hit
//   usage.sh status                  everything known about the window, as JSON
//
// Why steps: a sprint costs more than a whole 5-hour window (Nov 29-30: windows of 47-58k units held 80-100
// minutes of team work), so checking only between sprints always ran into the limit. Checking before every
// step that launches agents lets a run stop cleanly with the hand-off reserve still available.
//
// Window model. The subscription window is 5 hours from the first request after a reset. The team logs a
// window-start when a run begins and (a) no window is open, (b) the open window is over 5 hours old, or
// (c) the open window ended in a limit hit (this run was accepted, so the window reset). Usage in the
// window = the summed cost of every team run in it (this run's live cost from its transcripts). Budget
// = median of past windows that ended in a limit hit (outliers under half the median are dropped: the
// owner's own Claude use shares the window), else a default seeded from the Nov 29-30 data.
// Readings from the status-line probe (.git/ops-usage.json) are used instead when fresh (local runs).
//
// Never stalls the team: errors and missing data fall back to CONTINUE / GO; the deadline always wins.
import { existsSync, readFileSync, readdirSync, statSync, appendFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { homedir } from 'node:os';
import { execSync } from 'node:child_process';

const sh = (c) => execSync(c, { stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim();
const DEADLINE = 1796700540;      // code deadline 2026-12-08T03:29Z; no new work in its last hour
const COMMON = sh('git rev-parse --path-format=absolute --git-common-dir');
const ROOT = sh('git rev-parse --show-toplevel');
const MAIN = resolve(COMMON, '..');
const STATE_DIR = join(MAIN, '.ops-state');
const LOG = process.env.OPS_USAGE_LOG || join(STATE_DIR, 'USAGE.tsv');
const RUN_ID_FILE = join(MAIN, '.ops-run-id');
const CONFIG_DIR = process.env.CLAUDE_CONFIG_DIR || join(homedir(), '.claude');
const WINDOW_S = 5 * 3600;
const DEFAULT_BUDGET = 45000;     // units; Nov 29-30 windows that hit the limit used 47k-58k
const HANDOFF_RESERVE = 3000;     // units kept for STATE/RUNLOG/brief/release after the last step
const SAFETY_FRACTION = 0.08;     // of the budget, for estimate error
const MIN_STEP = 3000;            // below this much room a run does nothing useful
const EARLY_SLACK_S = 600;        // treat a window as over 10 minutes early (our start time lags the real one)
const MIN_SAMPLE = 500;           // step samples smaller than this are mark noise
const FRESH_FRACTION = 0.25;      // below this share of the budget used, one agent always fits
const STEP_DEFAULT = { planning: 5000, design: 3000, dev: 9000, test: 4000, review: 6000, fix: 6000,
  docs: 3000, release: 3000, retro: 2000, other: 5000 };   // per agent; learned medians replace them
const PROBE_MAX_AGE_S = 15 * 60;
const MODEL_WEIGHT = (m = '') => (/opus/i.test(m) ? 5 : /haiku/i.test(m) ? 1 : 3);
const now = () => Number(process.env.OPS_NOW || Math.floor(Date.now() / 1000));

const runId = () => process.env.OPS_RUN_ID || (existsSync(RUN_ID_FILE) ? readFileSync(RUN_ID_FILE, 'utf8').trim() : 'local');
const runStart = () => {
  const m = runId().match(/^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z/);
  const t = m ? Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]) / 1000 : 0;
  return t && now() - t < 12 * 3600 ? t : now() - WINDOW_S;
};
const slug = (p) => p.replace(/[^A-Za-z0-9]/g, '-');
const median = (a) => { if (!a.length) return null; const s = [...a].sort((x, y) => x - y); return s[Math.floor(s.length / 2)]; };

function probe() {
  if (process.env.OPS_NO_PROBE) return null;
  let best = null;
  for (const f of new Set([join(COMMON, 'ops-usage.json'), join(ROOT, '.ops-usage.json'), join(MAIN, '.ops-usage.json')])) {
    try {
      const p = JSON.parse(readFileSync(f, 'utf8'));
      const five = p.five_hour;
      if (!five || typeof five.used_percentage !== 'number') continue;
      const age = now() - (p.written_at || 0);
      if (age < 0 || age > PROBE_MAX_AGE_S) continue;
      if (five.resets_at && five.resets_at < now()) continue;
      if (!best || p.written_at > best.written_at) best = { used: five.used_percentage, resets_at: five.resets_at || null, written_at: p.written_at };
    } catch { /* missing or unreadable */ }
  }
  return best;
}

// Weighted tokens from this project's transcripts since `since`; per API message id the largest entry wins.
function transcriptCost(since) {
  if (process.env.OPS_RUN_COST) return Number(process.env.OPS_RUN_COST);   // tests
  const base = join(CONFIG_DIR, 'projects');
  const wanted = new Set([slug(ROOT), slug(MAIN), slug(resolve(MAIN, '..'))]);
  const files = [];
  const walk = (d, depth) => {
    let entries = [];
    try { entries = readdirSync(d, { withFileTypes: true }); } catch { return; }
    for (const e of entries) {
      const p = join(d, e.name);
      try {
        if (e.isDirectory() && depth < 3) walk(p, depth + 1);
        else if (e.isFile() && e.name.endsWith('.jsonl') && statSync(p).mtimeMs / 1000 >= since) files.push(p);
      } catch { /* vanished */ }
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
      const [utc, run, event, cost, pct, label] = l.split('\t');
      return { t: Date.parse(utc) / 1000, run, event, cost: +cost || 0, pct: pct ? +pct : null, label: label || '' };
    }).filter((r) => r.t > 0).sort((a, b) => a.t - b.t);
  } catch { return []; }
}

// Team usage between t0 and t1 (inclusive): per run, the largest cost seen minus its cost just before t0.
function usageBetween(rows, t0, t1, exceptRun = null) {
  const perRun = new Map();
  for (const r of rows) {
    if (r.run === exceptRun || r.event === 'window-start') continue;
    const e = perRun.get(r.run) || { before: 0, max: 0, inside: false };
    if (r.t < t0) e.before = Math.max(e.before, r.cost);
    else if (r.t <= t1) { e.max = Math.max(e.max, r.cost); e.inside = true; }
    perRun.set(r.run, e);
  }
  let sum = 0;
  for (const e of perRun.values()) if (e.inside) sum += Math.max(0, e.max - e.before);
  return sum;
}

// Windows as [start, end, endedByLimit]. Logged window-start rows when present; older logs (before
// window-start existed) are split at limit hits, a window starting at the first row after the last hit.
function windows(rows) {
  const out = [];
  const starts = rows.filter((r) => r.event === 'window-start').map((r) => r.t);
  const hits = rows.filter((r) => r.event === 'limit-hit').map((r) => r.t);
  if (starts.length) {
    starts.forEach((s, i) => {
      const next = i + 1 < starts.length ? starts[i + 1] : Infinity;
      const hit = hits.find((h) => h >= s && h < next && h <= s + WINDOW_S);
      out.push([s, hit ?? Math.min(next, s + WINDOW_S), hit !== undefined]);
    });
  }
  // Legacy part: everything before the first logged window-start.
  const legacyEnd = starts.length ? starts[0] : Infinity;
  let begin = null;
  for (const r of rows) {
    if (r.t >= legacyEnd) break;
    if (begin === null) begin = r.t;
    if (r.event === 'limit-hit') {
      out.push([Math.max(begin, r.t - WINDOW_S), r.t, true]);
      begin = null;
    }
  }
  // Dedupe windows that end within 10 minutes of each other (the hook fires once per stopping agent).
  const sorted = out.sort((a, b) => a[1] - b[1]);
  const dedup = [];
  for (const w of sorted) {
    const last = dedup[dedup.length - 1];
    if (last && last[2] && w[2] && w[1] - last[1] < 600) { last[0] = Math.min(last[0], w[0]); continue; }
    dedup.push(w);
  }
  return dedup;
}

function learnedBudget(rows) {
  const totals = windows(rows).filter((w) => w[2]).map(([s, e]) => usageBetween(rows, s, e)).filter((x) => x > 0);
  if (!totals.length) return { budget: DEFAULT_BUDGET, samples: 0 };
  const m = median(totals);
  const clean = totals.filter((x) => x >= 0.5 * m);   // owner's own use shrinks some windows
  return { budget: Math.round(median(clean)), samples: clean.length };
}

function stepCost(rows, label, n, cap = 0) {
  const deltas = [];
  rows.forEach((r, i) => {
    const [name, agents] = r.label.split('/');
    if (r.event !== 'step-end' || name !== label) return;
    for (let k = i - 1; k >= 0; k--) if (rows[k].run === r.run) { deltas.push((r.cost - rows[k].cost) / Math.max(1, Number(agents) || 1)); break; }
  });
  const recent = deltas.filter((d) => d >= MIN_SAMPLE).slice(-7);   // adapt to the latest work
  let per = median(recent) ?? STEP_DEFAULT[label] ?? STEP_DEFAULT.other;
  if (cap) per = Math.min(per, cap);   // one huge sample must not block a step forever
  return Math.round(per * Math.max(1, n));
}

// The open window, or where a new one would start. A window is treated as over 10 minutes before
// start+5h (our logged start lags the real first request). If team work went on past a window's end, the
// next window began at that end, not when the next preflight runs, so it is chained forward in 5-hour steps.
function currentWindow(rows) {
  const p = probe();
  if (p && p.resets_at) return { start: p.resets_at - WINDOW_S, fromProbe: true, open: true };
  const starts = rows.filter((r) => r.event === 'window-start');
  if (!starts.length) return { start: null, open: false, nextStart: now() };
  let s = starts[starts.length - 1].t;
  if (rows.some((r) => r.event === 'limit-hit' && r.t >= s)) return { start: s, open: false, nextStart: now() };
  if (now() < s + WINDOW_S - EARLY_SLACK_S) return { start: s, open: true };
  while (now() >= s + WINDOW_S - EARLY_SLACK_S && rows.some((r) => r.event !== 'window-start' && r.t >= s + WINDOW_S)) s += WINDOW_S;
  if (now() < s + WINDOW_S - EARLY_SLACK_S && s > starts[starts.length - 1].t) return { start: s, open: false, nextStart: s, chained: true };
  return { start: s, open: false, nextStart: now() };
}

function status() {
  const rows = readLog();
  const me = runId();
  const p = probe();
  const { budget, samples } = learnedBudget(rows);
  const win = currentWindow(rows);
  const live = transcriptCost(runStart());
  const myMarks = rows.filter((r) => r.run === me).map((r) => r.cost);
  const mine = Math.max(live, myMarks.length ? Math.max(...myMarks) : 0);
  let used;
  if (p) used = Math.round((p.used / 100) * budget);
  else if (win.open) used = usageBetween(rows, win.start, now(), me) + mine;
  else used = mine;
  const reserve = HANDOFF_RESERVE + Math.round(SAFETY_FRACTION * budget);
  return { source: p ? 'statusline' : 'estimate', five_hour_used_pct: p?.used ?? null,
    window_open: win.open, window_start: win.start ? new Date(win.start * 1000).toISOString() : null,
    budget_units: budget, budget_samples: samples, used_units: used, run_cost_units: mine,
    remaining_units: budget - used, reserve_units: reserve, room_units: budget - used - reserve };
}

function log(event, label = '', s = status(), at = now()) {
  if (!existsSync(LOG)) {
    if (!existsSync(STATE_DIR) && !process.env.OPS_USAGE_LOG) throw new Error('no .ops-state worktree; run lock.sh first');
    appendFileSync(LOG, 'utc\trun\tevent\tcost_units\tfive_hour_pct\tlabel\n');
  }
  appendFileSync(LOG, `${new Date(at * 1000).toISOString()}\t${runId()}\t${event}\t${s.run_cost_units}\t${s.five_hour_used_pct ?? ''}\t${label}\n`);
}

const nearDeadline = () => now() >= DEADLINE - 3600;

function preflight() {
  if (nearDeadline()) return ['STOP', 'less than an hour to the code deadline'];
  const rows = readLog();
  const win = currentWindow(rows);
  const isNew = !win.open && !win.fromProbe;
  if (isNew) log('window-start', win.chained ? 'chained' : '', { run_cost_units: 0, five_hour_used_pct: null }, win.nextStart);
  log('run-start');
  const s = status();
  if (s.room_units < MIN_STEP) return ['STOP', `window nearly used (${s.used_units}/${s.budget_units} units, reserve ${s.reserve_units}); release the lock and end`];
  return ['GO', `${s.room_units} units of room (budget ${s.budget_units}, ${isNew ? 'new window' : 'window already open'})`];
}

function decide(kind, label, n) {
  if (nearDeadline()) return ['WRAP_UP', 'less than an hour to the code deadline: no new work'];
  const rows = readLog();
  const s = status();
  if (kind === 'sprint') {
    const cap = Math.round(0.5 * (s.budget_units - s.reserve_units));
    const full = stepCost(rows, 'planning', 1, cap) + stepCost(rows, 'dev', 1, cap);
    const mini = Math.min(stepCost(rows, 'fix', 1, cap), stepCost(rows, 'docs', 1, cap));
    if (s.room_units >= full) return ['FULL_SPRINT', `${s.room_units} units of room; planning + first dev batch ~${full}`];
    if (s.room_units >= mini) return ['MINI_SPRINT', `${s.room_units} units of room; enough for one small step (~${mini})`];
    return ['WRAP_UP', `${Math.max(0, s.room_units)} units of room after the hand-off reserve`];
  }
  const cap = Math.round(0.5 * (s.budget_units - s.reserve_units));
  const need = stepCost(rows, label || 'other', n, cap);
  if (s.room_units >= need) return ['CONTINUE', `${s.room_units} units of room; ${label} x${n} ~${need}`];
  if (n === 1 && s.used_units < FRESH_FRACTION * s.budget_units && s.room_units >= MIN_STEP) {
    return ['CONTINUE', `fresh window (${s.used_units}/${s.budget_units} used): one ${label} agent always runs`];
  }
  return ['WRAP_UP', `${label} x${n} needs ~${need} but only ${Math.max(0, s.room_units)} units of room are left; hand off now`];
}

const [cmd, a1, a2, a3] = process.argv.slice(2);
const EVENTS = ['step-end', 'sprint-start', 'sprint-end', 'mini-end', 'wrap-up', 'limit-hit'];
try {
  if (cmd === 'status') console.log(JSON.stringify(status(), null, 2));
  else if (cmd === 'preflight') { const [v, why] = preflight(); console.log(`${v}: ${why}`); }
  else if (cmd === 'decide') {
    const kind = a1 === 'step' ? 'step' : 'sprint';
    const [v, why] = decide(kind, kind === 'step' ? a2 : '', kind === 'step' ? Number(a3 || 1) : 1);
    console.log(`${v}: ${why}`);
  } else if (cmd === 'mark') {
    if (!EVENTS.includes(a1)) { console.error(`mark ${EVENTS.join('|')} [label]`); process.exit(2); }
    if (a1 === 'step-end' && !STEP_DEFAULT[a2 || '']) { console.error(`step-end needs a label: ${Object.keys(STEP_DEFAULT).join('|')}`); process.exit(2); }
    // step-end labels carry the batch size as "<label>/<agents>", used to learn the per-agent cost.
    const s = status();
    log(a1, a1 === 'step-end' ? `${a2}/${Math.max(1, Number(a3) || 1)}` : (a2 || ''), s);
    console.log(`marked ${a1}${a2 ? ' ' + a2 : ''}: run cost ${s.run_cost_units}, window ${s.used_units}/${s.budget_units} units`);
  } else { console.error('usage: usage.sh preflight | decide sprint | decide step <label> [n] | mark <event> [label] [n] | status'); process.exit(2); }
} catch (e) {
  if (cmd === 'decide') { console.log(nearDeadline() ? 'WRAP_UP: deadline' : `CONTINUE: usage check failed (${e.message}); keep going`); process.exit(0); }
  if (cmd === 'preflight') { console.log(nearDeadline() ? 'STOP: deadline' : `GO: usage check failed (${e.message})`); process.exit(0); }
  throw e;
}
