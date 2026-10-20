// Run: cd firebase/oversight_tests && npm install && npm test   (needs Java for the emulator)
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const {
  doc, getDoc, setDoc, updateDoc, deleteDoc, addDoc, collection, getDocs, serverTimestamp,
} = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-oversight",
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, "../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/sa"), { uid: "sa", role: "super_admin", email: "s@x.com" });
    await setDoc(doc(db, "users/owner"), { uid: "owner", role: "owner", gymId: "g1", email: "o@x.com", isActive: true });
    await setDoc(doc(db, "users/coach"), { uid: "coach", role: "coach", gymId: "g1", email: "c@x.com", isActive: true });
    await setDoc(doc(db, "users/p1"), { uid: "p1", role: "player", gymId: "g1", email: "p1@x.com", isActive: true });
    await setDoc(doc(db, "users/banned"), {
      uid: "banned", role: "player", gymId: "g1", email: "b@x.com", isActive: true, communityBanned: true,
    });
    await setDoc(doc(db, "gyms/g1"), { name: "Gym", ownerId: "owner", isActive: true });
    await setDoc(doc(db, "adminAuditLog/e1"), {
      action: "user.update", targetId: "p1", gymId: "g1", actorUid: "owner", source: "server",
    });
  });
});
test.after(async () => { await env.cleanup(); });

const as = (uid, email) => env.authenticatedContext(uid, { email, email_verified: true }).firestore();
const sa = () => as("sa", "s@x.com");
const owner = () => as("owner", "o@x.com");
const coach = () => as("coach", "c@x.com");
const player = () => as("p1", "p1@x.com");

test("audit log: only the super admin reads it; nobody edits or deletes history", async () => {
  await assertSucceeds(getDoc(doc(sa(), "adminAuditLog/e1")));
  await assertSucceeds(getDocs(collection(sa(), "adminAuditLog")));
  // It carries a gymId — the gym catch-all must not open it to the gym.
  await assertFails(getDoc(doc(owner(), "adminAuditLog/e1")));
  await assertFails(getDoc(doc(player(), "adminAuditLog/e1")));
  await assertFails(updateDoc(doc(owner(), "adminAuditLog/e1"), { action: "x" }));
  await assertFails(updateDoc(doc(sa(), "adminAuditLog/e1"), { action: "x" }));
  await assertFails(deleteDoc(doc(sa(), "adminAuditLog/e1")));
});

test("audit log: the super admin adds lines only in their own name", async () => {
  await assertSucceeds(addDoc(collection(sa(), "adminAuditLog"), {
    action: "post.delete", actorUid: "sa", source: "client", at: serverTimestamp(),
  }));
  await assertFails(addDoc(collection(sa(), "adminAuditLog"), {
    action: "post.delete", actorUid: "owner", source: "client",
  }));
  await assertFails(addDoc(collection(sa(), "adminAuditLog"), {
    action: "user.update", actorUid: "sa", source: "server",
  }));
  await assertFails(addDoc(collection(owner(), "adminAuditLog"), {
    action: "x", actorUid: "owner", source: "client", gymId: "g1",
  }));
});

test("actor stamp: staff may only stamp their own uid", async () => {
  await assertSucceeds(updateDoc(doc(owner(), "users/p1"), {
    isActive: false, lastEditedBy: "owner", lastEditedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(owner(), "users/p1"), {
    isActive: true, lastEditedBy: "coach", lastEditedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(doc(coach(), "users/p1"), {
    isActive: true, lastEditedBy: "coach", lastEditedAt: serverTimestamp(),
  }));
  await assertFails(updateDoc(doc(coach(), "users/p1"), {
    lastEditedBy: "sa", lastEditedAt: serverTimestamp(),
  }));
  // A write without a stamp still works as before.
  await assertSucceeds(updateDoc(doc(owner(), "users/p1"), { firstName: "x" }));
});

test("the super admin's per-person switches are theirs alone", async () => {
  for (const f of ["communityBanned", "aiDisabled", "forceSignOutAt"]) {
    await assertFails(updateDoc(doc(owner(), "users/p1"), { [f]: true }), f);
    await assertFails(updateDoc(doc(coach(), "users/p1"), { [f]: true }), f);
    await assertFails(updateDoc(doc(player(), "users/p1"), { [f]: true }), f);
    await assertSucceeds(updateDoc(doc(sa(), "users/p1"), { [f]: true }), f);
  }
  await assertSucceeds(updateDoc(doc(sa(), "users/p1"), {
    communityBanned: false, aiDisabled: false,
  }));
  await assertFails(updateDoc(doc(owner(), "users/banned"), { communityBanned: false }));
});

test("a banned person can't post or comment; others can", async () => {
  const b = as("banned", "b@x.com");
  await assertFails(setDoc(doc(b, "communityPosts/bp"), { gymId: "g1", userId: "banned", content: "x" }));
  await assertSucceeds(setDoc(doc(player(), "communityPosts/pp"), { gymId: "g1", userId: "p1", content: "x" }));
  await assertFails(setDoc(doc(b, "communityPosts/pp/comments/c1"), { gymId: "g1", userId: "banned", content: "x" }));
  await assertSucceeds(setDoc(doc(owner(), "communityPosts/pp/comments/c2"), { gymId: "g1", userId: "owner", content: "x" }));
});

test("community switched off for the platform stops new posts", async () => {
  await assertSucceeds(setDoc(doc(sa(), "config/app"), { communityEnabled: false }));
  await assertFails(setDoc(doc(owner(), "communityPosts/op"), { gymId: "g1", userId: "owner", content: "x" }));
  await assertSucceeds(setDoc(doc(sa(), "config/app"), { communityEnabled: true }));
  await assertSucceeds(setDoc(doc(owner(), "communityPosts/op"), { gymId: "g1", userId: "owner", content: "x" }));
});

test("config/app is readable before sign-in, written by the super admin only", async () => {
  const anon = env.unauthenticatedContext().firestore();
  await assertSucceeds(getDoc(doc(anon, "config/app")));
  await assertFails(getDoc(doc(anon, "config/security")));
  await assertFails(setDoc(doc(owner(), "config/app"), { maintenance: true }));
  await assertSucceeds(setDoc(doc(sa(), "config/app"), { maintenance: false }));
});

test("an owner can't lift their gym's limits or un-archive it", async () => {
  await assertFails(updateDoc(doc(owner(), "gyms/g1"), { maxPlayers: 999 }));
  await assertFails(updateDoc(doc(owner(), "gyms/g1"), { archived: false }));
  await assertFails(updateDoc(doc(owner(), "gyms/g1"), { name: "x", lastEditedBy: "sa", lastEditedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(owner(), "gyms/g1"), { name: "x", lastEditedBy: "owner", lastEditedAt: serverTimestamp() }));
  await assertSucceeds(updateDoc(doc(sa(), "gyms/g1"), { maxPlayers: 50, archived: false }));
});
