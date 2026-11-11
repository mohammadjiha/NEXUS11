const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const firestore = require('firebase-admin/firestore');

function harness({authError, failNotification = false} = {}) {
  const records = new Map([
    ['users/sa', {role: 'super_admin'}],
    ['trialRequests/r1', {uid: 'u1', status: 'pending', phone: '+962790000001', name: 'Trial Player', goal: 'fitness'}],
  ]);
  let lookups = 0;
  const ref = (key) => ({path: key, id: key.split('/').pop(),
    collection: (name) => ({doc: (id) => ref(`${key}/${name}/${id}`)}),
    get: async () => ({exists: records.has(key), data: () => records.get(key)}),
  });
  const db = {
    collection: (name) => ({doc: (id) => ref(`${name}/${id}`)}),
    runTransaction: async (fn) => {
      const writes = [];
      const out = await fn({
        get: (r) => r.get(),
        set: (r, value) => {
          if (failNotification && r.path.includes('/notifications/')) throw new Error('write unavailable');
          writes.push([r.path, value]);
        },
        update: (r, value) => writes.push([r.path, {...records.get(r.path), ...value}]),
      });
      for (const [key, value] of writes) records.set(key, value);
      return out;
    },
  };
  const exports = {};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, 'trial.js'), 'utf8'), {
    exports, console: {log() {}, warn() {}, error() {}},
    require: (name) => {
      if (name === 'firebase-admin/firestore') return {...firestore, getFirestore: () => db};
      if (name === 'firebase-admin') return {auth: () => ({getUser: async () => {
        lookups++;
        if (authError) throw authError;
        return {email: 'player@example.com', phoneNumber: '+962790000001', providerData: [{providerId: 'password'}]};
      }})};
      return require(name);
    },
  });
  return {records, call: () => exports.reviewTrialRequest.run(
    {requestId: 'r1', decision: 'approve', days: 14},
    {auth: {uid: 'sa', token: {superAdmin: true}}},
  ), get lookups() { return lookups; }};
}

test('approval commits profile, decision and notification together; retry is idempotent', async () => {
  const h = harness();
  assert.equal((await h.call()).status, 'approved');
  assert.equal(h.records.get('users/u1').email, 'player@example.com');
  assert.ok(h.records.has('users/u1/notifications/trial_approved_r1'));
  const profile = h.records.get('users/u1');
  await h.call();
  assert.equal(h.records.get('users/u1'), profile);
  assert.equal(h.lookups, 1);
});

test('notification write failure leaves approval and profile uncommitted', async () => {
  const h = harness({failNotification: true});
  await assert.rejects(h.call());
  assert.equal(h.records.get('trialRequests/r1').status, 'pending');
  assert.equal(h.records.has('users/u1'), false);
});

for (const code of ['auth/user-not-found', 'auth/internal-error']) {
  test(`${code} never creates an approved orphan profile`, async () => {
    const h = harness({authError: Object.assign(new Error(code), {code})});
    await assert.rejects(h.call());
    assert.equal(h.records.get('trialRequests/r1').status, 'pending');
    assert.equal(h.records.has('users/u1'), false);
  });
}

test('approval refuses incomplete, disabled and mismatched identities', () => {
  const {approvalEmail} = require('./trial_requests');
  const valid = {email: 'Player@example.com', phoneNumber: '+962790000001', providerData: [{providerId: 'password'}]};
  assert.equal(approvalEmail(valid, '+962790000001'), 'player@example.com');
  for (const invalid of [null, {...valid, disabled: true}, {...valid, providerData: []}, {...valid, email: ''}, {...valid, phoneNumber: '+962790000002'}]) {
    assert.throws(() => approvalEmail(invalid, '+962790000001'));
  }
});
