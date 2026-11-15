const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');

// Runs email_login.js against in-memory Auth and Firestore. No Firebase
// project, real account or email is touched.
function load({ user }) {
  const docs = new Map();
  const updates = [];
  class HttpsError extends Error {
    constructor(code, message) { super(message); this.code = code; }
  }
  const ts = ms => ({ toMillis: () => ms });
  const mails = [];
  const fakes = {
    nodemailer: { createTransport: () => ({ sendMail: async (m) => { mails.push(m); } }) },
    'firebase-functions': {
      https: { HttpsError, onCall: fn => fn },
      runWith: () => ({ https: { onCall: fn => fn } }),
      pubsub: { schedule: () => ({ onRun: fn => fn }) },
      logger: { warn() {}, error() {} },
    },
    'firebase-admin/firestore': {
      FieldValue: { serverTimestamp: () => 'now' },
      Timestamp: { fromMillis: ts },
      getFirestore: () => ({
        collection: () => ({
          doc: id => ({
            get: async () => ({ data: () => docs.get(id) }),
            set: async v => { docs.set(id, v); },
            delete: async () => { docs.delete(id); },
          }),
        }),
      }),
    },
    'firebase-admin/auth': {
      getAuth: () => ({
        getUser: async () => ({ ...user }),
        updateUser: async (_uid, data) => { updates.push(data); Object.assign(user, data); },
        generateEmailVerificationLink: async (email) => `https://x.firebaseapp.com/__/auth/action?mode=verifyEmail&oobCode=C&e=${email}`,
      }),
    },
  };
  const original = Module._load;
  Module._load = function (request, ...rest) {
    return fakes[request] ?? original.call(this, request, ...rest);
  };
  try {
    delete require.cache[require.resolve('./email_login')];
    delete require.cache[require.resolve('./mailer')];
    return { fns: require('./email_login'), docs, updates, user, mails };
  } finally {
    Module._load = original;
  }
}

const ctx = (authTime = 100) => ({
  auth: { uid: 'u1', token: { auth_time: authTime, firebase: { sign_in_provider: 'password' } } },
});

test('an earlier verification does not count for a new sign-in', async () => {
  const { fns, user } = load({ user: { email: 'p@x.com', emailVerified: true } });
  await fns.beginEmailLoginCheck({}, ctx());
  assert.equal(user.emailVerified, false);
  assert.deepEqual(await fns.completeEmailLoginCheck({}, ctx()), { verified: false });
  user.emailVerified = true; // the link was opened
  assert.deepEqual(await fns.completeEmailLoginCheck({}, ctx()), { verified: true });
});

test('a check belongs to its own session', async () => {
  const { fns, user } = load({ user: { email: 'p@x.com', emailVerified: false } });
  await fns.beginEmailLoginCheck({}, ctx(100));
  user.emailVerified = true;
  await assert.rejects(fns.completeEmailLoginCheck({}, ctx(200)), { code: 'not-found' });
});

test('cancelling gives the earlier verification back', async () => {
  const { fns, user, docs } = load({ user: { email: 'p@x.com', emailVerified: true } });
  await fns.beginEmailLoginCheck({}, ctx());
  await fns.beginEmailLoginCheck({}, ctx()); // resend keeps what it took
  assert.equal(docs.get('u1').wasVerified, true);
  await fns.cancelEmailLoginCheck({}, ctx());
  assert.equal(user.emailVerified, true);
  assert.equal(docs.size, 0);
});

test('accounts on native MFA and other providers are refused', async () => {
  const mfa = load({ user: { email: 'p@x.com', emailVerified: true, multiFactor: { enrolledFactors: [{}] } } });
  await assert.rejects(mfa.fns.beginEmailLoginCheck({}, ctx()), { code: 'failed-precondition' });
  assert.equal(mfa.user.emailVerified, true);
  const google = load({ user: { email: 'p@x.com', emailVerified: true } });
  const c = ctx();
  c.auth.token.firebase.sign_in_provider = 'google.com';
  await assert.rejects(google.fns.beginEmailLoginCheck({}, c), { code: 'failed-precondition' });
});

test('sends the designed email when an SMTP account is configured', async () => {
  process.env.SMTP_USER = 'nexus@example.com';
  process.env.SMTP_PASS = 'app-password';
  try {
    const { fns, mails } = load({ user: { email: 'p@x.com', emailVerified: true } });
    const result = await fns.beginEmailLoginCheck({}, ctx());
    assert.deepEqual(result, { started: true, sent: true });
    assert.equal(mails.length, 1);
    assert.equal(mails[0].to, 'p@x.com');
    assert.match(mails[0].html, /oobCode=C/);
    assert.match(mails[0].html, /cid:nexus-logo/);
    assert.doesNotMatch(mails[0].html, /%LINK%|%EMAIL%/);
  } finally {
    delete process.env.SMTP_USER;
    delete process.env.SMTP_PASS;
  }
});

test('without an SMTP account the app sends Firebase\'s own email', async () => {
  const { fns, mails } = load({ user: { email: 'p@x.com', emailVerified: true } });
  assert.deepEqual(await fns.beginEmailLoginCheck({}, ctx()), { started: true, sent: false });
  assert.equal(mails.length, 0);
});
