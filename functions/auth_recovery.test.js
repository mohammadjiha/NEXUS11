const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const security = require('./auth_security');

// Execute the actual callable body with in-memory Auth/Firestore boundaries.
// No Firebase project, real accounts, credentials or SMS are touched.
function harness({owners = [{uid: 'victim', email: 'owner@example.com'}], mfa = false, factorPhone = '+962790000001', failUpdate = false} = {}) {
  const source = fs.readFileSync(require.resolve('./login_security'), 'utf8');
  const start = source.indexOf('exports.resetPasswordViaPhone =');
  const end = source.indexOf('// ─── syncMyAccountRecovery', start);
  const proofs = new Map();
  const changes = [];
  const revoked = [];
  const notices = [];
  let transactionTail = Promise.resolve();
  class HttpsError extends Error {
    constructor(code, message) { super(message); this.code = code; }
  }
  const db = {
    collection(name) {
      if (name === 'users') return {
        where: () => ({get: async () => ({docs: owners.map(o => ({id: o.uid, data: () => o}))})}),
        doc: () => ({update: async () => {}}),
      };
      if (name === 'usedRecoveryProofs') return {doc: key => key};
      throw Error(`Unexpected collection ${name}`);
    },
    runTransaction(fn) {
      const result = transactionTail.then(() => fn({
        get: async key => ({exists: proofs.has(key)}),
        create: (key, value) => { proofs.set(key, value); },
      }));
      transactionTail = result.catch(() => {});
      return result;
    },
  };
  const auth = {
    getUser: async () => ({multiFactor: {enrolledFactors: mfa ? [{factorId: 'phone', phoneNumber: factorPhone}] : []}}),
    updateUser: async (uid, data) => {
      if (failUpdate) throw new Error('Auth unavailable');
      changes.push({uid, ...data});
    },
    revokeRefreshTokens: async uid => revoked.push(uid),
  };
  const context = {
    exports: {}, require, console: {log() {}, warn() {}},
    functions: {runWith: () => ({https: {onCall: fn => fn}}), https: {HttpsError}, logger: {warn: () => {}}},
    getFirestore: () => db, admin: {auth: () => auth},
    FieldValue: {delete: () => null, serverTimestamp: () => 123},
    phoneKeyOf: phone => phone.replace(/\D/g, ''),
    _authUpdateError: e => e,
    MAIL_SECRETS: [],
    notifyAccount: async (uid, kind) => { notices.push({uid, kind}); return true; },
    ...security,
  };
  vm.runInNewContext(source.slice(start, end), context);
  return {call: context.exports.resetPasswordViaPhone, changes, revoked, proofs, notices};
}

const request = {newPassword: ' secure password '};
const caller = (extra = {}) => ({auth: {uid: 'phone-user', token: {
  phone_number: '+962790000001', auth_time: Math.floor(Date.now() / 1000),
  firebase: {sign_in_provider: 'phone'}, ...extra,
}}});

test('unauthenticated, linked-phone password and stale sessions cannot reset a password', async () => {
  const h = harness();
  for (const c of [{}, caller({firebase: {sign_in_provider: 'password'}}), caller({auth_time: 100})]) {
    await assert.rejects(h.call(request, c), e => ['unauthenticated', 'failed-precondition'].includes(e.code));
  }
  assert.equal(h.changes.length, 0);
});

test('shared numbers cannot reset either owner, even with a chosen UID', async () => {
  const h = harness({owners: [{uid: 'a'}, {uid: 'b'}]});
  const result = await h.call({...request, chosenUid: 'b'}, caller());
  assert.equal(result.needsSupport, true);
  assert.equal(result.candidates, undefined);
  assert.equal(result.email, undefined);
  assert.equal(h.changes.length, 0);
});

test('a caller-supplied UID cannot override the server-selected unique owner', async () => {
  const h = harness();
  assert.equal((await h.call({...request, chosenUid: 'other'}, caller())).success, true);
  assert.deepEqual(h.changes, [{uid: 'victim', password: ' secure password '}]);
  assert.deepEqual(h.revoked, ['victim']);
});

test('a consumed SMS session cannot be replayed or used concurrently', async () => {
  const h = harness();
  const c = caller();
  const results = await Promise.allSettled([h.call(request, c), h.call(request, c)]);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 1);
  assert.equal(h.changes.length, 1);
  await assert.rejects(h.call(request, c), e => e.code === 'failed-precondition');
});

test('MFA password recovery accepts the enrolled phone without changing factors or email', async () => {
  const h = harness({mfa: true});
  assert.equal((await h.call(request, caller())).success, true);
  assert.deepEqual(h.changes, [{uid: 'victim', password: ' secure password '}]);
  assert.deepEqual(h.revoked, ['victim']);
  assert.equal(h.proofs.size, 1);
});

test('MFA recovery rejects a profile phone that is not the enrolled factor', async () => {
  const h = harness({mfa: true, factorPhone: '+962790000002'});
  assert.equal((await h.call(request, caller())).needsSupport, true);
  assert.equal(h.changes.length, 0);
  assert.equal(h.proofs.size, 0);
});

test('weak passwords are refused before consuming the proof', async () => {
  const h = harness();
  await assert.rejects(h.call({newPassword: '1234567'}, caller()), e => e.code === 'invalid-argument');
  assert.equal(h.proofs.size, 0);
  assert.equal(h.changes.length, 0);
});

test('an upstream failure fails closed and needs a fresh SMS session', async () => {
  const h = harness({failUpdate: true});
  const c = caller();
  await assert.rejects(h.call(request, c), /Auth unavailable/);
  await assert.rejects(h.call(request, c), e => e.code === 'failed-precondition');
});

test('legacy login-report endpoints cannot lock a victim or clear an account counter', async () => {
  const source = fs.readFileSync(require.resolve('./login_security'), 'utf8');
  const start = source.indexOf('const legacyLoginStatus =');
  const end = source.indexOf('// ─── syncPhoneKey', start);
  const context = {
    exports: {}, functions: {runWith: () => ({https: {onCall: fn => fn}})},
    getFirestore: () => { throw Error('Client login reports must not access counters'); },
  };
  vm.runInNewContext(source.slice(start, end), context);
  for (const success of [true, false]) {
    for (let i = 0; i < 6; i++) {
      const result = await context.exports.recordLoginResult({email: 'victim@example.com', success});
      assert.equal(result.locked, false);
    }
  }
});

test('MFA finalization checks real enrollment before unlinking a primary phone', async () => {
  const source = fs.readFileSync(require.resolve('./login_security'), 'utf8');
  const start = source.indexOf('exports.finalizeNativeMfaEnrollment =');
  const end = source.indexOf('// Compatibility endpoints', start);
  const changes = [], revoked = [];
  let enrolled = false, emailVerified = true, linked = true;
  class HttpsError extends Error { constructor(code) { super(code); this.code = code; } }
  const context = {
    exports: {},
    functions: {runWith: () => ({https: {onCall: fn => fn}}), https: {HttpsError}, logger: {warn: () => {}}},
    getAuth: () => ({
      getUser: async uid => ({uid, emailVerified, multiFactor: {enrolledFactors: enrolled ? [{}] : []}, providerData: linked ? [{providerId: 'phone'}] : []}),
      updateUser: async (uid, data) => changes.push({uid, ...data}),
      revokeRefreshTokens: async uid => revoked.push(uid),
    }),
  };
  vm.runInNewContext(source.slice(start, end), context);
  const fn = context.exports.finalizeNativeMfaEnrollment;
  await assert.rejects(fn({}, {}), e => e.code === 'unauthenticated');
  // A missing factor cannot be reported as a completed enrollment.
  await assert.rejects(fn({}, caller()), e => e.code === 'failed-precondition');
  assert.equal(changes.length, 0);
  // An enrolled account whose email flag turned false later still finishes.
  enrolled = true; emailVerified = false;
  assert.equal((await fn({}, caller())).needsReauthentication, true);
  assert.equal(changes[0].uid, 'phone-user');
  assert.equal(changes[0].providersToUnlink[0], 'phone');
  assert.deepEqual(revoked, ['phone-user']);
  linked = false;
  assert.equal((await fn({}, caller())).needsReauthentication, true);
  const verified = caller();
  verified.auth.token.firebase.sign_in_second_factor = 'phone';
  assert.equal((await fn({}, verified)).needsReauthentication, false);
  assert.equal(revoked.length, 1, 'a completed enrollment must not revoke every future MFA login');
});
