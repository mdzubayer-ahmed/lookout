const { assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');
const { doc, getDoc, getDocs, setDoc, updateDoc, deleteDoc, collection, collectionGroup, query, where, writeBatch } = require('firebase/firestore');
const { newEnv, ts, utcDay, dayOffset, target, condition, seedBoard, avoidMidnight, CODE, Timestamp } = require('./helpers');

const NEWCODE = 'N3W-4PQ';
const board = (over = {}) => ({ name: 'Winter books', ownerId: 'carol', joinCode: NEWCODE, createdAt: ts(), ...over });
const owner = (over = {}) => ({ uid: 'carol', name: 'Carol', nameKey: 'carol', role: 'owner', code: NEWCODE, joinedAt: ts(), ...over });
const joiner = (uid, name, over = {}) => ({ uid, name, nameKey: name.toLowerCase(), role: 'member', code: CODE, joinedAt: ts(), ...over });

describe('boards', () => {
  let env;
  before(async () => { env = await newEnv(); });
  after(async () => { await env.cleanup(); });
  beforeEach(async () => { await env.clearFirestore(); await seedBoard(env); });

  const as = (uid) => env.authenticatedContext(uid).firestore();
  const out = () => env.unauthenticatedContext().firestore();

  // Board creation batch by "carol" (nobody yet).
  function createBatch(db, { b = board(), code = NEWCODE, boardId = 'bn', jc = { boardId: 'bn' }, mem = owner(), nameKey = 'carol', skip = [] } = {}) {
    const batch = writeBatch(db);
    if (!skip.includes('board')) batch.set(doc(db, 'boards', boardId), b);
    if (!skip.includes('code')) batch.set(doc(db, 'joinCodes', code), jc);
    if (!skip.includes('member')) batch.set(doc(db, `boards/${boardId}/members/carol`), mem);
    if (!skip.includes('name')) batch.set(doc(db, `boards/${boardId}/names/${nameKey}`), { uid: 'carol' });
    return batch;
  }

  describe('boards get / list', () => {
    it('boards get: owner allowed', () => assertSucceeds(getDoc(doc(as('owner'), 'boards/b1'))));
    it('boards get: member allowed', () => assertSucceeds(getDoc(doc(as('mem'), 'boards/b1'))));
    it('boards get: other user denied', () => assertFails(getDoc(doc(as('stranger'), 'boards/b1'))));
    it('boards get: signed-out denied', () => assertFails(getDoc(doc(out(), 'boards/b1'))));
    it('boards list: owner denied', () => assertFails(getDocs(collection(as('owner'), 'boards'))));
    it('boards list: member denied', () => assertFails(getDocs(collection(as('mem'), 'boards'))));
    it('boards list: other user denied', () => assertFails(getDocs(collection(as('stranger'), 'boards'))));
    it('boards list: signed-out denied', () => assertFails(getDocs(collection(out(), 'boards'))));
  });

  describe('boards create (batch)', () => {
    it('boards create: full batch (board, joinCode, owner member, name) allowed', () =>
      assertSucceeds(createBatch(as('carol')).commit()));
    it('boards create: signed-out denied', () => assertFails(createBatch(out()).commit()));
    it('boards create: board alone fails', () => assertFails(createBatch(as('carol'), { skip: ['code', 'member', 'name'] }).commit()));
    it('boards create: board + joinCode without owner member fails', () =>
      assertFails(createBatch(as('carol'), { skip: ['member', 'name'] }).commit()));
    it('boards create: board + member without joinCode fails', () =>
      assertFails(createBatch(as('carol'), { skip: ['code'] }).commit()));
    it('boards create: joinCode alone fails', () =>
      assertFails(createBatch(as('carol'), { skip: ['board', 'member', 'name'] }).commit()));
    it('boards create: owner member alone fails', () =>
      assertFails(createBatch(as('carol'), { skip: ['board', 'code', 'name'] }).commit()));
    it('boards create: name doc alone fails', () =>
      assertFails(createBatch(as('carol'), { skip: ['board', 'code', 'member'] }).commit()));
    it('boards create: another ownerId denied', () =>
      assertFails(createBatch(as('carol'), { b: board({ ownerId: 'owner' }) }).commit()));
    it('boards create: joinCode doc points at another board denied', () =>
      assertFails(createBatch(as('carol'), { jc: { boardId: 'other-board' } }).commit()));
    it('boards create: joinCode doc id differs from board joinCode denied', () =>
      assertFails(createBatch(as('carol'), { code: 'ZZZ-222' }).commit()));
    it('boards create: bad joinCode format denied', () =>
      assertFails(createBatch(as('carol'), { b: board({ joinCode: 'abc-123' }), code: 'abc-123' }).commit()));
    it('boards create: joinCode with banned letter O denied', () =>
      assertFails(createBatch(as('carol'), { b: board({ joinCode: 'OOO-222' }), code: 'OOO-222' }).commit()));
    it('boards create: client createdAt denied', () =>
      assertFails(createBatch(as('carol'), { b: board({ createdAt: Timestamp.now() }) }).commit()));
    it('boards create: extra key denied', () =>
      assertFails(createBatch(as('carol'), { b: board({ extra: 1 }) }).commit()));
    it('boards create: member role member in creator batch denied', () =>
      assertFails(createBatch(as('carol'), { mem: owner({ role: 'member' }) }).commit()));
    it('boards create: owner member code mismatch denied', () =>
      assertFails(createBatch(as('carol'), { mem: owner({ code: CODE }) }).commit()));
    it('boards create: joinCode doc for an existing board denied (even the owner and the board own code)', () =>
      assertFails(setDoc(doc(as('owner'), 'joinCodes', 'C3C-333'), { boardId: 'b3' })));
    it('boards create: joinCode doc already used denied', () => {
      const b = createBatch(as('carol'), { b: board({ joinCode: CODE }), code: CODE });
      return assertFails(b.commit());
    });
    it('boards create: second owner record on existing board denied', () =>
      assertFails(setDoc(doc(as('carol'), 'boards/b1/members/carol'), owner({ code: CODE }))));
    describe('names and invisible characters', () => {
      const bad = {
        empty: '', 'leading space': ' Books', 'trailing space': 'Books ', 'double space': 'a  b',
        'zero-width space': 'a​b', 'control char': 'a\u0007b', newline: 'a\nb', 'hangul filler': 'ㅤ',
        'braille blank': '⠀', 'variation selector': 'a️b', 'CGJ': 'a͏b', 'bidi override': 'a‮b',
        'marks only': '́̂', 'over 240': 'x'.repeat(241),
      };
      for (const [k, v] of Object.entries(bad)) {
        it(`boards create: name ${k} denied`, () => assertFails(createBatch(as('carol'), { b: board({ name: v }) }).commit()));
      }
      it('boards create: name with accents and emoji allowed', () =>
        assertSucceeds(createBatch(as('carol'), { b: board({ name: 'Livres d’hiver café 📚' }) }).commit()));
    });
  });

  describe('boards update / delete', () => {
    it('boards update: owner denied', () => assertFails(updateDoc(doc(as('owner'), 'boards/b1'), { name: 'New' })));
    it('boards update: member denied', () => assertFails(updateDoc(doc(as('mem'), 'boards/b1'), { name: 'New' })));
    it('boards update: other user denied', () => assertFails(updateDoc(doc(as('stranger'), 'boards/b1'), { name: 'New' })));
    it('boards update: signed-out denied', () => assertFails(updateDoc(doc(out(), 'boards/b1'), { name: 'New' })));
    it('boards delete: owner denied', () => assertFails(deleteDoc(doc(as('owner'), 'boards/b1'))));
    it('boards delete: member denied', () => assertFails(deleteDoc(doc(as('mem'), 'boards/b1'))));
    it('boards delete: other user denied', () => assertFails(deleteDoc(doc(as('stranger'), 'boards/b1'))));
    it('boards delete: signed-out denied', () => assertFails(deleteDoc(doc(out(), 'boards/b1'))));
  });

  describe('members', () => {
    const mref = (db, uid) => doc(db, `boards/b1/members/${uid}`);
    function join(db, uid, name, { key = name.toLowerCase(), mem = joiner(uid, name, { nameKey: key }), skipName = false } = {}) {
      const b = writeBatch(db);
      b.set(mref(db, uid), mem);
      if (!skipName) b.set(doc(db, `boards/b1/names/${key}`), { uid });
      return b;
    }

    it('members get: owner allowed', () => assertSucceeds(getDoc(mref(as('owner'), 'mem'))));
    it('members get: member allowed', () => assertSucceeds(getDoc(mref(as('mem'), 'owner'))));
    it('members get: other user own record allowed (reads not a member)', () => assertSucceeds(getDoc(mref(as('stranger'), 'stranger'))));
    it('members get: other user someone else denied', () => assertFails(getDoc(mref(as('stranger'), 'mem'))));
    it('members get: signed-out denied', () => assertFails(getDoc(mref(out(), 'mem'))));
    it('members list: owner allowed', () => assertSucceeds(getDocs(collection(as('owner'), 'boards/b1/members'))));
    it('members list: member allowed', () => assertSucceeds(getDocs(collection(as('mem'), 'boards/b1/members'))));
    it('members list: other user denied', () => assertFails(getDocs(collection(as('stranger'), 'boards/b1/members'))));
    it('members list: signed-out denied', () => assertFails(getDocs(collection(out(), 'boards/b1/members'))));
    it('members collection-group list: uid == me allowed', () =>
      assertSucceeds(getDocs(query(collectionGroup(as('mem'), 'members'), where('uid', '==', 'mem')))));
    it('members collection-group list: uid == me by non-member allowed (empty)', () =>
      assertSucceeds(getDocs(query(collectionGroup(as('stranger'), 'members'), where('uid', '==', 'stranger')))));
    it('members collection-group list: someone else denied', () =>
      assertFails(getDocs(query(collectionGroup(as('stranger'), 'members'), where('uid', '==', 'mem')))));
    it('members collection-group list: unfiltered denied', () =>
      assertFails(getDocs(collectionGroup(as('mem'), 'members'))));
    it('members collection-group list: signed-out denied', () =>
      assertFails(getDocs(query(collectionGroup(out(), 'members'), where('uid', '==', 'mem')))));

    it('members create: join with valid code allowed', () => assertSucceeds(join(as('stranger'), 'stranger', 'Sam').commit()));
    it('members create: join with wrong code denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { code: 'ZZZ-222' }) }).commit()));
    it('members create: join with a stale joinCodes doc (not the board current joinCode) denied', async () => {
      await env.withSecurityRulesDisabled(async (c) => setDoc(doc(c.firestore(), 'joinCodes', 'OLD-222'), { boardId: 'b1' }));
      await assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { code: 'OLD-222', nameKey: 'sam' }) }).commit());
    });
    it('members create: join with another board code denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { code: 'B2B-222' }) }).commit()));
    it('members create: join with absent code denied', () => {
      const m = joiner('stranger', 'Sam'); delete m.code;
      return assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: m }).commit());
    });
    it('members create: forged role owner denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { role: 'owner' }) }).commit()));
    it('members create: record for another uid denied', () =>
      assertFails(setDoc(mref(as('stranger'), 'victim'), joiner('victim', 'Vic'))));
    it('members create: uid field mismatch denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('victim', 'Sam') }).commit()));
    it('members create: extra key denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { admin: true }) }).commit()));
    it('members create: client joinedAt denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { joinedAt: Timestamp.now() }) }).commit()));
    it('members create: signed-out denied', () => assertFails(setDoc(mref(out(), 'stranger'), joiner('stranger', 'Sam'))));
    it('members create: existing member re-create denied', () =>
      assertFails(setDoc(mref(as('mem'), 'mem'), joiner('mem', 'Max2'))));
    it('members create: owner re-create denied', () =>
      assertFails(setDoc(mref(as('owner'), 'owner'), joiner('owner', 'Olive2'))));
    it('members create: owner adding another uid denied', () =>
      assertFails(setDoc(mref(as('owner'), 'friend'), joiner('friend', 'Fay'))));
    it('members create: same case-folded name (name doc exists) denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'MAX', { key: 'max' }).commit()));
    for (const [k, v] of Object.entries({
      empty: '', 'zero-width': 'a​b', control: 'a\u0001', filler: 'ㅤ', 'marks only': '́',
      'trailing space': 'Sam ', 'double space': 'S  m', 'ideographic space only': '\u3000', 'nbsp only': '\u00A0', 'line separator': 'a\u2028b', 'leading nbsp': '\u00A0Sam', 'trailing ideographic space': 'Sam\u3000', 'double nbsp': 'a\u00A0\u00A0b', 'three combining marks': 'a\u0301\u0302\u0303', 'over 120': 'x'.repeat(121), 'variation selector': 'a️',
    })) {
      it(`members create: name ${k} denied`, () => assertFails(join(as('stranger'), 'stranger', v, { key: 'sam' }).commit()));
    }

    it('members create: join without a names doc denied (A2)', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { skipName: true }).commit()));
    it('members create: names doc owned by another uid denied', () => {
      const db = as('stranger'); const b = writeBatch(db);
      b.set(mref(db, 'stranger'), joiner('stranger', 'Sam'));
      b.set(doc(db, 'boards/b1/names/sam'), { uid: 'mem' });
      return assertFails(b.commit());
    });
    it('members create: nameKey missing denied', () => {
      const m = joiner('stranger', 'Sam'); delete m.nameKey;
      return assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: m }).commit());
    });
    it('members create: upper-case nameKey denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { key: 'SAM' }).commit()));
    it('members create: nameKey over 120 denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { key: 'x'.repeat(121) }).commit()));
    it('members create: squatting another name doc with an unrelated nameKey denied (A1)', () => {
      const db = as('stranger'); const b = writeBatch(db);
      b.set(mref(db, 'stranger'), joiner('stranger', 'Sam'));
      b.set(doc(db, 'boards/b1/names/sam'), { uid: 'stranger' });
      b.set(doc(db, 'boards/b1/names/alice'), { uid: 'stranger' });
      return assertFails(b.commit());
    });
    it('members create: nameKey pointing at a key not in the batch denied (A2)', () =>
      assertFails(join(as('stranger'), 'stranger', 'Sam', { mem: joiner('stranger', 'Sam', { nameKey: 'ghost' }) }).commit()));
    it('names create: squatting a key that is not my member nameKey denied (A1)', () =>
      assertFails(setDoc(doc(as('mem'), 'boards/b1/names/alice'), { uid: 'mem' })));
    it('names create: key different from the member nameKey denied in a join batch', () => {
      const db = as('stranger'); const b = writeBatch(db);
      b.set(mref(db, 'stranger'), joiner('stranger', 'Sam'));
      b.set(doc(db, 'boards/b1/names/other'), { uid: 'stranger' });
      return assertFails(b.commit());
    });
    it('names delete: owner removing a member together with the squat-free name doc allowed (A17)', () => {
      const db = as('owner'); const b = writeBatch(db);
      b.delete(mref(db, 'mem')); b.delete(doc(db, 'boards/b1/names/max'));
      return assertSucceeds(b.commit());
    });
    it('names delete: owner deleting the owner own name doc denied', () =>
      assertFails(deleteDoc(doc(as('owner'), 'boards/b1/names/olive'))));
    it('members create: unicode name allowed', () =>
      assertSucceeds(join(as('stranger'), 'stranger', 'José 😀', { key: 'jose 😀' }).commit()));

    it('members update: owner denied', () => assertFails(updateDoc(mref(as('owner'), 'mem'), { name: 'Hax' })));
    it('members update: member self name denied', () => assertFails(updateDoc(mref(as('mem'), 'mem'), { name: 'Hax' })));
    it('members update: member self role denied', () => assertFails(updateDoc(mref(as('mem'), 'mem'), { role: 'owner' })));
    it('members update: other user denied', () => assertFails(updateDoc(mref(as('stranger'), 'mem'), { name: 'Hax' })));
    it('members update: signed-out denied', () => assertFails(updateDoc(mref(out(), 'mem'), { name: 'Hax' })));

    function remove(db, uid, key) {
      const b = writeBatch(db);
      b.delete(mref(db, uid));
      b.delete(doc(db, `boards/b1/names/${key}`));
      return b;
    }
    it('members delete: leave without freeing the name doc denied', () => assertFails(deleteDoc(mref(as('mem'), 'mem'))));
    it('members delete: owner removal without freeing the name doc denied', () => assertFails(deleteDoc(mref(as('owner'), 'mem'))));
    it('names delete: stale name doc freed by the owner allowed', async () => {
      await env.withSecurityRulesDisabled(async (c) => deleteDoc(doc(c.firestore(), 'boards/b1/members/mem')));
      await assertSucceeds(deleteDoc(doc(as('owner'), 'boards/b1/names/max')));
    });
    it('names delete: stale name doc freed by its uid allowed', async () => {
      await env.withSecurityRulesDisabled(async (c) => deleteDoc(doc(c.firestore(), 'boards/b1/members/mem')));
      await assertSucceeds(deleteDoc(doc(as('mem'), 'boards/b1/names/max')));
    });
    it('names delete: after rejoining under a new name the owner can free the old name doc', async () => {
      await env.withSecurityRulesDisabled(async (c) => deleteDoc(doc(c.firestore(), 'boards/b1/members/mem')));
      await assertSucceeds(join(as('mem'), 'mem', 'Bob').commit());
      await assertSucceeds(deleteDoc(doc(as('owner'), 'boards/b1/names/max')));
    });
    it('members create: name "Max" with unrelated nameKey "max x" denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'Max', { key: 'max x' }).commit()));
    it('members create: ASCII name "Sam" with nameKey "sam" allowed', () =>
      assertSucceeds(join(as('stranger'), 'stranger', 'Sam', { key: 'sam' }).commit()));
    it('members create: nameKey containing a control char denied', () =>
      assertFails(join(as('stranger'), 'stranger', 'J\u00F3', { key: 'a\u0001b' }).commit()));
    it('members delete: owner removes a member allowed', () => assertSucceeds(remove(as('owner'), 'mem', 'max').commit()));
    it('members delete: member leaves allowed', () => assertSucceeds(remove(as('mem'), 'mem', 'max').commit()));
    it('members delete: owner deleting own record denied', () => assertFails(remove(as('owner'), 'owner', 'olive').commit()));
    it('members delete: member deleting the owner denied', () => assertFails(remove(as('mem'), 'owner', 'olive').commit()));
    it('members delete: member deleting another member denied', async () => {
      await env.withSecurityRulesDisabled(async (c) => {
        await setDoc(doc(c.firestore(), 'boards/b1/members/m2'), joiner('m2', 'Mia', { joinedAt: Timestamp.now() }));
      });
      await assertFails(deleteDoc(mref(as('mem'), 'm2')));
    });
    it('members delete: other user denied', () => assertFails(deleteDoc(mref(as('stranger'), 'mem'))));
    it('members delete: owner of another board denied', () => assertFails(deleteDoc(mref(as('other'), 'mem'))));
    it('members delete: signed-out denied', () => assertFails(deleteDoc(mref(out(), 'mem'))));
  });

  describe('names (reservation docs)', () => {
    it('names create: with own member doc in the batch allowed (join)', () => {
      const db = as('stranger'); const b = writeBatch(db);
      b.set(doc(db, 'boards/b1/members/stranger'), joiner('stranger', 'Sam'));
      b.set(doc(db, 'boards/b1/names/sam'), { uid: 'stranger' });
      return assertSucceeds(b.commit());
    });
    it('names create: without member doc denied', () => assertFails(setDoc(doc(as('stranger'), 'boards/b1/names/sam'), { uid: 'stranger' })));
    it('names create: uid of someone else denied', () => {
      const db = as('stranger'); const b = writeBatch(db);
      b.set(doc(db, 'boards/b1/members/stranger'), joiner('stranger', 'Sam'));
      b.set(doc(db, 'boards/b1/names/sam'), { uid: 'mem' });
      return assertFails(b.commit());
    });
    it('names create: upper-case key denied', () => {
      const db = as('stranger'); const b = writeBatch(db);
      b.set(doc(db, 'boards/b1/members/stranger'), joiner('stranger', 'Sam'));
      b.set(doc(db, 'boards/b1/names/SAM'), { uid: 'stranger' });
      return assertFails(b.commit());
    });
    it('names create: existing key denied (create-only)', () => assertFails(setDoc(doc(as('mem'), 'boards/b1/names/max'), { uid: 'mem' })));
    it('names update: denied', () => assertFails(updateDoc(doc(as('mem'), 'boards/b1/names/max'), { uid: 'owner' })));
    it('names delete: without removing the member denied', () => assertFails(deleteDoc(doc(as('mem'), 'boards/b1/names/max'))));
    it('names delete: other user denied', () => assertFails(deleteDoc(doc(as('stranger'), 'boards/b1/names/max'))));
    it('names get/list: denied for members (not readable)', () => assertFails(getDocs(collection(as('mem'), 'boards/b1/names'))));
    it('names create: signed-out denied', () => assertFails(setDoc(doc(out(), 'boards/b1/names/sam'), { uid: 'x' })));
  });

  describe('joinCodes', () => {
    it('joinCodes get: owner allowed', () => assertSucceeds(getDoc(doc(as('owner'), 'joinCodes', CODE))));
    it('joinCodes get: member allowed', () => assertSucceeds(getDoc(doc(as('mem'), 'joinCodes', CODE))));
    it('joinCodes get: other user (one code by id) allowed', () => assertSucceeds(getDoc(doc(as('stranger'), 'joinCodes', CODE))));
    it('joinCodes get: signed-out denied', () => assertFails(getDoc(doc(out(), 'joinCodes', CODE))));
    it('joinCodes list: owner denied', () => assertFails(getDocs(collection(as('owner'), 'joinCodes'))));
    it('joinCodes list: member denied', () => assertFails(getDocs(collection(as('mem'), 'joinCodes'))));
    it('joinCodes list: other user denied', () => assertFails(getDocs(collection(as('stranger'), 'joinCodes'))));
    it('joinCodes list: filtered query denied', () =>
      assertFails(getDocs(query(collection(as('stranger'), 'joinCodes'), where('boardId', '==', 'b1')))));
    it('joinCodes list: signed-out denied', () => assertFails(getDocs(collection(out(), 'joinCodes'))));
    it('joinCodes create: existing board denied for its owner though ownerId and joinCode match', () =>
      assertFails(setDoc(doc(as('owner'), 'joinCodes', 'C3C-333'), { boardId: 'b3' })));
    it('joinCodes create: member denied', () => assertFails(setDoc(doc(as('mem'), 'joinCodes', 'Q2Q-333'), { boardId: 'b1' })));
    it('joinCodes create: other user alone denied', () => assertFails(setDoc(doc(as('stranger'), 'joinCodes', 'Q2Q-333'), { boardId: 'nope' })));
    it('joinCodes create: signed-out denied', () => assertFails(setDoc(doc(out(), 'joinCodes', 'Q2Q-333'), { boardId: 'bn' })));
    it('joinCodes update: owner denied', () => assertFails(updateDoc(doc(as('owner'), 'joinCodes', CODE), { boardId: 'b2' })));
    it('joinCodes update: other user (hijack) denied', () => assertFails(updateDoc(doc(as('other'), 'joinCodes', CODE), { boardId: 'b2' })));
    it('joinCodes delete: owner denied', () => assertFails(deleteDoc(doc(as('owner'), 'joinCodes', CODE))));
    it('joinCodes delete: member denied', () => assertFails(deleteDoc(doc(as('mem'), 'joinCodes', CODE))));
    it('joinCodes delete: signed-out denied', () => assertFails(deleteDoc(doc(out(), 'joinCodes', CODE))));
  });

  describe('targets', () => {
    const tref = (db, id = 't1') => doc(db, `boards/b1/targets/${id}`);
    it('targets get: owner allowed', () => assertSucceeds(getDoc(tref(as('owner')))));
    it('targets get: member allowed', () => assertSucceeds(getDoc(tref(as('mem')))));
    it('targets get: other user denied', () => assertFails(getDoc(tref(as('stranger')))));
    it('targets get: signed-out denied', () => assertFails(getDoc(tref(out()))));
    it('targets list: owner allowed', () => assertSucceeds(getDocs(collection(as('owner'), 'boards/b1/targets'))));
    it('targets list: member allowed', () => assertSucceeds(getDocs(collection(as('mem'), 'boards/b1/targets'))));
    it('targets list: other user denied', () => assertFails(getDocs(collection(as('stranger'), 'boards/b1/targets'))));
    it('targets list: signed-out denied', () => assertFails(getDocs(collection(out(), 'boards/b1/targets'))));

    it('targets create: owner valid allowed', () => assertSucceeds(setDoc(tref(as('owner'), 't2'), target())));
    it('targets create: member denied', () => assertFails(setDoc(tref(as('mem'), 't2'), target())));
    it('targets create: other user denied', () => assertFails(setDoc(tref(as('stranger'), 't2'), target())));
    it('targets create: owner of another board denied', () => assertFails(setDoc(tref(as('other'), 't2'), target())));
    it('targets create: signed-out denied', () => assertFails(setDoc(tref(out(), 't2'), target())));
    it('targets create: type page denied', () => assertFails(setDoc(tref(as('owner'), 't2'), target({ type: 'page' }))));
    it('targets create: http link denied', () => assertFails(setDoc(tref(as('owner'), 't2'), target({ sourceUrl: 'http://x.io' }))));
    it('targets create: client createdAt denied', () => assertFails(setDoc(tref(as('owner'), 't2'), target({ createdAt: Timestamp.now() }))));
    it('targets create: extra key denied', () => assertFails(setDoc(tref(as('owner'), 't2'), target({ x: 1 }))));
    it('targets create: threshold 0 denied', () =>
      assertFails(setDoc(tref(as('owner'), 't2'), target({ condition: condition({ threshold: 0 }) }))));
    it('targets create: bad sourceKind denied', () => assertFails(setDoc(tref(as('owner'), 't2'), target({ sourceKind: 'x' }))));
    for (const [k, v] of Object.entries({
      empty: '', 'zero-width': 'a​b', control: 'a\u0000', filler: 'ㅤ', 'marks only': '́́',
      'trailing space': 'Book ', 'double space': 'a  b', 'ideographic space only': '\u3000', 'nbsp only': '\u00A0', 'line separator': 'a\u2028b', 'three combining marks': 'a\u0301\u0302\u0303', 'over 320': 'x'.repeat(321),
    })) {
      it(`targets create: title ${k} denied`, () => assertFails(setDoc(tref(as('owner'), 't2'), target({ title: v }))));
    }
    it('targets create: type price with onSale denied', () =>
      assertFails(setDoc(tref(as('owner'), 't2'), target({ condition: condition({ kind: 'onSale' }) }))));
    it('targets create: type price with pageChange denied', () =>
      assertFails(setDoc(tref(as('owner'), 't2'), target({ condition: condition({ kind: 'pageChange' }) }))));
    it('targets create: type stock with backInStock allowed', () =>
      assertSucceeds(setDoc(tref(as('owner'), 't2'), target({ type: 'stock', condition: condition({ kind: 'backInStock', threshold: null }) }))));
    it('targets create: type stock with goodDeal denied', () =>
      assertFails(setDoc(tref(as('owner'), 't2'), target({ type: 'stock', condition: condition({ kind: 'goodDeal' }) }))));
    it('targets create: type tickets with onSale allowed', () =>
      assertSucceeds(setDoc(tref(as('owner'), 't2'), target({ type: 'tickets', condition: condition({ kind: 'onSale' }) }))));
    it('targets update: owner denied', () => assertFails(updateDoc(tref(as('owner')), { title: 'New' })));
    it('targets update: member denied', () => assertFails(updateDoc(tref(as('mem')), { title: 'New' })));
    it('targets update: signed-out denied', () => assertFails(updateDoc(tref(out()), { title: 'New' })));
    it('targets delete: owner allowed', () => assertSucceeds(deleteDoc(tref(as('owner')))));
    it('targets delete: member denied', () => assertFails(deleteDoc(tref(as('mem')))));
    it('targets delete: other user denied', () => assertFails(deleteDoc(tref(as('stranger')))));
    it('targets delete: signed-out denied', () => assertFails(deleteDoc(tref(out()))));
  });

  describe('board checks', () => {
    const cref = (db, id, bid = 'b1') => doc(db, `boards/${bid}/targets/t1/checks/${id}`);
    const chk = (over = {}) => ({ value: 19.99, inStock: true, checkedAt: ts(), ...over });
    const today = (uid) => `${uid}_${utcDay()}`;

    beforeEach(async () => {
      await avoidMidnight();
      await env.withSecurityRulesDisabled(async (c) => {
        await setDoc(cref(c.firestore(), `mem_${dayOffset(-1)}`), chk({ checkedAt: Timestamp.now() }));
      });
    });

    it('checks get: owner allowed', () => assertSucceeds(getDoc(cref(as('owner'), `mem_${dayOffset(-1)}`))));
    it('checks get: member allowed', () => assertSucceeds(getDoc(cref(as('mem'), `mem_${dayOffset(-1)}`))));
    it('checks get: non-member guessing an id denied', () => assertFails(getDoc(cref(as('stranger'), `mem_${dayOffset(-1)}`))));
    it('checks get: signed-out denied', () => assertFails(getDoc(cref(out(), `mem_${dayOffset(-1)}`))));
    it('checks list: owner allowed', () => assertSucceeds(getDocs(collection(as('owner'), 'boards/b1/targets/t1/checks'))));
    it('checks list: member allowed', () => assertSucceeds(getDocs(collection(as('mem'), 'boards/b1/targets/t1/checks'))));
    it('checks list: other user denied', () => assertFails(getDocs(collection(as('stranger'), 'boards/b1/targets/t1/checks'))));
    it('checks list: signed-out denied', () => assertFails(getDocs(collection(out(), 'boards/b1/targets/t1/checks'))));

    it('checks create: member today allowed', () => assertSucceeds(setDoc(cref(as('mem'), today('mem')), chk())));
    it('checks create: owner (has member record) allowed', () => assertSucceeds(setDoc(cref(as('owner'), today('owner')), chk())));
    it('checks create: null value with inStock false allowed', () =>
      assertSucceeds(setDoc(cref(as('mem'), today('mem')), chk({ value: null, inStock: false }))));
    it('checks create: other user (non-member) denied', () => assertFails(setDoc(cref(as('stranger'), today('stranger')), chk())));
    it('checks create: removed member denied', async () => {
      await env.withSecurityRulesDisabled(async (c) => deleteDoc(doc(c.firestore(), 'boards/b1/members/mem')));
      await assertFails(setDoc(cref(as('mem'), today('mem')), chk()));
    });
    it('checks create: signed-out denied', () => assertFails(setDoc(cref(out(), today('mem')), chk())));
    it('checks create: id with another uid denied', () => assertFails(setDoc(cref(as('mem'), today('owner')), chk())));
    it('checks create: id two days back (backdated) denied', () => assertFails(setDoc(cref(as('mem'), `mem_${dayOffset(-2)}`), chk())));
    it('checks create: tomorrow id denied', () => assertFails(setDoc(cref(as('mem'), `mem_${dayOffset(1)}`), chk())));
    it('checks create: id without date denied', () => assertFails(setDoc(cref(as('mem'), 'mem'), chk())));
    it('checks create: id with unpadded date denied', () => assertFails(setDoc(cref(as('mem'), 'mem_2026-1-5'), chk())));
    it('checks create: auto id denied', () => assertFails(setDoc(cref(as('mem'), 'abc123'), chk())));
    it('checks create: client checkedAt denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ checkedAt: Timestamp.now() }))));
    it('checks create: backdated checkedAt denied', () =>
      assertFails(setDoc(cref(as('mem'), today('mem')), chk({ checkedAt: Timestamp.fromMillis(1000) }))));
    it('checks create: value 0 denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: 0 }))));
    it('checks create: value 100000 denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: 100000 }))));
    it('checks create: value 99999.99 allowed', () => assertSucceeds(setDoc(cref(as('mem'), today('mem')), chk({ value: 99999.99 }))));
    it('checks create: value 0.01 allowed', () => assertSucceeds(setDoc(cref(as('mem'), today('mem')), chk({ value: 0.01 }))));
    it('checks create: value negative denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: -5 }))));
    it('checks create: value NaN denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: NaN }))));
    it('checks create: value Infinity denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: Infinity }))));
    it('checks create: value string denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: '19.99' }))));
    it('checks create: null value while on sale denied', () =>
      assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: null, inStock: true }))));
    it('checks create: inStock not bool denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ inStock: 'yes' }))));
    it('checks create: extra key denied', () => assertFails(setDoc(cref(as('mem'), today('mem')), chk({ uid: 'mem' }))));
    it('checks create: missing key denied', () => {
      const c = chk(); delete c.inStock;
      return assertFails(setDoc(cref(as('mem'), today('mem')), c));
    });
    it('checks create: second check the same day denied', async () => {
      await assertSucceeds(setDoc(cref(as('mem'), today('mem')), chk()));
      await assertFails(setDoc(cref(as('mem'), today('mem')), chk({ value: 5 })));
    });
    it('checks create: missing target denied', () =>
      assertFails(setDoc(doc(as('mem'), `boards/b1/targets/ghost/checks/${today('mem')}`), chk())));
    it('checks create: member of b1 under another board target denied', () =>
      assertFails(setDoc(cref(as('mem'), today('mem'), 'b2'), chk())));

    it('checks update: member denied', () => assertFails(updateDoc(cref(as('mem'), `mem_${dayOffset(-1)}`), { value: 1 })));
    it('checks update: owner denied', () => assertFails(updateDoc(cref(as('owner'), `mem_${dayOffset(-1)}`), { value: 1 })));
    it('checks update: other user denied', () => assertFails(updateDoc(cref(as('stranger'), `mem_${dayOffset(-1)}`), { value: 1 })));
    it('checks update: signed-out denied', () => assertFails(updateDoc(cref(out(), `mem_${dayOffset(-1)}`), { value: 1 })));
    it('checks delete: owner allowed', () => assertSucceeds(deleteDoc(cref(as('owner'), `mem_${dayOffset(-1)}`))));
    it('checks delete: member (own check) denied', () => assertFails(deleteDoc(cref(as('mem'), `mem_${dayOffset(-1)}`))));
    it('checks delete: other user denied', () => assertFails(deleteDoc(cref(as('stranger'), `mem_${dayOffset(-1)}`))));
    it('checks delete: owner of another board denied', () => assertFails(deleteDoc(cref(as('other'), `mem_${dayOffset(-1)}`))));
    it('checks delete: signed-out denied', () => assertFails(deleteDoc(cref(out(), `mem_${dayOffset(-1)}`))));
  });

  describe('unknown paths', () => {
    it('unknown sub-collection under boards denied (owner)', () => assertFails(setDoc(doc(as('owner'), 'boards/b1/secrets/x'), { a: 1 })));
    it('unknown sub-collection read denied (member)', () => assertFails(getDoc(doc(as('mem'), 'boards/b1/secrets/x'))));
    it('unknown path under targets denied', () => assertFails(setDoc(doc(as('owner'), 'boards/b1/targets/t1/notes/x'), { a: 1 })));
  });
});
