// Run: cd firebase/oversight_tests && npm install && npm test   (needs Java for the emulators)
// The audit triggers and the super admin's account functions, end to end.
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099";
const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
admin.initializeApp({ projectId: "demo-oversight" });
const { initializeApp } = require("firebase/app");
const { getAuth, connectAuthEmulator, signInWithCustomToken, signOut } = require("firebase/auth");
const { getFunctions, connectFunctionsEmulator, httpsCallable } = require("firebase/functions");

const app = initializeApp({ projectId: "demo-oversight", apiKey: "fake" });
const auth = getAuth(app);
connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
const fns = getFunctions(app, "us-central1");
connectFunctionsEmulator(fns, "127.0.0.1", 5001);
const call = (n, d) => httpsCallable(fns, n)(d).then((r) => r.data);
const db = admin.firestore();
const { FieldValue } = require("firebase-admin/firestore");
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function signInAs(uid) {
  await signOut(auth).catch(() => {});
  await signInWithCustomToken(auth, await admin.auth().createCustomToken(uid));
}

async function logFor(targetId, action, tries = 40) {
  for (let i = 0; i < tries; i++) {
    const s = await db.collection("adminAuditLog").where("targetId", "==", targetId).get();
    const hit = s.docs.map((d) => d.data()).find((d) => !action || d.action === action);
    if (hit) return hit;
    await sleep(250);
  }
  return null;
}

test("audit: a stamped change names its author, an unstamped one does not", async () => {
  await db.doc("users/owner").set({ uid: "owner", role: "owner", gymId: "g1", firstName: "Owner" });
  await db.doc("users/p1").set({ uid: "p1", role: "player", gymId: "g1", firstName: "Ali", isActive: true });
  await sleep(1500);

  await db.doc("users/p1").update({
    isActive: false, lastEditedBy: "owner", lastEditedAt: FieldValue.serverTimestamp(),
  });
  const e = await logFor("p1", "user.suspend");
  assert.ok(e, "suspend logged");
  assert.equal(e.actorUid, "owner");
  assert.equal(e.actorName, "Owner");
  assert.equal(e.targetLabel, "Ali");
  assert.deepEqual(e.changes.map((c) => c.field), ["isActive"]);

  // No new stamp: not blamed on the owner.
  await db.doc("users/p1").update({ role: "coach" });
  const r = await logFor("p1", "user.role");
  assert.ok(r, "role change logged");
  assert.equal(r.actorUid, null);

  // Noise is not logged.
  const before = (await db.collection("adminAuditLog").where("targetId", "==", "p1").get()).size;
  await db.doc("users/p1").update({ currentStreak: 5 });
  await sleep(2000);
  const after = (await db.collection("adminAuditLog").where("targetId", "==", "p1").get()).size;
  assert.equal(after, before);
});

test("audit: a payment is logged with whoever registered it", async () => {
  await db.doc("users/p1/payments/pay1").set({
    amount: 30, planName: "شهري", gymId: "g1", playerName: "Ali", registeredBy: "owner",
  });
  const e = await logFor("p1", "payment.create");
  assert.ok(e);
  assert.equal(e.actorUid, "owner");
  await db.doc("users/p1/payments/pay1").delete();
  assert.ok(await logFor("p1", "payment.delete"));
});

test("super admin functions: sign-out everywhere, login lock, change email, AI usage", async () => {
  await admin.auth().createUser({ uid: "sa", email: "sa@x.com" });
  await db.doc("users/sa").set({ uid: "sa", role: "super_admin", firstName: "Super" });
  await admin.auth().createUser({ uid: "u2", email: "u2@x.com" });
  await db.doc("users/u2").set({ uid: "u2", role: "player", gymId: "g1", email: "u2@x.com" });
  await db.doc("gyms/g1/memberEmails/u2@x.com").set({ role: "player", status: "active" });
  await db.doc("loginAttempts/u2@x.com").set({ count: 4, lockedUntil: null });

  // Not for anyone else.
  await signInAs("u2");
  await assert.rejects(call("superAdminForceSignOut", { uid: "sa" }));
  await assert.rejects(call("superAdminAiUsage", {}));

  await signInAs("sa");
  await call("superAdminForceSignOut", { uid: "u2" });
  const u2 = (await db.doc("users/u2").get()).data();
  assert.ok(u2.forceSignOutAt, "forceSignOutAt set");
  assert.equal(u2.lastEditedBy, "sa");

  const lock = await call("superAdminLoginLock", { email: "u2@x.com" });
  assert.equal(lock.failedAttempts, 4);
  const cleared = await call("superAdminLoginLock", { email: "u2@x.com", clear: true });
  assert.equal(cleared.failedAttempts, 0);

  await call("superAdminChangeEmail", { uid: "u2", email: "New@X.com" });
  assert.equal((await admin.auth().getUser("u2")).email, "new@x.com");
  assert.equal((await db.doc("users/u2").get()).data().email, "new@x.com");
  assert.ok((await db.doc("gyms/g1/memberEmails/new@x.com").get()).exists);
  assert.ok(!(await db.doc("gyms/g1/memberEmails/u2@x.com").get()).exists);
  await assert.rejects(call("superAdminChangeEmail", { uid: "u2", email: "sa@x.com" }));

  await db.doc("geminiRateLimits/u2").set({
    totalCalls: 7, monthCalls: 3, month: new Date().toISOString().slice(0, 7), byKind: { chat: 3 },
  });
  const usage = await call("superAdminAiUsage", {});
  const row = usage.rows.find((r) => r.uid === "u2");
  assert.equal(row.monthCalls, 3);
  assert.equal(row.totalCalls, 7);
});

test("AI: usage is counted per feature; the switches stop it", async () => {
  await admin.auth().createUser({ uid: "ai1" });
  await db.doc("users/ai1").set({ uid: "ai1", role: "player", gymId: "g1" });
  await signInAs("ai1");
  // The Gemini call itself fails on the emulator (no key); the counting and
  // the switches happen before it.
  await call("geminiChat", { messages: [{ role: "user", text: "hi" }] }).catch(() => {});
  const c = (await db.doc("geminiRateLimits/ai1").get()).data();
  assert.equal(c.totalCalls, 1);
  assert.equal(c.monthCalls, 1);
  assert.equal(c.byKind.chat, 1);
  assert.equal(c.month, new Date().toISOString().slice(0, 7));

  // Last month's counters are replaced, not added to.
  await db.doc("geminiRateLimits/ai1").set({ month: "2000-01", monthCalls: 50, byKind: { chat: 50 } }, { merge: true });
  await call("geminiChat", { messages: [{ role: "user", text: "hi" }] }).catch(() => {});
  const c2 = (await db.doc("geminiRateLimits/ai1").get()).data();
  assert.equal(c2.monthCalls, 1);
  assert.deepEqual(c2.byKind, { chat: 1 });
  assert.equal(c2.totalCalls, 2);

  await db.doc("users/ai1").update({ aiDisabled: true });
  await assert.rejects(
    call("geminiChat", { messages: [{ role: "user", text: "hi" }] }),
    (e) => String(e.message).includes("AI_DISABLED_USER"));
  assert.equal((await db.doc("geminiRateLimits/ai1").get()).data().totalCalls, 2);
});
