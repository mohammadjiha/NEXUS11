// Run: cd firebase/trial_tests && npm install && npm test   (needs Java for the emulators)
const fs = require("fs");
const test = require("node:test");
const assert = require("node:assert/strict");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc, updateDoc, collection, query, where, getDocs, Timestamp } = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-trial",
    firestore: { rules: fs.readFileSync(require("path").join(__dirname, "../firestore.rules"), "utf8"), host: "127.0.0.1", port: 8080 },
  });
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/sa"), { uid: "sa", role: "super_admin", email: "s@x.com" });
    await setDoc(doc(db, "users/owner"), { uid: "owner", role: "owner", gymId: "g1", email: "o@x.com" });
    await setDoc(doc(db, "users/member"), { uid: "member", role: "player", gymId: "g1", email: "m@x.com" });
    await setDoc(doc(db, "users/trial"), {
      uid: "trial", role: "player", accountType: "trial", email: "", phone: "+962790000001",
      subscriptionEnd: Timestamp.fromMillis(Date.now() + 5 * 864e5),
      trial: { status: "active", days: 14, features: ["nutrition"], requestId: "r3" },
    });
    await setDoc(doc(db, "trialRequests/rA"), { uid: "reqA", status: "pending", phone: "+962790000002", name: "A" });
    await setDoc(doc(db, "trialRequests/rB"), { uid: "reqB", status: "pending", phone: "+962790000003", name: "B" });
    await setDoc(doc(db, "trialPhones/962790000002"), { count: 1 });
    await setDoc(doc(db, "communityPosts/p1"), { gymId: "g1", userId: "member", text: "hi" });
    await setDoc(doc(db, "gyms/g1"), { name: "Gym" });
  });
});
test.after(async () => { await env.cleanup(); });

const as = (uid, token = {}) => env.authenticatedContext(uid, token).firestore();
const phoneTok = (p) => ({ phone_number: p, firebase: { sign_in_provider: "phone" } });

test("requester reads only their own request", async () => {
  const db = as("reqA", phoneTok("+962790000002"));
  await assertSucceeds(getDoc(doc(db, "trialRequests/rA")));
  await assertFails(getDoc(doc(db, "trialRequests/rB")));
  await assertSucceeds(getDocs(query(collection(db, "trialRequests"), where("uid", "==", "reqA"))));
  await assertFails(getDocs(collection(db, "trialRequests")));
});

test("requester cannot create, approve or change a request, nor the counter", async () => {
  const db = as("reqA", phoneTok("+962790000002"));
  await assertFails(setDoc(doc(db, "trialRequests/new1"), { uid: "reqA", status: "pending" }));
  await assertFails(updateDoc(doc(db, "trialRequests/rA"), { status: "approved" }));
  await assertFails(getDoc(doc(db, "trialPhones/962790000002")));
  await assertFails(setDoc(doc(db, "trialPhones/962790000002"), { count: 0 }));
});

test("requester cannot make their own account", async () => {
  const db = as("reqA", phoneTok("+962790000002"));
  await assertFails(setDoc(doc(db, "users/reqA"), {
    uid: "reqA", role: "player", accountType: "trial", email: "",
    trial: { status: "active", features: ["proFoodScan"] },
  }));
});

test("club staff cannot read or decide trial requests", async () => {
  const db = as("owner", { email: "o@x.com", email_verified: true });
  await assertFails(getDoc(doc(db, "trialRequests/rA")));
  await assertFails(getDocs(collection(db, "trialRequests")));
  await assertFails(updateDoc(doc(db, "trialRequests/rA"), { status: "approved" }));
  await assertFails(getDoc(doc(db, "users/trial")));
});

test("super admin reads every request and the counters", async () => {
  const db = as("sa", { email: "s@x.com", email_verified: true });
  await assertSucceeds(getDocs(collection(db, "trialRequests")));
  await assertSucceeds(getDoc(doc(db, "trialPhones/962790000002")));
});

test("trial account cannot extend or widen its own trial", async () => {
  const db = as("trial", phoneTok("+962790000001"));
  await assertSucceeds(getDoc(doc(db, "users/trial")));
  await assertSucceeds(updateDoc(doc(db, "users/trial"), { firstName: "عدي" }));
  await assertFails(updateDoc(doc(db, "users/trial"), { "trial.status": "active", "trial.days": 90 }));
  await assertFails(updateDoc(doc(db, "users/trial"), { "trial.features": ["proFoodScan"] }));
  await assertFails(updateDoc(doc(db, "users/trial"), { subscriptionEnd: Timestamp.fromMillis(Date.now() + 365 * 864e5) }));
  await assertFails(updateDoc(doc(db, "users/trial"), { proFoodScan: true }));
  await assertFails(updateDoc(doc(db, "users/trial"), { accountType: "member" }));
  await assertFails(updateDoc(doc(db, "users/trial"), { gymId: "g1" }));
});

test("trial account sees no club's members, posts or gym", async () => {
  const db = as("trial", phoneTok("+962790000001"));
  await assertFails(getDoc(doc(db, "users/member")));
  await assertFails(getDoc(doc(db, "communityPosts/p1")));
  await assertFails(getDocs(query(collection(db, "users"), where("gymId", "==", "g1"))));
});

test("trial account keeps its own data while the trial runs, and loses it after", async () => {
  const db = as("trial", phoneTok("+962790000001"));
  await assertSucceeds(setDoc(doc(db, "users/trial/metrics/m1"), { weight: 80 }));
  await env.withSecurityRulesDisabled(async (c) => {
    await updateDoc(doc(c.firestore(), "users/trial"), {
      subscriptionEnd: Timestamp.fromMillis(Date.now() - 3 * 864e5), "trial.status": "expired",
    });
  });
  await assertFails(getDoc(doc(db, "users/trial/metrics/m1")));
  await assertSucceeds(getDoc(doc(db, "users/trial")));
});
