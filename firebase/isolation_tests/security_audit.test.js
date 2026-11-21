// Run: cd firebase/isolation_tests && npm install && npm run test:audit   (needs Java for the emulator)
//
// Regression tests for the rules findings of the security-audit run
// (docs/SECURITY_AUDIT_SKILL.md). Each test is the attack that used to
// pass, plus the legitimate use next to it that must keep working.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const { doc, setDoc, updateDoc, getDoc } = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-audit",
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, "../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
});
test.after(async () => { await env.cleanup(); });

const user = (uid, role, gymId, x = {}) => ({
  uid, role, gymId, email: `${uid}@x.com`, emailVerified: true, isActive: true, ...x,
});

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1"));
    await setDoc(doc(db, "users/p1b"), user("p1b", "player", "g1"));
    await setDoc(doc(db, "users/p2"), user("p2", "player", "g2", { phone: "0790000002" }));
    for (const g of ["g1", "g2"]) await setDoc(doc(db, `gyms/${g}`), { name: g });
    await setDoc(doc(db, "gyms/g2/expenses/e1"), { amount: 500, gymId: "g2" });
    await setDoc(doc(db, "users/owner1/credentials/current"), { password: "owner-temp", gymId: "g1" });
    await setDoc(doc(db, "users/p1b/credentials/current"), { password: "player-temp", gymId: "g1" });
    await setDoc(doc(db, "shopOrders/o1"), { uid: "p1b", gymId: "g1", total: 10 });
    await setDoc(doc(db, "communityPosts/post2"), { userId: "p2", gymId: "g2", text: "hi" });
    await setDoc(doc(db, "communityPosts/post1"), { userId: "p1b", gymId: "g1", text: "hi" });
  });
});

const as = (uid) => env.authenticatedContext(uid, {
  email: `${uid}@x.com`, email_verified: true,
}).firestore();

// ── Nested catch-all: the gym is the path, not a field ───────────────────
test("a player cannot plant an invite in another gym by stamping their own gymId", async () => {
  const db = as("p1");
  await assertFails(setDoc(doc(db, "gyms/g2/memberEmails/p1@x.com"), { gymId: "g1", status: "active" }));
  await assertFails(updateDoc(doc(db, "users/p1"), { gymId: "g2", role: "owner" }));
  await assertFails(getDoc(doc(db, "gyms/g2/expenses/e1")));
});

test("a player cannot write any other gym subcollection by stamping their own gymId", async () => {
  const db = as("p1");
  await assertFails(setDoc(doc(db, "gyms/g2/plans/x"), { gymId: "g1", name: "free", price: 0 }));
  await assertFails(setDoc(doc(db, "gyms/g2/admin_notifications/x"), { gymId: "g1", text: "hi" }));
});

test("a player cannot invite themselves into their own gym with another role", async () => {
  const db = as("p1");
  await assertFails(setDoc(doc(db, "gyms/g1/memberEmails/p1@x.com"), { gymId: "g1", status: "active" }));
  await assertFails(setDoc(doc(db, "gyms/g1/plans/x"), { gymId: "g1", name: "free", price: 0 }));
});

test("the gym's owner still adds an invite and a plan", async () => {
  const db = as("owner1");
  await assertSucceeds(setDoc(doc(db, "gyms/g1/memberEmails/new@x.com"),
    { gymId: "g1", role: "player", status: "active", addedBy: "owner1" }));
  await assertSucceeds(setDoc(doc(db, "gyms/g1/plans/monthly"), { gymId: "g1", name: "Monthly", price: 30 }));
});

// ── Root catch-all: a gymId must not widen collections with their own rules
test("a gym member cannot read another member's shop order through the catch-all", async () => {
  await assertFails(getDoc(doc(as("p1"), "shopOrders/o1")));
  await assertSucceeds(getDoc(doc(as("p1b"), "shopOrders/o1")));
});

test("a gym member cannot write platform catalogs or invoices by stamping a gymId", async () => {
  const db = as("p1");
  await assertFails(setDoc(doc(db, "shopProducts/x"), { gymId: "g1", name: "free", price: 0 }));
  await assertFails(setDoc(doc(db, "shopOrders/x"), { gymId: "g1", uid: "p1", total: 0 }));
  await assertFails(setDoc(doc(db, "commissionInvoices/x"), { gymId: "g1", amount: 0 }));
  await assertFails(setDoc(doc(db, "resources/x"), { gymId: "g1", title: "x" }));
  await assertFails(setDoc(doc(db, "geminiRateLimits/p1"), { gymId: "g1", count: 0 }));
});

// ── Staff temporary passwords ────────────────────────────────────────────
test("a coach cannot read the owner's temporary password, only a player's", async () => {
  const db = as("coach1");
  await assertFails(getDoc(doc(db, "users/owner1/credentials/current")));
  await assertSucceeds(getDoc(doc(db, "users/p1b/credentials/current")));
});

test("the owner still reads a member's temporary password", async () => {
  await assertSucceeds(getDoc(doc(as("owner1"), "users/p1b/credentials/current")));
});

// ── Community comments stay in the post's gym ────────────────────────────
test("a player cannot comment under another gym's post", async () => {
  const db = as("p1");
  await assertFails(setDoc(doc(db, "communityPosts/post2/comments/c1"),
    { userId: "p1", gymId: "g1", text: "hi", userName: "x" }));
  await assertSucceeds(setDoc(doc(db, "communityPosts/post1/comments/c1"),
    { userId: "p1", gymId: "g1", text: "hi", userName: "x" }));
});

// ── Commission credit is the server's to move ─────────────────────────────
test("staff cannot write commission credit or what a refund is computed from", async () => {
  const owner = as("owner1");
  await assertFails(updateDoc(doc(owner, "users/owner1"), { commissionCredit: 1000 }));
  await assertFails(updateDoc(doc(owner, "users/p1b"), { commissionPaid: 1000 }));
  await assertFails(updateDoc(doc(owner, "users/p1b"), { commissionCreditGrantedAt: null }));
  await assertFails(setDoc(doc(owner, "users/newp"),
    user("newp", "player", "g1", { commissionPaid: 1000 })));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { commissionCredit: 1000 }));
  // Ordinary staff edits still pass.
  await assertSucceeds(updateDoc(doc(owner, "users/p1b"), { firstName: "B" }));
  await assertSucceeds(setDoc(doc(owner, "users/newp2"), user("newp2", "player", "g1")));
});

// ── A phone typed on one's own account is stamped ─────────────────────────
test("changing one's own phone must stamp phoneSelfSetAt; staff edits need not", async () => {
  const { serverTimestamp } = require("firebase/firestore");
  const p1 = as("p1");
  await assertFails(updateDoc(doc(p1, "users/p1"), { phone: "+962790000111" }));
  await assertSucceeds(updateDoc(doc(p1, "users/p1"),
    { phone: "+962790000111", phoneSelfSetAt: serverTimestamp() }));
  await assertFails(updateDoc(doc(as("owner1"), "users/owner1"), { phone: "+962790000222" }));
  await assertSucceeds(updateDoc(doc(as("owner1"), "users/p1b"), { phone: "+962790000333" }));
  // Other self edits are untouched.
  await assertSucceeds(updateDoc(doc(p1, "users/p1"), { firstName: "P" }));
});
