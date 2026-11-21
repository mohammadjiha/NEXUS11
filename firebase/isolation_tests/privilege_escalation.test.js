// Run: cd firebase/isolation_tests && npm install && npm run test:roles   (needs Java for the emulator)
//
// Nobody at a club can make anyone a super admin, a kitchen ("vendor") or any
// other platform role. isSuperAdmin() and the Cloud Functions trust the
// `role` field on users/{uid}, so a club that can write "super_admin" there
// owns the whole platform: every club's players, money, broadcasts.
//
// The security audit (find, then try to disprove) confirmed four routes that
// were open before this file existed:
//   1. an owner/admin sets their OWN role to super_admin;
//   2. a coach sets a player's role to super_admin (or owner);
//   3. a coach rewrites an existing invite (memberEmails) to role super_admin,
//      then the invited account "joins" with that role;
//   4. an owner/admin writes an invite for role super_admin and a new account
//      signs up with it.
// The roles a club can hand out are player, coach, admin and owner.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const { doc, setDoc, updateDoc, writeBatch, serverTimestamp } = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-roles",
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, "../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
});
test.after(async () => { await env.cleanup(); });

const user = (uid, role, gymId, extra = {}) => ({
  uid, role, gymId, email: `${uid}@x.com`, emailVerified: true, isActive: true, ...extra,
});

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/admin1"), user("admin1", "admin", "g1"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1", { assignedCoachUid: "coach1" }));
    await setDoc(doc(db, "gyms/g1"), { name: "g1", ownerId: "owner1", isActive: true });
    await setDoc(doc(db, "gyms/g1/members/p1"),
      { uid: "p1", role: "player", gymId: "g1", email: "p1@x.com", status: "active" });
    await setDoc(doc(db, "gyms/g1/members/coach1"),
      { uid: "coach1", role: "coach", gymId: "g1", email: "coach1@x.com", status: "active" });
    await setDoc(doc(db, "gyms/g1/memberEmails/p1@x.com"), { role: "player", status: "active" });
    await setDoc(doc(db, "gyms/g1/memberEmails/coach1@x.com"), { role: "coach", status: "active" });
  });
});

const as = (uid) => env.authenticatedContext(uid, {
  email: `${uid}@x.com`, email_verified: true,
}).firestore();

const PLATFORM_ROLES = ["super_admin", "SuperAdmin", "superadmin", "dev", "vendor"];

// ── Route 1: a club's owner or admin crowns themselves ──────────────────────

test("an owner or admin cannot give themselves a platform role", async () => {
  for (const uid of ["owner1", "admin1"]) {
    for (const role of PLATFORM_ROLES) {
      await assertFails(updateDoc(doc(as(uid), `users/${uid}`), { role }));
    }
  }
});

test("an owner or admin cannot give anyone in their club a platform role", async () => {
  for (const role of PLATFORM_ROLES) {
    await assertFails(updateDoc(doc(as("owner1"), "users/p1"), { role }));
    await assertFails(updateDoc(doc(as("admin1"), "users/coach1"), { role }));
  }
});

test("an owner still changes roles inside the club, as the app does", async () => {
  // AdminRepository.updateMemberRole(): users + members + memberEmails in one batch.
  for (const role of ["coach", "admin", "player"]) {
    const db = as("owner1");
    const b = writeBatch(db);
    b.update(doc(db, "users/p1"), { role, updatedAt: serverTimestamp(), lastEditedBy: "owner1" });
    b.update(doc(db, "gyms/g1/members/p1"), { role, updatedAt: serverTimestamp() });
    b.set(doc(db, "gyms/g1/memberEmails/p1@x.com"), { role, updatedAt: serverTimestamp() }, { merge: true });
    await assertSucceeds(b.commit());
  }
});

// ── Route 2: a coach promotes a player ──────────────────────────────────────

test("a coach cannot change a player's role", async () => {
  for (const role of [...PLATFORM_ROLES, "owner", "admin", "coach"]) {
    await assertFails(updateDoc(doc(as("coach1"), "users/p1"), { role }));
    await assertFails(updateDoc(doc(as("coach1"), "gyms/g1/members/p1"), { role }));
  }
});

test("a coach still edits a player's profile", async () => {
  await assertSucceeds(updateDoc(doc(as("coach1"), "users/p1"), { firstName: "Sami", role: "player" }));
  await assertSucceeds(updateDoc(doc(as("coach1"), "gyms/g1/members/p1"), { displayName: "Sami" }));
});

// ── Route 3: a coach rewrites an invite, then the account "joins" with it ───

test("a coach cannot rewrite an invite's role", async () => {
  for (const role of [...PLATFORM_ROLES, "owner", "admin", "coach"]) {
    await assertFails(updateDoc(doc(as("coach1"), "gyms/g1/memberEmails/p1@x.com"), { role }));
  }
  // Their own invite included — that was the coach's road to super admin.
  await assertFails(updateDoc(doc(as("coach1"), "gyms/g1/memberEmails/coach1@x.com"),
    { role: "super_admin" }));
});

test("a coach still edits a player's invite details", async () => {
  await assertSucceeds(updateDoc(doc(as("coach1"), "gyms/g1/memberEmails/p1@x.com"),
    { firstName: "Sami", phone: "0790000000" }));
});

test("even with a forged invite, nobody joins with a platform role", async () => {
  // An invite that already says super_admin (written before this fix).
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "gyms/g1/memberEmails/p1@x.com"), { role: "super_admin", status: "active" });
    await setDoc(doc(c.firestore(), "gyms/g1/memberEmails/new@x.com"), { role: "super_admin", status: "active" });
  });
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { gymId: "g1", role: "super_admin" }));
  await assertFails(setDoc(doc(as("new"), "users/new"),
    { uid: "new", email: "new@x.com", role: "super_admin", gymId: "g1" }));
  await assertFails(setDoc(doc(as("new"), "gyms/g1/members/new"),
    { uid: "new", email: "new@x.com", role: "super_admin", gymId: "g1" }));
});

// ── Route 4: an owner invites a super admin ─────────────────────────────────

test("an owner or admin cannot invite anyone as a platform role", async () => {
  for (const role of PLATFORM_ROLES) {
    await assertFails(setDoc(doc(as("owner1"), "gyms/g1/memberEmails/evil@x.com"),
      { role, status: "active", addedBy: "owner1" }));
    await assertFails(updateDoc(doc(as("admin1"), "gyms/g1/memberEmails/p1@x.com"), { role }));
  }
});

test("an owner still invites players, coaches and admins, and they sign up", async () => {
  for (const role of ["player", "coach", "admin"]) {
    await assertSucceeds(setDoc(doc(as("owner1"), `gyms/g1/memberEmails/${role}new@x.com`),
      { role, status: "active", addedBy: "owner1", firstName: "", lastName: "", phone: "", notes: "" }));
  }
  await assertSucceeds(setDoc(doc(as("coachnew"), "users/coachnew"),
    { uid: "coachnew", email: "coachnew@x.com", role: "coach", gymId: "g1" }));
});

test("a coach still invites a player", async () => {
  await assertSucceeds(setDoc(doc(as("coach1"), "gyms/g1/memberEmails/kid@x.com"),
    { role: "player", status: "active", addedBy: "coach1" }));
});
