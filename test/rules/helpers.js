const fs = require('fs');
const path = require('path');
const { initializeTestEnvironment } = require('@firebase/rules-unit-testing');
const { serverTimestamp, Timestamp, doc, setDoc } = require('firebase/firestore');

require('firebase/firestore').setLogLevel('silent');
const PROJECT = 'demo-lookout';

async function newEnv() {
  return initializeTestEnvironment({
    projectId: PROJECT,
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, '..', '..', 'firestore.rules'), 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
}

const ts = () => serverTimestamp();

function utcDay(d = new Date()) {
  return d.toISOString().slice(0, 10);
}
function dayOffset(n) {
  return utcDay(new Date(Date.now() + n * 86400000));
}

const condition = (over = {}) => ({ kind: 'belowTarget', threshold: 100, currency: 'CAD', ...over });
const locator = (over = {}) => ({ path: 'a/b', index: 0, ...over });

const watch = (over = {}) => ({
  type: 'price',
  title: 'Sony headphones',
  sourceUrl: 'https://example.com/p',
  sourceKind: 'jsonld',
  locator: locator(),
  condition: condition(),
  status: 'active',
  createdAt: ts(),
  ...over,
});

const target = (over = {}) => ({
  title: 'Intro textbook',
  type: 'price',
  sourceUrl: 'https://example.com/t',
  sourceKind: 'jsonld',
  locator: locator(),
  condition: condition(),
  createdAt: ts(),
  ...over,
});

const CODE = 'K7P-29Q';

// Seeds (rules disabled): board b1 owned by "owner", member "mem", target t1.
async function seedBoard(env) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const now = Timestamp.now();
    await setDoc(doc(db, 'boards/b1'), { name: 'Textbooks', ownerId: 'owner', joinCode: CODE, createdAt: now });
    await setDoc(doc(db, 'joinCodes', CODE), { boardId: 'b1' });
    await setDoc(doc(db, 'boards/b1/members/owner'), { uid: 'owner', name: 'Olive', nameKey: 'olive', role: 'owner', code: CODE, joinedAt: now });
    await setDoc(doc(db, 'boards/b1/members/mem'), { uid: 'mem', name: 'Max', nameKey: 'max', role: 'member', code: CODE, joinedAt: now });
    await setDoc(doc(db, 'boards/b1/names/olive'), { uid: 'owner' });
    await setDoc(doc(db, 'boards/b1/names/max'), { uid: 'mem' });
    await setDoc(doc(db, 'boards/b1/targets/t1'), target({ createdAt: now }));
    // b3: owned by owner, joinCode has no joinCodes doc yet (tests the !exists(board) clause).
    await setDoc(doc(db, 'boards/b3'), { name: 'Third', ownerId: 'owner', joinCode: 'C3C-333', createdAt: now });
    await setDoc(doc(db, 'boards/b3/members/owner'), { uid: 'owner', name: 'Olive', nameKey: 'olive', role: 'owner', code: 'C3C-333', joinedAt: now });
    await setDoc(doc(db, 'boards/b2'), { name: 'Other', ownerId: 'other', joinCode: 'B2B-222', createdAt: now });
    await setDoc(doc(db, 'joinCodes', 'B2B-222'), { boardId: 'b2' });
    await setDoc(doc(db, 'boards/b2/members/other'), { uid: 'other', name: 'Otto', nameKey: 'otto', role: 'owner', code: 'B2B-222', joinedAt: now });
    await setDoc(doc(db, 'boards/b2/targets/t1'), target({ createdAt: now }));
  });
}

// Avoid the UTC-midnight flake: wait out the last seconds of a UTC day.
async function avoidMidnight(marginMs = 15000) {
  const left = 86400000 - (Date.now() % 86400000);
  if (left < marginMs) await new Promise((r) => setTimeout(r, left + 500));
}

module.exports = { avoidMidnight, newEnv, ts, utcDay, dayOffset, condition, locator, watch, target, seedBoard, CODE, Timestamp };
