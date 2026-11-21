// node --test security_audit.test.js
// Regression tests for the callable findings of the security-audit run
// (docs/SECURITY_AUDIT_SKILL.md): who may reset a password, and who may
// list and delete Auth accounts. In-memory fakes only, no emulator.
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const path = require("node:path");

const ACCOUNTS = path.join(__dirname, "accounts.js");

/** Loads accounts.js against an in-memory users collection and Auth. */
function load(users, authUsers = []) {
  const updated = [];
  const deleted = [];
  class HttpsError extends Error { constructor(c, m) { super(m); this.code = c; } }
  const docRef = (id) => ({
    id,
    get: async () => ({ exists: users.has(id), data: () => users.get(id) }),
    set: async () => {}, update: async () => {},
    collection: () => ({ doc: () => ({ delete: async () => {}, set: async () => {} }) }),
  });
  const col = {
    doc: docRef,
    where: (f, _o, v) => ({ limit: () => ({ get: async () => {
      const hits = [...users].filter(([, d]) => d[f] === v);
      return { empty: !hits.length, docs: hits.map(([id, d]) => ({ id, data: () => d })) };
    } }) }),
  };
  const db = { collection: () => col };
  const auth = {
    updateUser: async (uid) => { updated.push(uid); return { uid }; },
    getUser: async (uid) => ({ uid, email: `${uid}@x.com` }),
    listUsers: async () => ({ users: authUsers }),
    deleteUser: async (uid) => { deleted.push(uid); },
  };
  const onCall = (f) => { f.run = f; return f; };
  const fakes = {
    "firebase-functions": { https: { HttpsError, onCall }, runWith: () => ({ https: { onCall } }) },
    "firebase-admin/firestore": { getFirestore: () => db,
      FieldValue: { serverTimestamp: () => "ts", increment: (n) => n, delete: () => "del" } },
    "firebase-admin/auth": { getAuth: () => auth },
    "firebase-admin": { auth: () => auth },
    "./mailer": { MAIL_SECRETS: [], sendMail: async () => true, render: () => "" },
    "./notices": { notifyAccount: async () => {} },
  };
  const orig = Module._load;
  Module._load = function (r, ...a) { return fakes[r] ?? orig.call(this, r, ...a); };
  try {
    delete require.cache[require.resolve(ACCOUNTS)];
    return { m: require(ACCOUNTS), updated, deleted };
  } finally {
    Module._load = orig;
    delete require.cache[require.resolve(ACCOUNTS)];
  }
}

const people = () => new Map(Object.entries({
  kitchen: { role: "vendor", vendorId: "v1" },
  kitchen2: { role: "vendor", vendorId: "v2" },
  boss: { role: "SuperAdmin" },
  ownerA: { role: "owner", gymId: "gA" },
  coachA: { role: "coach", gymId: "gA" },
  plA: { role: "player", gymId: "gA" },
  gymlessStaff: { role: "owner" },
}));
const as = (uid) => ({ auth: { uid, token: {} } });
const reset = (targetUid) => ({ targetUid, newPassword: "new-pass-123" });

test("a kitchen cannot reset another kitchen's or the super admin's password", async () => {
  for (const target of ["kitchen2", "boss"]) {
    const { m, updated } = load(people());
    await assert.rejects(m.updatePlayerPassword(reset(target), as("kitchen")), { code: "permission-denied" });
    assert.deepEqual(updated, []);
  }
});

test("a gymless staff account cannot reset a gymless account", async () => {
  const { m, updated } = load(people());
  await assert.rejects(m.updatePlayerPassword(reset("kitchen"), as("gymlessStaff")), { code: "permission-denied" });
  assert.deepEqual(updated, []);
});

test("an owner cannot reset the super admin's password even with a matching gymId", async () => {
  const p = people();
  p.set("boss", { role: "SuperAdmin", gymId: "gA" });
  const { m, updated } = load(p);
  await assert.rejects(m.updatePlayerPassword(reset("boss"), as("ownerA")), { code: "permission-denied" });
  assert.deepEqual(updated, []);
});

test("an owner and a coach still reset a player of their own gym", async () => {
  for (const caller of ["ownerA", "coachA"]) {
    const { m, updated } = load(people());
    await m.updatePlayerPassword(reset("plA"), as(caller)).catch(() => {});
    assert.deepEqual(updated, ["plA"], caller);
  }
});

test("only the super admin lists and deletes Auth accounts across gyms", async () => {
  const authUsers = [{ uid: "stagedB", email: "staged@gym-gb.com" }];
  for (const caller of ["kitchen", "ownerA", "coachA", "plA"]) {
    const { m, deleted } = load(people(), authUsers);
    await assert.rejects(m.auditPlayerAccounts({ deleteOrphans: true }, as(caller)), { code: "permission-denied" });
    assert.deepEqual(deleted, [], caller);
  }
  const { m, deleted } = load(people(), authUsers);
  await m.auditPlayerAccounts({ deleteOrphans: true }, as("boss"));
  assert.deepEqual(deleted, ["stagedB"]);
});
