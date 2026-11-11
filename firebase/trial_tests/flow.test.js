// Run: cd firebase/trial_tests && npm install && npm test   (needs Java for the emulators)
// End-to-end on the emulators: request → question → answer → approve →
// first sign-in starts the clock → joined a club.
process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080";
process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:9099";
const test = require("node:test");
const assert = require("node:assert/strict");
const admin = require("firebase-admin");
admin.initializeApp({ projectId: "demo-trial" });
const { initializeApp } = require("firebase/app");
const {
  getAuth, connectAuthEmulator, signInWithCustomToken, signInWithEmailAndPassword, signOut,
} = require("firebase/auth");
const { getFunctions, connectFunctionsEmulator, httpsCallable } = require("firebase/functions");

const app = initializeApp({ projectId: "demo-trial", apiKey: "fake" });
const auth = getAuth(app);
connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
const fns = getFunctions(app, "us-central1");
connectFunctionsEmulator(fns, "127.0.0.1", 5001);
const call = (n, d) => httpsCallable(fns, n)(d).then((r) => r.data);
const db = admin.firestore();
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function signInAs(uid) {
  await signOut(auth).catch(() => {});
  await signInWithCustomToken(auth, await admin.auth().createCustomToken(uid));
}

test("the whole trial flow", async () => {
  await admin.auth().createUser({ uid: "sa", email: "sa@x.com" });
  await db.doc("users/sa").set({ uid: "sa", role: "super_admin", firstName: "Super", lastName: "Admin" });
  await admin.auth().createUser({ uid: "member", phoneNumber: "+962790000010" });
  await db.doc("users/member").set({ uid: "member", role: "player", gymId: "g1", phone: "+962790000010" });
  // The app links the email and password the requester chose to the same
  // account the SMS code signed in to, before it sends the form.
  await admin.auth().createUser({
    uid: "req", phoneNumber: "+962790000020", email: "oday@example.com", password: "secret-123",
  });
  await admin.auth().createUser({ uid: "nophone" });

  assert.equal((await call("checkTrialPhone", { phone: "0790000010" })).status, "account");
  assert.equal((await call("checkTrialPhone", { phone: "0790000020" })).status, "ok");
  assert.equal((await call("checkTrialPhone", { phone: "12" })).status, "invalid");

  await signInAs("nophone");
  await assert.rejects(call("submitTrialRequest", { name: "X Y", goal: "fitness" }), /تحقق/);

  await signInAs("req");
  await assert.rejects(call("submitTrialRequest", { name: "عدي", goal: "admin" }), /هدفك/);
  const sub = await call("submitTrialRequest", { name: "عدي محمد", city: "عمّان", goal: "strength", fcmToken: "" });
  assert.equal(sub.existing, false);
  const again = await call("submitTrialRequest", { name: "عدي محمد", goal: "strength" });
  assert.deepEqual(again, { id: sub.id, existing: true });
  let r = (await db.doc(`trialRequests/${sub.id}`).get()).data();
  assert.equal(r.status, "pending");
  assert.equal(r.phone, "+962790000020");
  assert.equal(r.email, "oday@example.com");
  assert.equal((await db.doc("trialPhones/962790000020").get()).data().count, 1);
  const saNote = await db.doc(`users/sa/notifications/trial_${sub.id}`).get();
  assert.equal(saNote.exists, true);

  // The requester cannot decide their own request.
  await assert.rejects(call("reviewTrialRequest", { requestId: sub.id, decision: "approve" }), /سوبر أدمن/);
  await assert.rejects(call("answerTrialRequest", { requestId: sub.id, answer: "x" }), /بانتظار/);

  await signInAs("sa");
  await call("reviewTrialRequest", { requestId: sub.id, decision: "needs_info", question: "شو خبرتك بالتمرين؟" });
  await signInAs("req");
  await call("answerTrialRequest", { requestId: sub.id, answer: "مبتدئ" });
  r = (await db.doc(`trialRequests/${sub.id}`).get()).data();
  assert.equal(r.status, "pending");
  assert.equal(r.infoAnswer, "مبتدئ");

  await signInAs("sa");
  const res = await call("reviewTrialRequest", {
    requestId: sub.id, decision: "approve", days: 7, features: ["nutrition", "proFoodScan"],
  });
  assert.equal(res.status, "approved");
  await assert.rejects(call("reviewTrialRequest", { requestId: sub.id, decision: "reject" }), /مسبقاً/);
  r = (await db.doc(`trialRequests/${sub.id}`).get()).data();
  assert.equal(r.decision.by, "sa");
  assert.equal(r.decision.byName, "Super Admin");
  assert.equal(r.decision.days, 7);
  assert.deepEqual(r.history.map((h) => h.status), ["pending", "needs_info", "pending", "approved"]);
  let u = (await db.doc("users/req").get()).data();
  assert.equal(u.role, "player");
  assert.equal(u.accountType, "trial");
  assert.equal(u.gymId, undefined);
  assert.equal(u.proFoodScan, true);
  assert.equal(u.trial.status, "approved");
  assert.equal(u.firstName, "عدي");
  // Approved: the profile carries the email they sign in with.
  assert.equal(u.email, "oday@example.com");
  assert.equal(u.authEmail, "oday@example.com");
  assert.ok(u.subscriptionEnd.toMillis() > Date.now() + 36 * 864e5);
  assert.equal((await db.doc(`users/req/notifications/trial_approved_${sub.id}`).get()).exists, true);

  // Signed out, they come back the ordinary way: email and password.
  await signOut(auth);
  const back = await signInWithEmailAndPassword(auth, "oday@example.com", "secret-123");
  assert.equal(back.user.uid, "req");
  const st = await call("startMyTrial");
  assert.equal(st.status, "active");
  u = (await db.doc("users/req").get()).data();
  const days = (u.trial.endsAt.toMillis() - u.trial.startedAt.toMillis()) / 864e5;
  assert.equal(days, 7);
  assert.equal(u.subscriptionEnd.toMillis(), u.trial.endsAt.toMillis());
  const st2 = await call("startMyTrial");
  assert.equal(st2.endsAt, u.trial.endsAt.toMillis());
  assert.equal((await db.doc(`trialRequests/${sub.id}`).get()).data().status, "active");

  // A club links the same account.
  await db.doc("users/req").update({ gymId: "g1" });
  for (let i = 0; i < 40; i++) {
    u = (await db.doc("users/req").get()).data();
    if (u.accountType === "member") break;
    await sleep(250);
  }
  assert.equal(u.accountType, "member");
  assert.equal(u.trial.status, "member");
  assert.equal(u.proFoodScan, false);
  assert.equal((await db.doc(`trialRequests/${sub.id}`).get()).data().status, "member");
});

test("three requests per number, then no more", async () => {
  await admin.auth().createUser({ uid: "rep", phoneNumber: "+962790000030" });
  await signInAs("sa");
  for (let i = 0; i < 3; i++) {
    await signInAs("rep");
    const s = await call("submitTrialRequest", { name: `محاولة ${i}`, goal: "fitness" });
    await signInAs("sa");
    await call("reviewTrialRequest", { requestId: s.id, decision: "reject" });
  }
  assert.equal((await call("checkTrialPhone", { phone: "+962790000030" })).status, "limit");
  await signInAs("rep");
  await assert.rejects(call("submitTrialRequest", { name: "مرة رابعة", goal: "fitness" }), /الأقصى/);
});
