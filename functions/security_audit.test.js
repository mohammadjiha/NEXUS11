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

// ── Money, shop, kitchens, recovery and phone checks ─────────────────────
const { memFirestore, FieldValue } = require("./test_support/mem_firestore");

/** Requires ./<name>.js with Firestore, Auth and Stripe replaced. */
function loadModule(name, { db, auth = {}, stripe = {} }) {
  const fakeAuth = { getUser: async () => ({}), ...auth };
  const fakes = {
    "firebase-admin/firestore": { getFirestore: () => db, FieldValue },
    "firebase-admin/auth": { getAuth: () => fakeAuth },
  };
  const orig = Module._load;
  const local = (r) => r.startsWith("./") ? require.resolve(path.join(__dirname, r)) : null;
  Module._load = function (r, parent, ...a) {
    if (fakes[r]) return fakes[r];
    if (r === "firebase-admin") {
      const real = orig.call(this, r, parent, ...a);
      return new Proxy(real, { get: (t, k) => (k === "auth" ? () => fakeAuth : t[k]) });
    }
    if (r === "./shared" && parent && parent.filename !== require.resolve("./shared")) {
      const real = orig.call(this, r, parent, ...a);
      return { ...real, getStripe: () => stripe };
    }
    return orig.call(this, r, parent, ...a);
  };
  // ./shared stays cached: it initialises the Firebase app once on load.
  const touched = ["./" + name, "./phone_lookup_limit"]
    .map(local);
  try {
    for (const p of touched) delete require.cache[p];
    return require("./" + name);
  } finally {
    Module._load = orig;
    for (const p of touched) delete require.cache[p];
  }
}

const caller = (uid) => ({ auth: { uid, token: {} } });

test("a deleted player's credit is computed by the server and granted once", async () => {
  const day = 86400000;
  const now = Date.now();
  const db = memFirestore({
    "users/ownerA": { role: "owner", gymId: "gA", commissionCredit: 0 },
    "users/plA": { role: "player", gymId: "gA", commissionPaid: 10,
      subscriptionStart: new Date(now - 10 * day), subscriptionEnd: new Date(now + 10 * day) },
    "users/plB": { role: "player", gymId: "gB", commissionPaid: 10,
      subscriptionStart: new Date(now - 10 * day), subscriptionEnd: new Date(now + 10 * day) },
  });
  const m = loadModule("commission", { db });
  // The caller's own amount is ignored.
  const r = await m.addCommissionCredit.run(
    { userUid: "ownerA", playerUid: "plA", creditAmount: 99999 }, caller("ownerA"));
  assert.equal(r.creditAdded, 5);
  assert.equal(db.docs.get("users/ownerA").commissionCredit, 5);
  // Once per player.
  const again = await m.addCommissionCredit.run(
    { userUid: "ownerA", reason: "player_deleted:plA", creditAmount: 99999 }, caller("ownerA"));
  assert.equal(again.creditAdded, 0);
  assert.equal(db.docs.get("users/ownerA").commissionCredit, 5);
  // Not another gym's player.
  await assert.rejects(m.addCommissionCredit.run(
    { userUid: "ownerA", playerUid: "plB" }, caller("ownerA")), { code: "permission-denied" });
});

test("two payments at once cannot both spend the same credit", async () => {
  const db = memFirestore({
    "users/ownerA": { role: "owner", gymId: "gA", commissionCredit: 2 },
    "gyms/gA": { name: "A" },
  });
  const m = loadModule("commission", { db });
  // 30 JD x 1 month at 7% = 2.1 JD; the credit covers one, not two.
  const call = () => m.createCommissionPayment.run(
    { monthlyPrice: 28, months: 1, gymId: "gA", userUid: "ownerA", playerName: "p" },
    caller("ownerA")).catch((e) => e);
  const stripe = { paymentIntents: { create: async () => ({ id: "pi_x", client_secret: "s" }) } };
  const m2 = loadModule("commission", { db, stripe });
  const results = await Promise.all([call(), m2.createCommissionPayment.run(
    { monthlyPrice: 28, months: 1, gymId: "gA", userUid: "ownerA", playerName: "p" },
    caller("ownerA"))]);
  const byCredit = results.filter((x) => x && x.fullyPaidByCredit);
  assert.equal(byCredit.length, 1);
  assert.ok(db.docs.get("users/ownerA").commissionCredit >= 0);
  // The credit-paid invoice is written by the server, with the server's numbers.
  const invoices = [...db.docs.keys()].filter((p) => p.startsWith("commissionInvoices/"));
  assert.equal(invoices.length, 1);
  assert.equal(db.docs.get(invoices[0]).status, "paid_by_credit");
  assert.equal(db.docs.get(invoices[0]).creditUsed, byCredit[0].creditUsed);
});

test("saveCreditInvoice no longer writes an invoice from the caller's numbers", async () => {
  const db = memFirestore({ "users/ownerA": { role: "owner", gymId: "gA" } });
  const m = loadModule("commission", { db });
  await m.saveCreditInvoice.run(
    { userUid: "ownerA", gymId: "gA", commissionJod: 500, creditUsed: 500 }, caller("ownerA"));
  assert.equal([...db.docs.keys()].filter((p) => p.includes("commissionInvoices")).length, 0);
});

test("one shop payment makes one order and takes the stock once", async () => {
  const db = memFirestore({ "shopProducts/prod1": { stock: 5, name: "x" } });
  const stripe = { paymentIntents: { retrieve: async () => ({
    status: "succeeded",
    metadata: { type: "shop_order", uid: "u1", productId: "prod1", quantity: "1" },
  }) } };
  const m = loadModule("shop", { db, stripe });
  const [a, b] = await Promise.all([
    m.verifyShopPayment.run({ paymentIntentId: "pi_1" }, caller("u1")),
    m.verifyShopPayment.run({ paymentIntentId: "pi_1" }, caller("u1")),
  ]);
  assert.equal(a.orderId, "pi_1");
  assert.equal(b.orderId, "pi_1");
  assert.equal([...db.docs.keys()].filter((p) => p.startsWith("shopOrders/")).length, 1);
  assert.equal(db.docs.get("shopProducts/prod1").stock, 4);
});

test("a kitchen order whose checks fail is refused, not let through", async () => {
  const db = memFirestore({
    "vendors/v1": { ownerUid: "k1", isActive: true },
    "mealOrders/o1": { vendorId: "v1", uid: "u1", status: "placed",
      lines: [{ productId: "a/b", quantity: 1, unitPrice: 1 }] },
  });
  const m = loadModule("meal_orders", { db });
  const snap = { data: () => db.docs.get("mealOrders/o1"), ref: db.doc("mealOrders/o1") };
  await m.onMealOrderCreated.run(snap, { params: { orderId: "o1" } });
  assert.equal(db.docs.get("mealOrders/o1").status, "cancelled");
  const toKitchen = [...db.docs.keys()].filter((p) => p.startsWith("users/k1/notifications/"));
  assert.equal(toKitchen.length, 0);
});

test("the phone checks are throttled per number", async () => {
  const db = memFirestore();
  const lim = loadModule("phone_lookup_limit", { db });
  const t0 = Date.now();
  for (let i = 0; i < lim.PER_NUMBER; i++) assert.equal(await lim.allowPhoneLookup(db, "962790000001", t0), true);
  assert.equal(await lim.allowPhoneLookup(db, "962790000001", t0), false);
  assert.equal(await lim.allowPhoneLookup(db, "962790000002", t0), true);
  // A new hour, a new window.
  assert.equal(await lim.allowPhoneLookup(db, "962790000001", t0 + lim.WINDOW_MS + 1), true);
  // Over the overall ceiling every number is refused.
  assert.equal(await lim.allowPhoneLookup(db, "962790000003", t0, { PHONE_LOOKUP_MAX_PER_HOUR: "1" }), false);
  // App Check, when switched on.
  assert.throws(() => lim.requireAppCheckIfOn({}, { PHONE_LOOKUP_REQUIRE_APP_CHECK: "on" }),
    { code: "failed-precondition" });
  lim.requireAppCheckIfOn({ app: {} }, { PHONE_LOOKUP_REQUIRE_APP_CHECK: "on" });
  lim.requireAppCheckIfOn({}, {});
});

test("a number typed on one's own account does not count for SMS recovery until verified", async () => {
  const phone = "+962790000009";
  const key = "962790000009";
  const updated = [];
  const auth = {
    getUser: async (uid) => ({ uid, phoneNumber: uid === "verifiedSelf" ? phone : undefined }),
    updateUser: async (uid) => { updated.push(uid); },
    revokeRefreshTokens: async () => {},
  };
  const recover = async (seed) => {
    const db = memFirestore(seed);
    const m = loadModule("login_security", { db, auth });
    const token = { phone_number: phone, auth_time: Math.floor(Date.now() / 1000),
      firebase: { sign_in_provider: "phone" } };
    return m.resetPasswordViaPhone.run(
      { newPassword: "a-new-password" }, { auth: { uid: "phoneSession", token } });
  };
  // Someone puts the real owner's number on their own account: it no longer
  // makes the number "shared", so the real owner can still recover.
  updated.length = 0;
  await recover({
    "users/owner": { phone, phoneKey: key },
    "users/squatter": { phone, phoneKey: key, phoneSelfSetAt: new Date() },
  }).catch(() => {});
  assert.deepEqual(updated, ["owner"]);
  // A self-typed, unverified number recovers nothing.
  updated.length = 0;
  await assert.rejects(recover({
    "users/victim": { phone, phoneKey: key, phoneSelfSetAt: new Date() },
  }), { code: "not-found" });
  assert.deepEqual(updated, []);
  // Verified on the account itself, it does.
  updated.length = 0;
  await recover({
    "users/verifiedSelf": { phone, phoneKey: key, phoneSelfSetAt: new Date() },
  }).catch(() => {});
  assert.deepEqual(updated, ["verifiedSelf"]);
});
