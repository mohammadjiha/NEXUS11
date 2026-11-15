const test = require('node:test');
const assert = require('node:assert/strict');
const Module = require('node:module');

// Runs account_notice.js against in-memory Auth and Firestore. No Firebase
// project, real account or email is touched.
function load(user = { email: 'p@x.com' }) {
  const docs = new Map();
  const mails = [];
  class HttpsError extends Error {
    constructor(code, message) { super(message); this.code = code; }
  }
  const fakes = {
    nodemailer: { createTransport: () => ({ sendMail: async (m) => { mails.push(m); } }) },
    'firebase-functions': {
      https: { HttpsError },
      runWith: () => ({ https: { onCall: fn => fn } }),
      logger: { warn() {}, error() {} },
    },
    'firebase-admin/firestore': {
      FieldValue: { serverTimestamp: () => 'now' },
      getFirestore: () => ({
        collection: () => ({
          doc: id => ({
            get: async () => ({ data: () => docs.get(id) }),
            set: async (v, opts) => { docs.set(id, opts?.merge ? { ...docs.get(id), ...v } : v); },
          }),
        }),
      }),
    },
    'firebase-admin/auth': {
      getAuth: () => ({
        getUser: async () => ({ ...user }),
        generatePasswordResetLink: async () => 'https://x.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=R',
      }),
    },
  };
  const original = Module._load;
  Module._load = function (request, ...rest) {
    return fakes[request] ?? original.call(this, request, ...rest);
  };
  try {
    for (const m of ['./account_notice', './notices', './mailer']) {
      delete require.cache[require.resolve(m)];
    }
    return { fns: require('./account_notice'), docs, mails };
  } finally {
    Module._load = original;
  }
}

const ctx = { auth: { uid: 'u1', token: {} } };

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

test('sends the designed notice to the account\'s own email', withSmtp(async () => {
  const { fns, mails } = load();
  const result = await fns.sendAccountNotice({ kind: 'password_changed', device: '<b>Android</b>' }, ctx);
  assert.deepEqual(result, { sent: true });
  assert.equal(mails.length, 1);
  assert.equal(mails[0].to, 'p@x.com');
  assert.match(mails[0].subject, /كلمة المرور/);
  assert.match(mails[0].html, /cid:nexus-logo/);
  assert.match(mails[0].html, /oobCode=R/);
  assert.match(mails[0].html, /&lt;b&gt;Android/);
  assert.doesNotMatch(mails[0].html, /%[A-Z_]+%/);
}));

test('the sign-in notice has no password button', withSmtp(async () => {
  const { fns, mails } = load();
  await fns.sendAccountNotice({ kind: 'signed_in' }, ctx);
  assert.doesNotMatch(mails[0].html, /oobCode|<a /);
  assert.doesNotMatch(mails[0].html, /%[A-Z_]+%|<!--/);
  assert.match(mails[0].html, /من التطبيق/);
}));

test('one notice of a kind a minute', withSmtp(async () => {
  const { fns, mails } = load();
  await fns.sendAccountNotice({ kind: 'signed_in' }, ctx);
  assert.deepEqual(await fns.sendAccountNotice({ kind: 'signed_in' }, ctx), { sent: false });
  assert.deepEqual(await fns.sendAccountNotice({ kind: 'password_changed' }, ctx), { sent: true });
  assert.equal(mails.length, 2);
}));

test('refuses unknown kinds and signed-out callers', async () => {
  const { fns } = load();
  await assert.rejects(fns.sendAccountNotice({ kind: 'anything' }, ctx), { code: 'invalid-argument' });
  await assert.rejects(fns.sendAccountNotice({ kind: 'signed_in' }, {}), { code: 'unauthenticated' });
});

test('without an SMTP account nothing is sent', async () => {
  const { fns, mails } = load();
  assert.deepEqual(await fns.sendAccountNotice({ kind: 'signed_in' }, ctx), { sent: false });
  assert.equal(mails.length, 0);
});
