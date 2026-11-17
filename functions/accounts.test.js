// node --test accounts.test.js
// Player accounts: generated sign-in emails and the guards on account calls.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./accounts");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    auditPlayerAccounts: "callable",
    deleteMyAccount: "callable",
    deletePlayerAccount: "callable",
    fixGymPlayerEmails: "callable",
    updatePlayerPassword: "callable",
  });
});

test("Arabic names are transliterated to plain Latin letters", () => {
  assert.equal(t._transliterate("محمد"), "mhmd");
  assert.equal(t._transliterate("علي"), "aly");
  assert.equal(t._transliterate("الحسن"), "alhsn");
  assert.equal(t._transliterate("John Smith"), "johnsmith");
  assert.equal(t._transliterate("مُحَمَّد"), "mhmd", "diacritics are dropped");
});

test("a name with nothing to transliterate falls back to 'player'", () => {
  assert.equal(t._transliterate(""), "player");
  assert.equal(t._transliterate(null), "player");
  assert.equal(t._transliterate("123 !!"), "player");
});

test("a generated email is first.last.random at gmail", () => {
  const e = t._genEmail("محمد", "علي");
  assert.match(e, /^mhmd\.aly\.[a-z2-9]{6}@gmail\.com$/);
  assert.notEqual(t._genEmail("Sara", "Ali"), t._genEmail("Sara", "Ali"));
});

test("emails the old flows produced are recognised as needing repair", () => {
  for (const bad of ["", "  ", "سارة@gmail.com", "sara@gym.nexus", "u1234567890@x.com",
    "p0912345@x.com", "sara@gym-12.com"]) {
    assert.equal(t._isBadEmail(bad), true, bad);
  }
  assert.equal(t._isBadEmail("sara.ali.k3x9pq@gmail.com"), false);
});

test("account calls refuse signed-out callers and missing input", async () => {
  for (const name of ["deletePlayerAccount", "deleteMyAccount", "fixGymPlayerEmails", "auditPlayerAccounts"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
  await refuses(mod.deletePlayerAccount, {}, signedIn(), "invalid-argument");
  await refuses(mod.fixGymPlayerEmails, {}, signedIn(), "invalid-argument");
  await refuses(mod.updatePlayerPassword, { targetUid: "p1", newPassword: "123" }, signedIn(), "invalid-argument");
});

// ── Deleting a player: who may, and what happens to the health data ─────────

/** A tiny in-memory Firestore: enough for the delete helpers. */
function fakeDb(seed) {
  const docs = new Map(Object.entries(seed)); // path -> data
  const deleted = [];
  const docRef = (path) => ({
    id: path.split("/").pop(),
    path,
    collection: (name) => colRef(`${path}/${name}`),
    async set(data, opts) {
      const cur = opts && opts.merge ? { ...(docs.get(path) || {}) } : {};
      for (const [k, v] of Object.entries(data)) {
        if (v && v.constructor && v.constructor.name === "DeleteTransform") delete cur[k];
        else cur[k] = v;
      }
      docs.set(path, cur);
    },
    async delete() { docs.delete(path); deleted.push(path); },
  });
  const colRef = (path, filters = []) => ({
    path,
    doc: (id) => docRef(`${path}/${id}`),
    where: (f, op, v) => colRef(path, [...filters, [f, op, v]]),
    async get() {
      const out = [];
      for (const [p, d] of docs) {
        const rest = p.slice(path.length + 1);
        if (!p.startsWith(`${path}/`) || rest.includes("/")) continue;
        const ok = filters.every(([f, op, v]) =>
          op === "==" ? d[f] === v : op === "in" ? v.includes(d[f]) : false);
        if (ok) out.push({ id: rest, ref: docRef(p), data: () => d });
      }
      return { docs: out, empty: out.length === 0 };
    },
  });
  return {
    docs,
    deleted,
    collection: (name) => colRef(name),
    async recursiveDelete(ref) {
      for (const p of [...docs.keys()]) {
        if (p === ref.path || p.startsWith(`${ref.path}/`)) { docs.delete(p); deleted.push(p); }
      }
    },
  };
}

test("only the club's owner or admin, or the super admin, deletes a player — never a coach", () => {
  for (const r of ["owner", "admin", "gym_admin", "SuperAdmin", "super_admin"]) {
    assert.equal(t._canDeletePlayers(r), true, r);
  }
  for (const r of ["coach", "Coach", "player", "", null]) {
    assert.equal(t._canDeletePlayers(r), false, String(r));
  }
});

test("a soft delete removes the health records and keeps the money", async () => {
  const db = fakeDb({
    "users/p1": { firstName: "A", healthScreen: { answers: { injury: true } },
      healthClearance: { byUid: "c1" }, amountPaid: 30, deleted: true },
    "users/p1/workoutHistory/s1": { pain: true },
    "users/p1/weeklyReviews/w1": { painRegion: "knee" },
    "users/p1/planSuggestions/x": { reason: "pain" },
    "users/p1/cycleReviews/1": { block: 1 },
    "users/p1/healthMetrics/current": { hr: 60 },
    "users/p1/metrics/body_composition": { weight: 80 },
    "users/p1/aiTracking/ai_plan": {},
    "users/p1/payments/pay1": { amount: 30 },
    "users/p1/commissionInvoices/i1": { amount: 3 },
    "users/p1/creditHistory/c1": { amount: 1 },
  });
  await t._purgePlayerHealth(db, db.collection("users").doc("p1"));
  const left = [...db.docs.keys()].sort();
  assert.deepEqual(left, [
    "users/p1",
    "users/p1/commissionInvoices/i1",
    "users/p1/creditHistory/c1",
    "users/p1/payments/pay1",
  ]);
  const user = db.docs.get("users/p1");
  assert.equal(user.healthScreen, undefined);
  assert.equal(user.healthClearance, undefined);
  assert.equal(user.amountPaid, 30, "the money stays");
  assert.equal(user.deleted, true);
});

test("deleting a player drops the notices about them from every staff inbox, nobody else's", async () => {
  const db = fakeDb({
    "users/c1": { role: "coach", gymId: "g1" },
    "users/c2": { role: "coach", gymId: "g1" },
    "users/o1": { role: "owner", gymId: "g1" },
    "users/cX": { role: "coach", gymId: "g2" },
    "users/p2": { role: "player", gymId: "g1" },
    "users/c1/notifications/n1": { playerId: "p1", title: "🩹 لاعبك حسّ بألم" },
    "users/c1/notifications/n2": { playerId: "p9", title: "other player" },
    "users/c2/notifications/n3": { playerId: "p1", title: "old coach" },
    "users/o1/notifications/n4": { title: "no player" },
    "users/p2/notifications/n5": { playerId: "p1" },
    "users/cX/notifications/n6": { playerId: "p1" },
  });
  const n = await t._dropPlayerNotices(db, "g1", "p1", "c1");
  assert.equal(n, 2);
  assert.equal(db.docs.has("users/c1/notifications/n1"), false);
  assert.equal(db.docs.has("users/c2/notifications/n3"), false);
  for (const kept of ["users/c1/notifications/n2", "users/o1/notifications/n4",
    "users/p2/notifications/n5", "users/cX/notifications/n6"]) {
    assert.equal(db.docs.has(kept), true, kept);
  }
});
