const { assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc, collection, writeBatch } = require('firebase/firestore');
const { newEnv, ts, watch, condition, Timestamp } = require('./helpers');

describe('user data: watches and checks', () => {
  let env;
  before(async () => { env = await newEnv(); });
  after(async () => { await env.cleanup(); });
  beforeEach(async () => {
    await env.clearFirestore();
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'users/alice/watches/w1'), watch({ createdAt: Timestamp.now() }));
      await setDoc(doc(db, 'users/alice/watches/w1/checks/c1'), { value: 10, inStock: true, checkedAt: Timestamp.now(), hash: null });
    });
  });

  const alice = () => env.authenticatedContext('alice').firestore();
  const bob = () => env.authenticatedContext('bob').firestore();
  const out = () => env.unauthenticatedContext().firestore();

  describe('watches get / list', () => {
    it('watches get: owner allowed', () => assertSucceeds(getDoc(doc(alice(), 'users/alice/watches/w1'))));
    it('watches get: other user denied', () => assertFails(getDoc(doc(bob(), 'users/alice/watches/w1'))));
    it('watches get: signed-out denied', () => assertFails(getDoc(doc(out(), 'users/alice/watches/w1'))));
    it('watches list: owner allowed', () => assertSucceeds(getDocs(collection(alice(), 'users/alice/watches'))));
    it('watches list: other user denied', () => assertFails(getDocs(collection(bob(), 'users/alice/watches'))));
    it('watches list: signed-out denied', () => assertFails(getDocs(collection(out(), 'users/alice/watches'))));
  });

  describe('watches create', () => {
    const ref = (db) => doc(db, 'users/alice/watches/new');
    it('watches create: owner valid allowed', () => assertSucceeds(setDoc(ref(alice()), watch())));
    it('watches create: owner with lastCheckedAt == request.time allowed', () =>
      assertSucceeds(setDoc(ref(alice()), watch({ lastCheckedAt: ts(), lastValue: 12.5, lastInStock: true }))));
    it('watches create: other user denied', () => assertFails(setDoc(ref(bob()), watch())));
    it('watches create: signed-out denied', () => assertFails(setDoc(ref(out()), watch())));
    it('watches create: extra key denied', () => assertFails(setDoc(ref(alice()), watch({ extra: 1 }))));
    it('watches create: missing key denied', () => {
      const w = watch(); delete w.title;
      return assertFails(setDoc(ref(alice()), w));
    });
    it('watches create: bad type enum denied', () => assertFails(setDoc(ref(alice()), watch({ type: 'crypto' }))));
    it('watches create: bad status enum denied', () => assertFails(setDoc(ref(alice()), watch({ status: 'weird' }))));
    it('watches create: status paused denied', () => assertFails(setDoc(ref(alice()), watch({ status: 'paused' }))));
    it('watches create: http link denied', () => assertFails(setDoc(ref(alice()), watch({ sourceUrl: 'http://example.com' }))));
    it('watches create: link over 2048 denied', () =>
      assertFails(setDoc(ref(alice()), watch({ sourceUrl: 'https://' + 'a'.repeat(2041) }))));
    it('watches create: client createdAt denied', () => assertFails(setDoc(ref(alice()), watch({ createdAt: Timestamp.now() }))));
    it('watches create: backdated createdAt denied', () =>
      assertFails(setDoc(ref(alice()), watch({ createdAt: Timestamp.fromMillis(1000) }))));
    it('watches create: client lastCheckedAt denied', () =>
      assertFails(setDoc(ref(alice()), watch({ lastCheckedAt: Timestamp.now() }))));
    it('watches create: title empty denied', () => assertFails(setDoc(ref(alice()), watch({ title: '' }))));
    it('watches create: title of 160 astral characters (320 UTF-16 units) allowed', () =>
      assertSucceeds(setDoc(ref(alice()), watch({ title: '\u{20000}'.repeat(160) }))));
    it('watches create: title of 161 astral characters (322 UTF-16 units) denied', () =>
      assertFails(setDoc(ref(alice()), watch({ title: '\u{20000}'.repeat(161) }))));
    it('watches create: title over 320 denied', () => assertFails(setDoc(ref(alice()), watch({ title: 'x'.repeat(321) }))));
    it('watches create: locator path over 300 denied', () =>
      assertFails(setDoc(ref(alice()), watch({ locator: { path: 'p'.repeat(301), index: 0 } }))));
    it('watches create: locator negative index denied', () =>
      assertFails(setDoc(ref(alice()), watch({ locator: { path: 'a', index: -1 } }))));
    it('watches create: threshold 0 denied', () =>
      assertFails(setDoc(ref(alice()), watch({ condition: condition({ threshold: 0 }) }))));
    it('watches create: threshold 100000 denied', () =>
      assertFails(setDoc(ref(alice()), watch({ condition: condition({ threshold: 100000 }) }))));
    it('watches create: threshold null allowed', () =>
      assertSucceeds(setDoc(ref(alice()), watch({ condition: condition({ threshold: null }) }))));
    it('watches create: bad condition kind denied', () =>
      assertFails(setDoc(ref(alice()), watch({ condition: condition({ kind: 'nope' }) }))));
    it('watches create: currency not 3 letters denied', () =>
      assertFails(setDoc(ref(alice()), watch({ condition: condition({ currency: 'CA' }) }))));
    it('watches create: lastValue 0 denied', () =>
      assertFails(setDoc(ref(alice()), watch({ lastValue: 0 }))));
    it('watches create: title with RLO denied', () => assertFails(setDoc(ref(alice()), watch({ title: 'a\u202Eb' }))));
    it('watches create: title with NUL denied', () => assertFails(setDoc(ref(alice()), watch({ title: 'a\u0000b' }))));
    it('watches create: title nbsp only denied', () => assertFails(setDoc(ref(alice()), watch({ title: '\u00A0' }))));
    it('watches create: page type with pageChange allowed', () =>
      assertSucceeds(setDoc(ref(alice()), watch({ type: 'page', condition: condition({ kind: 'pageChange', threshold: null }) }))));
    it('watches create: page type with belowTarget denied', () =>
      assertFails(setDoc(ref(alice()), watch({ type: 'page', condition: condition({ kind: 'belowTarget' }) }))));
    it('watches create: price type with pageChange denied', () =>
      assertFails(setDoc(ref(alice()), watch({ condition: condition({ kind: 'pageChange' }) }))));
    it('watches create: stock type with belowTarget denied', () =>
      assertFails(setDoc(ref(alice()), watch({ type: 'stock', condition: condition({ kind: 'belowTarget' }) }))));
    it('watches create: tickets type with onSale allowed', () =>
      assertSucceeds(setDoc(ref(alice()), watch({ type: 'tickets', condition: condition({ kind: 'onSale' }) }))));
    it('watches create: statusBeforePause set denied', () =>
      assertFails(setDoc(ref(alice()), watch({ statusBeforePause: 'active' }))));
  });

  describe('watches update', () => {
    const ref = (db) => doc(db, 'users/alice/watches/w1');
    it('watches update: owner may pause with statusBeforePause', () =>
      assertSucceeds(updateDoc(ref(alice()), { status: 'paused', statusBeforePause: 'active' })));
    it('watches update: owner may edit title and condition', () =>
      assertSucceeds(updateDoc(ref(alice()), { title: 'New', condition: condition({ threshold: 50 }) })));
    it('watches update: runner may set lastCheckedAt with request.time and lastValue', () =>
      assertSucceeds(updateDoc(ref(alice()), { lastCheckedAt: ts(), lastValue: 9.99, lastInStock: true })));
    it('watches update: other user denied', () => assertFails(updateDoc(ref(bob()), { title: 'x' })));
    it('watches update: signed-out denied', () => assertFails(updateDoc(ref(out()), { title: 'x' })));
    it('watches update: type change denied', () => assertFails(updateDoc(ref(alice()), { type: 'stock' })));
    it('watches update: sourceUrl change denied', () =>
      assertFails(updateDoc(ref(alice()), { sourceUrl: 'https://evil.example' })));
    it('watches update: createdAt change denied', () => assertFails(updateDoc(ref(alice()), { createdAt: ts() })));
    it('watches update: client lastCheckedAt denied', () =>
      assertFails(updateDoc(ref(alice()), { lastCheckedAt: Timestamp.now() })));
    it('watches update: client lastChangedAt denied', () =>
      assertFails(updateDoc(ref(alice()), { lastChangedAt: Timestamp.now() })));
    it('watches update: lastChangedAt request.time allowed', () =>
      assertSucceeds(updateDoc(ref(alice()), { lastChangedAt: ts() })));
    it('watches update: condition kind not allowed for the type denied', () =>
      assertFails(updateDoc(ref(alice()), { condition: condition({ kind: 'backInStock' }) })));
    it('watches update: new field denied', () => assertFails(updateDoc(ref(alice()), { sneaky: true })));
    it('watches update: bad status denied', () => assertFails(updateDoc(ref(alice()), { status: 'gone' })));
    it('watches update: lastValue 100000 denied', () => assertFails(updateDoc(ref(alice()), { lastValue: 100000 })));
  });

  describe('watches delete', () => {
    it('watches delete: owner allowed', () => assertSucceeds(deleteDoc(doc(alice(), 'users/alice/watches/w1'))));
    it('watches delete: other user denied', () => assertFails(deleteDoc(doc(bob(), 'users/alice/watches/w1'))));
    it('watches delete: signed-out denied', () => assertFails(deleteDoc(doc(out(), 'users/alice/watches/w1'))));
  });

  describe('user checks', () => {
    const cref = (db, id = 'c2') => doc(db, `users/alice/watches/w1/checks/${id}`);
    const chk = (over = {}) => ({ value: 10, inStock: true, checkedAt: ts(), hash: null, ...over });

    it('checks get: owner allowed', () => assertSucceeds(getDoc(cref(alice(), 'c1'))));
    it('checks get: other user denied', () => assertFails(getDoc(cref(bob(), 'c1'))));
    it('checks get: signed-out denied', () => assertFails(getDoc(cref(out(), 'c1'))));
    it('checks list: owner allowed', () => assertSucceeds(getDocs(collection(alice(), 'users/alice/watches/w1/checks'))));
    it('checks list: other user denied', () => assertFails(getDocs(collection(bob(), 'users/alice/watches/w1/checks'))));
    it('checks list: signed-out denied', () => assertFails(getDocs(collection(out(), 'users/alice/watches/w1/checks'))));

    it('checks create: owner allowed (watch exists)', () => assertSucceeds(setDoc(cref(alice()), chk())));
    it('checks create: page hash 64 hex allowed', () =>
      assertSucceeds(setDoc(cref(alice()), chk({ value: null, inStock: null, hash: 'a'.repeat(64) }))));
    it('checks create: first check batched with the watch allowed', async () => {
      const db = alice();
      const b = writeBatch(db);
      b.set(doc(db, 'users/alice/watches/w9'), watch());
      b.set(doc(db, 'users/alice/watches/w9/checks/c1'), chk());
      await assertSucceeds(b.commit());
    });
    it('checks create: parent watch missing denied', () =>
      assertFails(setDoc(doc(alice(), 'users/alice/watches/ghost/checks/c1'), chk())));
    it('checks create: other user denied', () => assertFails(setDoc(cref(bob()), chk())));
    it('checks create: signed-out denied', () => assertFails(setDoc(cref(out()), chk())));
    it('checks create: client checkedAt denied', () => assertFails(setDoc(cref(alice()), chk({ checkedAt: Timestamp.now() }))));
    it('checks create: value 0 denied', () => assertFails(setDoc(cref(alice()), chk({ value: 0 }))));
    it('checks create: value 100000 denied', () => assertFails(setDoc(cref(alice()), chk({ value: 100000 }))));
    it('checks create: value negative denied', () => assertFails(setDoc(cref(alice()), chk({ value: -1 }))));
    it('checks create: value string denied', () => assertFails(setDoc(cref(alice()), chk({ value: '10' }))));
    it('checks create: value NaN denied', () => assertFails(setDoc(cref(alice()), chk({ value: NaN }))));
    it('checks create: extra key denied', () => assertFails(setDoc(cref(alice()), chk({ extra: 1 }))));
    it('checks create: hash wrong length denied', () => assertFails(setDoc(cref(alice()), chk({ hash: 'abc' }))));
    it('checks create: inStock string denied', () => assertFails(setDoc(cref(alice()), chk({ inStock: 'yes' }))));

    it('checks update: owner denied (create-only)', () => assertFails(updateDoc(cref(alice(), 'c1'), { value: 11 })));
    it('checks update: other user denied', () => assertFails(updateDoc(cref(bob(), 'c1'), { value: 11 })));
    it('checks update: signed-out denied', () => assertFails(updateDoc(cref(out(), 'c1'), { value: 11 })));

    it('checks delete: owner allowed', () => assertSucceeds(deleteDoc(cref(alice(), 'c1'))));
    it('checks delete: other user denied', () => assertFails(deleteDoc(cref(bob(), 'c1'))));
    it('checks delete: signed-out denied', () => assertFails(deleteDoc(cref(out(), 'c1'))));
  });

  describe('unknown paths', () => {
    it('unknown top-level path denied for signed-in', () => assertFails(setDoc(doc(alice(), 'misc/x'), { a: 1 })));
    it('unknown top-level read denied for signed-in', () => assertFails(getDoc(doc(alice(), 'misc/x'))));
    it('unknown path under users denied', () => assertFails(setDoc(doc(alice(), 'users/alice/other/x'), { a: 1 })));
    it('users root doc denied', () => assertFails(setDoc(doc(alice(), 'users/alice'), { a: 1 })));
    it('unknown path denied for signed-out', () => assertFails(getDoc(doc(out(), 'misc/x'))));
  });
});
