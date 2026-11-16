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
      FieldValue: { serverTimestamp: () => 'now', delete: () => undefined },
      getFirestore: () => ({
        collection: function coll(name) {
          const doc = id => {
            const key = `${name}/${id}`;
            return {
              get: async () => ({ data: () => docs.get(key) }),
              set: async (v, opts) => { docs.set(key, opts?.merge ? { ...docs.get(key), ...v } : v); },
              delete: async () => { docs.delete(key); },
              collection: sub => coll(`${key}/${sub}`),
            };
          };
          return { doc };
        },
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
    return { fns: require('./account_notice'), notices: require('./notices'), docs, mails };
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

test('the sign-in notice carries the reset button', withSmtp(async () => {
  const { fns, mails } = load();
  await fns.sendAccountNotice({ kind: 'signed_in' }, ctx);
  assert.match(mails[0].html, /oobCode=R/);
  assert.doesNotMatch(mails[0].html, /%[A-Z_]+%|<!--/);
}));

test('a password set by staff names who set it, without a button', withSmtp(async () => {
  const { notices, mails } = load();
  assert.equal(await notices.notifyAccount('u1', 'password_set_by_staff', { byRole: 'coach' }), true);
  assert.match(mails[0].html, /المدرب تبعك/);
  assert.match(mails[0].html, /Your coach/);
  assert.doesNotMatch(mails[0].html, /oobCode|<a |%[A-Z_]+%|<!--/);
}));

test('the app cannot ask for the staff notice', async () => {
  const { fns } = load();
  await assert.rejects(fns.sendAccountNotice({ kind: 'password_set_by_staff' }, ctx), { code: 'invalid-argument' });
});

test('made-up player addresses get no notice', withSmtp(async () => {
  const { notices, mails } = load({ email: 'ahmad.ali.x7k2pq@gmail.com' });
  assert.equal(await notices.notifyAccount('u1', 'password_changed'), false);
  assert.equal(mails.length, 0);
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

test('the sign-in notice lists the full details', withSmtp(async () => {
  const { fns, mails } = load({ email: 'p@x.com', displayName: 'Sara K' });
  const c = { ...ctx, rawRequest: { headers: {
    'x-forwarded-for': '203.0.113.7, 10.0.0.1',
    'x-appengine-city': 'amman', 'x-appengine-country': 'JO',
  } } };
  await fns.sendAccountNotice({ kind: 'signed_in', method: 'password_sms', device: 'Pixel 8 · Android' }, c);
  const html = mails[0].html;
  assert.match(html, /Sara K/);
  assert.match(html, /رمز SMS/);
  assert.match(html, /203\.0\.113\.7/);
  assert.match(html, /amman, JO/);
  assert.match(html, /Pixel 8/);
  assert.match(mails[0].text, /الجهاز: Pixel 8/);
}));

test('unknown details leave their rows out', withSmtp(async () => {
  const { fns, mails } = load();
  await fns.sendAccountNotice({ kind: 'signed_in' }, ctx);
  assert.doesNotMatch(mails[0].html, /طريقة الدخول|عنوان IP|الموقع التقريبي|👤/);
}));

test('a staff-set password older than the last password change is cleared', async () => {
  const { notices, docs } = load();
  const setAt = Date.parse('2026-11-15T20:00:00Z');
  docs.set('users/u1/credentials/current', { password: 'old', setAt: { toMillis: () => setAt } });
  docs.set('users/u1', { temporaryPasswordSet: true });
  // Still current: changed before (or as) staff set it.
  assert.equal(await notices.dropStaleStoredPassword('u1', { tokensValidAfterTime: 'Sat, 15 Nov 2026 20:00:02 GMT' }), false);
  assert.ok(docs.has('users/u1/credentials/current'));
  // Changed later by the user.
  assert.equal(await notices.dropStaleStoredPassword('u1', { tokensValidAfterTime: 'Sat, 15 Nov 2026 21:00:00 GMT' }), true);
  assert.ok(!docs.has('users/u1/credentials/current'));
  assert.equal(docs.get('users/u1').temporaryPasswordSet, false);
});

const ts = (iso) => ({ toMillis: () => Date.parse(iso) });

test('a temporary-password flag with no stored copy clears after a later password change', async () => {
  const { notices, docs } = load();
  docs.set('users/u1', { temporaryPasswordSet: true });
  const created = { creationTime: 'Sat, 15 Nov 2026 20:00:00 GMT' };
  // Never changed: valid since the account was made.
  assert.equal(await notices.dropStaleStoredPassword('u1', { metadata: created, tokensValidAfterTime: 'Sat, 15 Nov 2026 20:00:01 GMT' }), false);
  assert.equal(docs.get('users/u1').temporaryPasswordSet, true);
  // Reset by the emailed link an hour later.
  assert.equal(await notices.dropStaleStoredPassword('u1', { metadata: created, tokensValidAfterTime: 'Sat, 15 Nov 2026 21:00:00 GMT' }), true);
  assert.equal(docs.get('users/u1').temporaryPasswordSet, false);
});

test('a forced sign-out or a staff edit is not taken for a password change', async () => {
  const { notices, docs } = load();
  const user = { metadata: { creationTime: 'Sat, 15 Nov 2026 20:00:00 GMT' }, tokensValidAfterTime: 'Sat, 15 Nov 2026 21:00:00 GMT' };
  docs.set('users/u1', { temporaryPasswordSet: true, forceSignOutAt: ts('2026-11-15T21:00:01Z') });
  assert.equal(await notices.dropStaleStoredPassword('u1', user), false);
  docs.set('users/u1', { temporaryPasswordSet: true, lastEditedAt: ts('2026-11-15T20:59:58Z') });
  assert.equal(await notices.dropStaleStoredPassword('u1', user), false);
  const setAt = Date.parse('2026-11-15T20:00:00Z');
  docs.set('users/u1/credentials/current', { password: 'old', setAt: { toMillis: () => setAt } });
  docs.set('users/u1', { temporaryPasswordSet: true, forceSignOutAt: ts('2026-11-15T21:00:01Z') });
  assert.equal(await notices.dropStaleStoredPassword('u1', user), false);
  assert.ok(docs.has('users/u1/credentials/current'));
});

test('no flag and no stored copy: nothing to do', async () => {
  const { notices, docs } = load();
  docs.set('users/u1', { temporaryPasswordSet: false });
  assert.equal(await notices.dropStaleStoredPassword('u1', { metadata: { creationTime: 'Sat, 15 Nov 2026 20:00:00 GMT' }, tokensValidAfterTime: 'Sat, 15 Nov 2026 21:00:00 GMT' }), false);
});

test('syncMyPasswordState clears the stale copies for the caller only', async () => {
  const { fns, docs } = load({ email: 'p@x.com', tokensValidAfterTime: 'Sat, 15 Nov 2026 21:00:00 GMT' });
  const setAt = Date.parse('2026-11-15T20:00:00Z');
  docs.set('users/u1/credentials/current', { password: 'old', setAt: { toMillis: () => setAt } });
  docs.set('users/u1', { temporaryPasswordSet: true });
  assert.deepEqual(await fns.syncMyPasswordState({}, ctx), { cleared: true });
  assert.ok(!docs.has('users/u1/credentials/current'));
  assert.deepEqual(await fns.syncMyPasswordState({}, ctx), { cleared: false });
  await assert.rejects(fns.syncMyPasswordState({}, {}), { code: 'unauthenticated' });
});
