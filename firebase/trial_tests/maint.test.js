// Run: cd firebase/trial_tests && npm install && npm test   (needs Java for the emulators)
process.env.GCLOUD_PROJECT = "demo-trial";
const test = require("node:test");
const assert = require("node:assert/strict");
const fns = require("../../functions/index.js");
const { getFirestore, Timestamp } = require(require.resolve("firebase-admin/firestore", { paths: [require("path").join(__dirname, "../../functions")] }));
const D = 864e5;
test("daily job: reminder at 2 days, expiry, never-started", async () => {
  const db = getFirestore();
  const now = Date.now();
  const mk = (id, trial, extra = {}) => db.doc(`users/${id}`).set({
    uid: id, role: "player", accountType: "trial", proFoodScan: true, ...extra, trial });
  await db.doc("trialRequests/q1").set({ status: "active", history: [] });
  await db.doc("trialRequests/q2").set({ status: "active", history: [] });
  await db.doc("trialRequests/q3").set({ status: "approved", history: [] });
  await mk("t1", { status: "active", requestId: "q1", endsAt: Timestamp.fromMillis(now + 2 * D + 3600e3), features: [], remindersSent: [] });
  await mk("t2", { status: "active", requestId: "q2", endsAt: Timestamp.fromMillis(now - 1000), features: ["proFoodScan"] });
  await mk("t3", { status: "approved", requestId: "q3", activateBy: Timestamp.fromMillis(now - 1000), features: [] },
    { subscriptionEnd: Timestamp.fromMillis(now + 40 * D) });
  await fns.trialMaintenance.run({}, {});
  const u1 = (await db.doc("users/t1").get()).data();
  assert.deepEqual(u1.trial.remindersSent, [2]);
  assert.equal((await db.doc("users/t1/notifications/trial_reminder_2_q1").get()).exists, true);
  const u2 = (await db.doc("users/t2").get()).data();
  assert.equal(u2.trial.status, "expired");
  assert.equal(u2.proFoodScan, false);
  assert.equal((await db.doc("trialRequests/q2").get()).data().status, "expired");
  const u3 = (await db.doc("users/t3").get()).data();
  assert.equal(u3.trial.status, "expired");
  assert.ok(u3.subscriptionEnd.toMillis() <= Date.now());
  // Second run: no duplicate reminder.
  await fns.trialMaintenance.run({}, {});
  assert.deepEqual((await db.doc("users/t1").get()).data().trial.remindersSent, [2]);
});
