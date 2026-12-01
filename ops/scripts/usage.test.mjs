// Regression tests for ops/scripts/usage.mjs. Run: node ops/scripts/usage.test.mjs (gate.sh runs it).
// Each case writes a ledger to a temp file and runs usage.mjs with a fixed clock, run id and run cost.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT = join(dirname(fileURLToPath(import.meta.url)), 'usage.mjs');
const HEAD = 'utc\trun\tevent\tcost_units\tfive_hour_pct\tlabel\n';
const iso = (t) => new Date(t * 1000).toISOString();
const T = (s) => Date.parse(s) / 1000;

// The real ledger from Nov 29-30 (legacy rows, no window-start yet).
const REAL = `utc\trun\tevent\tcost_units\tfive_hour_pct
2026-11-29T17:21:44.909Z\t20261129T171822Z-1111116323\tsprint-start\t294\t
2026-11-29T17:41:17.791Z\t20261129T171822Z-1111116323\tlimit-hit\t10187\t
2026-11-29T17:41:17.856Z\t20261129T171822Z-1111116323\tlimit-hit\t10187\t
2026-11-29T17:41:22.247Z\t20261129T171822Z-1111116323\tlimit-hit\t10284\t
2026-11-29T22:34:09.163Z\t20261129T211731Z-41259475\tlimit-hit\t47094\t
2026-11-29T22:34:09.474Z\t20261129T211731Z-41259475\tlimit-hit\t47094\t
2026-11-30T02:49:44.955Z\t20261130T021805Z-2333220506\tsprint-end\t13479\t
2026-11-30T02:51:54.241Z\t20261130T021805Z-2333220506\tsprint-start\t15539\t
2026-11-30T03:42:19.452Z\t20261130T021805Z-2333220506\tlimit-hit\t49832\t
2026-11-30T03:42:19.766Z\t20261130T021805Z-2333220506\tlimit-hit\t49832\t
2026-11-30T07:40:01.500Z\t20261130T071811Z-787327034\tsprint-end\t10439\t
2026-11-30T07:40:01.674Z\t20261130T071811Z-787327034\tsprint-start\t10439\t
2026-11-30T08:51:57.074Z\t20261130T071811Z-787327034\tlimit-hit\t58449\t
`;

const dir = mkdtempSync(join(tmpdir(), 'usage-test-'));
let n = 0;
function run(ledger, now, runId, cost, ...args) {
  const f = join(dir, `l${n++}.tsv`);
  writeFileSync(f, ledger);
  const out = execFileSync('node', [SCRIPT, ...args], {
    env: { ...process.env, OPS_USAGE_LOG: f, OPS_NOW: String(now), OPS_RUN_ID: runId, OPS_RUN_COST: String(cost), OPS_NO_PROBE: '1' },
  }).toString();
  return { out, ledger: readFileSync(f, 'utf8') };
}

const cases = [];
const check = (name, ok, detail) => cases.push([name, ok, detail]);

// 1. The real ledger teaches a budget near 50k (the 10k window shared with the owner's session is dropped).
{
  const { out } = run(REAL, T('2026-12-01T12:00:00Z'), '20261201T120000Z-1', 500, 'status');
  const s = JSON.parse(out);
  check('real ledger budget is the clean-window median', s.budget_units === 49832 && s.budget_samples === 3, out);
}
// 2. First run after a limit hit opens a new window and has room.
{
  const { out, ledger } = run(REAL, T('2026-12-01T12:00:00Z'), '20261201T120000Z-1', 500, 'preflight');
  check('new window after a limit hit: GO', out.startsWith('GO'), out);
  check('preflight logs window-start and run-start', /window-start/.test(ledger) && /run-start/.test(ledger), ledger);
}
// 3. A run in the same window after a clean wrap-up that used most of it: STOP before setup.
{
  const t0 = T('2026-12-01T12:00:00Z');
  const L = HEAD + [
    `${iso(t0)}\t20261201T120000Z-1\twindow-start\t0\t\t`,
    `${iso(t0 + 60)}\t20261201T120000Z-1\trun-start\t200\t\t`,
    `${iso(t0 + 5000)}\t20261201T120000Z-1\tstep-end\t30000\t\tdev/2`,
    `${iso(t0 + 5400)}\t20261201T120000Z-1\twrap-up\t41000\t\t`,
  ].join('\n') + '\n';
  const { out, ledger } = run(L, t0 + 7200, '20261201T140000Z-2', 300, 'preflight');
  check('same window, mostly used: STOP', out.startsWith('STOP'), out);
  check('no second window-start inside an open window', (ledger.match(/window-start/g) || []).length === 1, ledger);
  // ...and once the 5 hours are over, a new window opens.
  const late = run(L, t0 + 5 * 3600 + 600, '20261201T171000Z-3', 300, 'preflight');
  check('after 5 hours: new window, GO', late.out.startsWith('GO') && (late.ledger.match(/window-start/g) || []).length === 2, late.out);
}
// 4. Step sizing: learned per-agent dev cost decides whether a batch still fits.
{
  const t0 = T('2026-12-01T12:00:00Z');
  const L = HEAD + [
    `${iso(t0)}\tR1\twindow-start\t0\t\t`,
    `${iso(t0 + 10)}\tR1\trun-start\t100\t\t`,
    `${iso(t0 + 3000)}\tR1\tstep-end\t20100\t\tdev/2`,      // 10k per dev agent
  ].join('\n') + '\n';
  // used 30000 of 45000 (default budget, no limit hits yet); reserve 3000 + 3600 => room 8400
  const one = run(L, t0 + 3600, 'R1', 30000, 'decide', 'step', 'dev', '1');
  check('room 8.4k < one dev agent (10k): WRAP_UP', one.out.startsWith('WRAP_UP'), one.out);
  const docs = run(L, t0 + 3600, 'R1', 30000, 'decide', 'step', 'docs', '1');
  check('room 8.4k >= docs (3k default): CONTINUE', docs.out.startsWith('CONTINUE'), docs.out);
  // The run's own marks (20.1k) floor its cost even if the transcript reading is lower: room 18.3k.
  const floor = run(L, t0 + 3600, 'R1', 12000, 'decide', 'step', 'dev', '2');
  check('marks floor the run cost: two dev agents (20k) > 18.3k room: WRAP_UP', floor.out.startsWith('WRAP_UP') && /18300/.test(floor.out), floor.out);
  const fresh = run(L, t0 + 3600, 'R1', 12000, 'decide', 'step', 'dev', '1');
  check('18.3k room >= one dev agent (10k): CONTINUE', fresh.out.startsWith('CONTINUE'), fresh.out);
  const sprint = run(L, t0 + 3600, 'R1', 30000, 'decide', 'sprint');
  check('sprint with 8.4k room: MINI_SPRINT', sprint.out.startsWith('MINI_SPRINT'), sprint.out);
}
// 4b. Review findings: chained windows, the boundary, one huge sample, the preflight message.
{
  const t0 = T('2026-12-01T15:18:00Z');
  // R5 worked past its window's end (20:18) and used 33k after it; R6 at 22:18 must count that.
  const L = HEAD + [
    `${iso(t0)}\tR5\twindow-start\t0\t\t`,
    `${iso(t0 + 60)}\tR5\trun-start\t100\t\t`,
    `${iso(t0 + 4.9 * 3600)}\tR5\tstep-end\t40000\t\tdev/2`,
    `${iso(t0 + 7 * 3600)}\tR5\twrap-up\t73000\t\t`,
  ].join('\n') + '\n';
  const r6 = run(L, t0 + 7 * 3600 + 60, 'R6', 200, 'preflight');
  // 45000 budget - (33000 after the boundary + 200 own) - 6600 reserve = 5200 (without chaining: 38200).
  check('work past the window end is counted in the next window', /^GO: 5200 units/.test(r6.out) && /chained/.test(r6.ledger), r6.out);
  // The next hourly run arriving 1 minute before start+5h is already in a new window.
  const L2 = HEAD + [`${iso(t0)}\tR1\twindow-start\t0\t\t`, `${iso(t0 + 600)}\tR1\twrap-up\t47000\t\t`].join('\n') + '\n';
  const edge = run(L2, t0 + 5 * 3600 - 60, 'R2', 100, 'preflight');
  check('one minute before start+5h counts as a new window: GO', edge.out.startsWith('GO') && /new window/.test(edge.out), edge.out);
  // A single huge dev sample must not block dev in a fresh window.
  const L3 = HEAD + [
    `${iso(t0)}\tR1\twindow-start\t0\t\t`, `${iso(t0 + 10)}\tR1\trun-start\t0\t\t`,
    `${iso(t0 + 3000)}\tR1\tstep-end\t41000\t\tdev/1`, `${iso(t0 + 3100)}\tR1\twrap-up\t42000\t\t`,
  ].join('\n') + '\n';
  const big = run(L3, t0 + 6 * 3600, 'R2', 500, 'decide', 'step', 'dev', '1');
  check('one huge sample does not block a dev agent in a fresh window', big.out.startsWith('CONTINUE'), big.out);
}
// 5. The deadline wins over everything.
{
  const late = T('2026-12-08T03:00:00Z');
  check('deadline: preflight STOP', run(REAL, late, 'R9', 0, 'preflight').out.startsWith('STOP'), '');
  check('deadline: decide WRAP_UP', run(REAL, late, 'R9', 0, 'decide', 'step', 'docs', '1').out.startsWith('WRAP_UP'), '');
}
// 6. mark step-end stores the batch size in the label.
{
  const { ledger } = run(HEAD, T('2026-12-01T12:00:00Z'), 'R1', 1234, 'mark', 'step-end', 'review', '4');
  check('step-end label carries the agent count', /\tstep-end\t1234\t\treview\/4/.test(ledger), ledger);
}

let failed = 0;
for (const [name, ok, detail] of cases) if (!ok) { failed++; console.error(`FAIL: ${name}\n${detail}`); }
console.log(`usage: ${cases.length - failed}/${cases.length} cases ok`);
process.exit(failed ? 1 : 0);
