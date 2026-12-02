// Replays every write the Flutter repositories make (recorded by
// test/data/firestore/write_replay_fixture_test.dart into
// test/fixtures/firestore_writes/app_writes.json) on the rules emulator, as
// the user who made it. Each must be ALLOWED; tampered copies must be DENIED.
const fs = require('fs');
const path = require('path');
const { assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, writeBatch, serverTimestamp, setDoc, Timestamp } = require('firebase/firestore');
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

  // Security finding 2: rules cap document accesses per batch, so a batch of
  // many owner deletes (each calls isOwner) must still be accepted.
  describe('large owner delete batches', () => {
    for (const n of [25, 100, 500]) {
      it(`one batch deleting ${n - 1} board checks plus the target is allowed (${n} writes)`, async () => {
        await env.withSecurityRulesDisabled(async (ctx) => {
          const db = ctx.firestore();
          await setDoc(doc(db, 'boards/bx'), { name: 'B', ownerId: 'ana', joinCode: 'K7P-29Q', createdAt: Timestamp.now() });
          await setDoc(doc(db, 'boards/bx/members/ana'), { uid: 'ana', name: 'Ana', nameKey: 'ana', role: 'owner', code: 'K7P-29Q', joinedAt: Timestamp.now() });
          await setDoc(doc(db, 'boards/bx/targets/tx'), { title: 't' });
          for (let i = 0; i < n - 1; i += 1) {
            await setDoc(doc(db, `boards/bx/targets/tx/checks/u${i}_2026-01-01`), { value: 5, inStock: true, checkedAt: Timestamp.now() });
          }
        });
        const db = env.authenticatedContext('ana').firestore();
        const batch = writeBatch(db);
        for (let i = 0; i < n - 1; i += 1) batch.delete(doc(db, `boards/bx/targets/tx/checks/u${i}_2026-01-01`));
        batch.delete(doc(db, 'boards/bx/targets/tx'));
        await assertSucceeds(batch.commit());
      });
    }
  });
});
