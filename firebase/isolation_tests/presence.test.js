// Run: cd firebase/isolation_tests && npm install && npm run test:presence   (needs Java for the emulator)
//
// presence/{uid}: «متصل الآن» in chats. Only the owner may write their own
// document, only the three fields, only with the server's clock; only their
// gym may read it.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const { doc, setDoc, getDoc, deleteDoc, serverTimestamp, Timestamp } = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-presence",
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, "../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
});
test.after(async () => { await env.cleanup(); });

const user = (uid, role, gymId) => ({
  uid, role, gymId, email: `${uid}@x.com`, emailVerified: true, isActive: true,
});

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1"));
    await setDoc(doc(db, "users/p2"), user("p2", "player", "g2"));
    await setDoc(doc(db, "presence/coach1"), { online: true, lastSeen: Timestamp.now(), gymId: "g1" });
  });
});

const as = (uid) => env.authenticatedContext(uid, {
  email: `${uid}@x.com`, email_verified: true,
}).firestore();

test("a member writes their own presence", async () => {
  const db = as("p1");
  await assertSucceeds(setDoc(doc(db, "presence/p1"),
    { online: true, lastSeen: serverTimestamp(), gymId: "g1" }));
  await assertSucceeds(setDoc(doc(db, "presence/p1"),
    { online: false, lastSeen: serverTimestamp(), gymId: "g1" }));
  await assertSucceeds(deleteDoc(doc(db, "presence/p1")));
});

test("nobody writes someone else's presence, not even a gym mate", async () => {
  const db = as("p1");
  await assertFails(setDoc(doc(db, "presence/coach1"),
    { online: false, lastSeen: serverTimestamp(), gymId: "g1" }));
  await assertFails(deleteDoc(doc(db, "presence/coach1")));
});

test("a client cannot fake its clock, add fields or claim another gym", async () => {
  const db = as("p1");
  const future = Timestamp.fromMillis(Date.now() + 365 * 24 * 3600 * 1000);
  await assertFails(setDoc(doc(db, "presence/p1"), { online: true, lastSeen: future, gymId: "g1" }));
  await assertFails(setDoc(doc(db, "presence/p1"),
    { online: true, lastSeen: serverTimestamp(), gymId: "g1", phone: "x" }));
  await assertFails(setDoc(doc(db, "presence/p1"),
    { online: true, lastSeen: serverTimestamp(), gymId: "g2" }));
  await assertFails(setDoc(doc(db, "presence/p1"),
    { online: "yes", lastSeen: serverTimestamp(), gymId: "g1" }));
});

test("the same gym can read presence, another gym cannot", async () => {
  await assertSucceeds(getDoc(doc(as("p1"), "presence/coach1")));
  await assertFails(getDoc(doc(as("p2"), "presence/coach1")));
});
