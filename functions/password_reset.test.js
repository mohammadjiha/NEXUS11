const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');

// Runs password_reset.js against in-memory Auth and Firestore. No Firebase
// project, real account or email is touched.
function load(users = { 'p@x.com': { uid: 'u1', email: 'p@x.com' } }) {
  const docs = new Map();
  const mails = [];
  const links = [];
  class HttpsError extends Error {
    constructor(code, message) { super(message); this.code = code; }
  }
  const ref = (key) => ({ key });
  const db = {
    collection: (name) => ({ doc: (id) => ref(`${name}/${id}`) }),
    runTransaction: async (fn) => fn({
      get: async (r) => ({ exists: docs.has(r.key), data: () => docs.get(r.key) }),
      set: (r, v) => { docs.set(r.key, v); },
    }),
  };
  const fakes = {
    nodemailer: { createTransport: () => ({ sendMail: async (m) => { mails.push(m); } }) },
    'firebase-functions': {
      https: { HttpsError },
      runWith: () => ({ https: { onCall: fn => fn } }),
      logger: { warn() {}, error() {} },
    },
    'firebase-admin/firestore': {
      FieldValue: { serverTimestamp: () => 'now', delete: () => undefined },
      Timestamp: { fromMillis: (ms) => ({ ms }) },
      getFirestore: () => db,
    },
    'firebase-admin/auth': {
      getAuth: () => ({
        getUserByEmail: async (email) => {
          if (!users[email]) { const e = new Error('none'); e.code = 'auth/user-not-found'; throw e; }
          return users[email];
        },
        generatePasswordResetLink: async (email) => {
          links.push(email);
          return 'https://x.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=R';
        },
      }),
    },
  };
  const original = Module._load;
  Module._load = function (request, ...rest) {
    return fakes[request] ?? original.call(this, request, ...rest);
  };
  try {
    for (const m of ['./password_reset', './notices', './mailer']) {
      delete require.cache[require.resolve(m)];
    }
    return { fns: require('./password_reset'), docs, mails, links };
  } finally {
    Module._load = original;
  }
}

function withSmtp(fn) {
  return async () => {
    process.env.SMTP_USER = 'nexus@example.com';
    process.env.SMTP_PASS = 'app-password';
    try { await fn(); } finally {
      delete process.env.SMTP_USER;
      delete process.env.SMTP_PASS;
    }
  };
}

const ctx = (ip = '203.0.113.7') => ({ rawRequest: { headers: { 'x-forwarded-for': ip } } });

test('sends the designed reset email with Firebase\'s reset link', withSmtp(async () => {
  const { fns, mails, links } = load();
  assert.deepEqual(await fns.requestPasswordResetEmail({ email: '  P@X.com ' }, ctx()), { status: 'sent' });
  assert.deepEqual(links, ['p@x.com']);
  assert.equal(mails.length, 1);
  assert.equal(mails[0].to, 'p@x.com');
  assert.match(mails[0].html, /oobCode=R/);
  assert.match(mails[0].html, /cid:nexus-logo/);
  assert.doesNotMatch(mails[0].html, /%[A-Z_]+%/);
}));

test('an unknown address gets the same answer and no email', withSmtp(async () => {
  const { fns, mails } = load();
  assert.deepEqual(await fns.requestPasswordResetEmail({ email: 'nobody@x.com' }, ctx()), { status: 'sent' });
  assert.equal(mails.length, 0);
}));

test('made-up player addresses are sent to the SMS path', withSmtp(async () => {
  const { fns, mails } = load({ 'ahmad.ali.x7k2pq@gmail.com': { uid: 'u2', email: 'ahmad.ali.x7k2pq@gmail.com' } });
  assert.deepEqual(await fns.requestPasswordResetEmail({ email: 'ahmad.ali.x7k2pq@gmail.com' }, ctx()), { status: 'use_phone' });
  assert.equal(mails.length, 0);
}));

test('disabled accounts get no email', withSmtp(async () => {
  const { fns, mails } = load({ 'p@x.com': { uid: 'u1', email: 'p@x.com', disabled: true } });
  assert.deepEqual(await fns.requestPasswordResetEmail({ email: 'p@x.com' }, ctx()), { status: 'sent' });
  assert.equal(mails.length, 0);
}));

test('without an SMTP account the app falls back to Firebase\'s email, for any address', async () => {
  const { fns } = load();
  assert.deepEqual(await fns.requestPasswordResetEmail({ email: 'p@x.com' }, ctx()), { status: 'fallback' });
  assert.deepEqual(await fns.requestPasswordResetEmail({ email: 'nobody@x.com' }, ctx()), { status: 'fallback' });
});

test('one email a minute and five an hour per address', withSmtp(async () => {
  const { fns, docs, mails } = load();
  assert.equal((await fns.requestPasswordResetEmail({ email: 'p@x.com' }, ctx())).status, 'sent');
  assert.equal((await fns.requestPasswordResetEmail({ email: 'p@x.com' }, ctx())).status, 'too_many');
  // Pretend the earlier sends were spread over the last hour.
  const key = [...docs.keys()].find((k) => k.startsWith('usedRecoveryProofs/pwreset_') && !k.includes('_ip_'));
  const now = Date.now();
  docs.set(key, { sentAt: [now - 50e5 / 2, now - 40 * 60e3, now - 30 * 60e3, now - 20 * 60e3, now - 10 * 60e3] });
  assert.equal((await fns.requestPasswordResetEmail({ email: 'p@x.com' }, ctx())).status, 'too_many');
  docs.set(key, { sentAt: [now - 2 * 60 * 60e3] });
  assert.equal((await fns.requestPasswordResetEmail({ email: 'p@x.com' }, ctx())).status, 'sent');
  assert.equal(mails.length, 2);
}));

test('rejects what is not an email', async () => {
  const { fns } = load();
  await assert.rejects(fns.requestPasswordResetEmail({ email: 'nope' }, ctx()), { code: 'invalid-argument' });
  await assert.rejects(fns.requestPasswordResetEmail({}, ctx()), { code: 'invalid-argument' });
});
