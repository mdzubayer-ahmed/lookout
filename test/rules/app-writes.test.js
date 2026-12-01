// Replays every write the Flutter repositories make (recorded by
// test/data/firestore/write_replay_fixture_test.dart into
// test/fixtures/firestore_writes/app_writes.json) on the rules emulator, as
// the user who made it. Each must be ALLOWED; tampered copies must be DENIED.
const fs = require('fs');
const path = require('path');
const { assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, writeBatch, serverTimestamp } = require('firebase/firestore');
const { newEnv, utcDay, dayOffset } = require('./helpers');

const fixture = JSON.parse(
  fs.readFileSync(path.join(__dirname, '..', 'fixtures', 'firestore_writes', 'app_writes.json'), 'utf8'),
);
const steps = fixture.steps;

const decode = (v) => {
  if (v && typeof v === 'object' && !Array.isArray(v)) {
    if (v.$serverTimestamp) return serverTimestamp();
    return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, decode(x)]));
  }
  return v;
};

describe('app writes (replayed from the Dart repositories)', () => {
  let env;
  before(async () => { env = await newEnv(); });
  after(async () => { await env.cleanup(); });
  beforeEach(async () => { await env.clearFirestore(); });

  const today = () => utcDay();
  const batchFor = (step, { day = today(), mutate } = {}) => {
    const db = env.authenticatedContext(step.actor).firestore();
    const batch = writeBatch(db);
    let writes = step.writes.map((w) => ({ ...w, path: w.path.replace('{today}', day), data: decode(w.data) }));
    if (mutate) writes = mutate(writes);
    for (const w of writes) {
      const ref = doc(db, w.path);
      if (w.kind === 'delete') batch.delete(ref);
      else if (w.kind === 'update') batch.update(ref, w.data);
      else batch.set(ref, w.data);
    }
    return batch;
  };
  const replay = async (upTo) => {
    for (const s of steps.slice(0, upTo)) await assertSucceeds(batchFor(s).commit());
  };
  const indexOf = (name, actor, nth = 0) => {
    const hits = steps.map((s, i) => [s, i]).filter(([s]) => s.name === name && (!actor || s.actor === actor));
    return hits[nth][1];
  };

  it('every recorded write is allowed, in order', async () => {
    await replay(steps.length);
  });

  steps.forEach((s, i) => {
    it(`allowed on its own after its predecessors: #${i} ${s.actor} ${s.name}`, async () => {
      await replay(i);
      await assertSucceeds(batchFor(s).commit());
    });
  });

  describe('tampered copies are denied', () => {
    it('board create without nameKey on the owner member', async () => {
      const i = indexOf('board create');
      await replay(i);
      await assertFails(batchFor(steps[i], {
        mutate: (ws) => ws.map((w) => {
          if (!w.path.includes('/members/')) return w;
          const { nameKey, ...rest } = w.data;
          return { ...w, data: rest };
        }),
      }).commit());
    });

    it('board create without the names doc', async () => {
      const i = indexOf('board create');
      await replay(i);
      await assertFails(batchFor(steps[i], { mutate: (ws) => ws.filter((w) => !w.path.includes('/names/')) }).commit());
    });

    it('join without the names doc', async () => {
      const i = indexOf('board join', 'ben');
      await replay(i);
      await assertFails(batchFor(steps[i], { mutate: (ws) => ws.filter((w) => !w.path.includes('/names/')) }).commit());
    });

    it('leave that keeps the names doc', async () => {
      const i = indexOf('board leave');
      await replay(i);
      await assertFails(batchFor(steps[i], { mutate: (ws) => ws.filter((w) => !w.path.includes('/names/')) }).commit());
    });

    it('board check with a backdated id', async () => {
      const i = indexOf('board check add', 'ben');
      await replay(i);
      await assertFails(batchFor(steps[i], { day: dayOffset(-1) }).commit());
    });

    it('watch create with a client createdAt', async () => {
      const i = indexOf('watch create + first check');
      await replay(i);
      await assertFails(batchFor(steps[i], {
        mutate: (ws) => ws.map((w) => (w.data && w.data.createdAt ? { ...w, data: { ...w.data, createdAt: new Date(0) } } : w)),
      }).commit());
    });
  });
});
