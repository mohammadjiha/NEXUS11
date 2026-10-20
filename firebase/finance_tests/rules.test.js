// Run: cd firebase/finance_tests && npm install && npm test   (needs Java for the emulator)
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const {
  doc, setDoc, updateDoc, deleteDoc, getDoc, writeBatch, serverTimestamp,
} = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-finance",
    firestore: {
      rules: fs.readFileSync(path.join(__dirname, "../firestore.rules"), "utf8"),
      host: "127.0.0.1",
      port: 8080,
    },
  });
});
test.after(async () => { await env.cleanup(); });

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/owner"), { uid: "owner", role: "owner", gymId: "g1", email: "o@x.com", isActive: true });
    await setDoc(doc(db, "users/coach"), { uid: "coach", role: "coach", gymId: "g1", email: "c@x.com", isActive: true });
    await setDoc(doc(db, "users/coach2"), { uid: "coach2", role: "coach", gymId: "g2", email: "c2@x.com", isActive: true });
    await setDoc(doc(db, "users/p1"), {
      uid: "p1", role: "player", gymId: "g1", email: "p1@x.com", isActive: true,
      totalAmount: 50, amountPaid: 20, amountRemaining: 30, discountAmount: 0,
    });
    await setDoc(doc(db, "users/p1/payments/old"), {
      gymId: "g1", playerUid: "p1", registeredBy: "owner", amount: 20, type: "subscription",
    });
    await setDoc(doc(db, "gyms/g1"), { name: "Gym", ownerId: "owner", isActive: true });
    await setDoc(doc(db, "gyms/g1/members/p1"), {
      uid: "p1", role: "player", gymId: "g1", email: "p1@x.com", status: "active",
    });
    await setDoc(doc(db, "gyms/g1/memberEmails/p1@x.com"), { role: "player", status: "active" });
  });
});

const as = (uid, email) => env.authenticatedContext(uid, { email, email_verified: true }).firestore();
const owner = () => as("owner", "o@x.com");
const coach = () => as("coach", "c@x.com");
const coach2 = () => as("coach2", "c2@x.com");
const player = () => as("p1", "p1@x.com");

const row = (over = {}) => ({
  gymId: "g1", playerUid: "p1", registeredBy: "coach", amount: 10, type: "subscription",
  paymentDate: serverTimestamp(), createdAt: serverTimestamp(), ...over,
});

test("a coach's payment must be for their own gym, this player, in their name", async () => {
  await assertSucceeds(setDoc(doc(coach(), "users/p1/payments/a"), row()));
  // Another gym's id — would land in that gym's revenue.
  await assertFails(setDoc(doc(coach(), "users/p1/payments/b"), row({ gymId: "g2" })));
  await assertFails(setDoc(doc(coach(), "users/p1/payments/c"), row({ registeredBy: "owner" })));
  await assertFails(setDoc(doc(coach(), "users/p1/payments/d"), row({ playerUid: "p2" })));
  await assertFails(setDoc(doc(coach(), "users/p1/payments/e"), row({ amount: "10" })));
  await assertFails(setDoc(doc(coach(), "users/p1/payments/f"), row({ amount: -5 })));
  await assertSucceeds(setDoc(doc(coach(), "users/p1/payments/g"), row({ amount: -5, type: "adjustment" })));
  // A coach of another gym can't write here at all.
  await assertFails(setDoc(doc(coach2(), "users/p1/payments/h"), row({ gymId: "g2", registeredBy: "coach2" })));
});

test("only the owner/admin edits or deletes a payment", async () => {
  await assertFails(deleteDoc(doc(coach(), "users/p1/payments/old")));
  await assertFails(updateDoc(doc(coach(), "users/p1/payments/old"), { amount: 999 }));
  await assertSucceeds(updateDoc(doc(owner(), "users/p1/payments/old"), { amount: 25 }));
  await assertFails(updateDoc(doc(owner(), "users/p1/payments/old"), { gymId: "g2" }));
  await assertSucceeds(deleteDoc(doc(owner(), "users/p1/payments/old")));
});

test("a coach can't move a player's money without a ledger row", async () => {
  await assertFails(updateDoc(doc(coach(), "users/p1"), { amountPaid: 50, amountRemaining: 0 }));
  await assertFails(updateDoc(doc(coach(), "users/p1"), { amountRemaining: 0 }));
  await assertFails(updateDoc(doc(coach(), "users/p1"), { totalAmount: 1 }));
  // Pointing at a row that already existed doesn't count.
  await assertFails(updateDoc(doc(coach(), "users/p1"), { amountPaid: 50, lastPaymentId: "old" }));
  // Non-money edits still go through.
  await assertSucceeds(updateDoc(doc(coach(), "users/p1"), { firstName: "Ali" }));
});

test("a coach's money change with its ledger row in the same batch goes through", async () => {
  const db = coach();
  const b = writeBatch(db);
  b.update(doc(db, "users/p1"), { amountPaid: 50, amountRemaining: 0, lastPaymentId: "new1" });
  b.set(doc(db, "users/p1/payments/new1"), row({ amount: 30 }));
  await assertSucceeds(b.commit());

  // The row must be the writer's own.
  const db2 = coach();
  const b2 = writeBatch(db2);
  b2.update(doc(db2, "users/p1"), { amountPaid: 60, lastPaymentId: "new2" });
  b2.set(doc(db2, "users/p1/payments/new2"), row({ amount: 10, registeredBy: "owner" }));
  await assertFails(b2.commit());
});

test("the owner edits the money directly", async () => {
  await assertSucceeds(updateDoc(doc(owner(), "users/p1"), {
    amountPaid: 50, amountRemaining: 0, lastEditedBy: "owner", lastEditedAt: serverTimestamp(),
  }));
});

test("a player can't mark themselves paid — not on users, not on members", async () => {
  await assertFails(updateDoc(doc(player(), "users/p1"), { amountPaid: 50, amountRemaining: 0 }));
  await assertFails(setDoc(doc(player(), "users/p1/payments/x"), row({ registeredBy: "p1" })));
  await assertFails(updateDoc(doc(player(), "gyms/g1/members/p1"), { amountRemaining: 0 }));
  // Their own non-money member fields still save.
  await assertSucceeds(updateDoc(doc(player(), "gyms/g1/members/p1"), { displayName: "Ali" }));
  await assertSucceeds(getDoc(doc(player(), "users/p1/payments/old")));
});

test("the gym's expenses are the owner's — not every member's", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "gyms/g1/expenses/e1"), {
      gymId: "g1", category: "rent", amount: 300, date: serverTimestamp(),
    });
  });
  await assertSucceeds(getDoc(doc(owner(), "gyms/g1/expenses/e1")));
  await assertSucceeds(setDoc(doc(owner(), "gyms/g1/expenses/e2"), { gymId: "g1", amount: 5 }));
  await assertFails(getDoc(doc(player(), "gyms/g1/expenses/e1")));
  await assertFails(updateDoc(doc(player(), "gyms/g1/expenses/e1"), { amount: 1 }));
  await assertFails(deleteDoc(doc(player(), "gyms/g1/expenses/e1")));
  await assertFails(setDoc(doc(player(), "gyms/g1/expenses/e3"), { gymId: "g1", amount: 5 }));
  await assertFails(getDoc(doc(coach(), "gyms/g1/expenses/e1")));
});

test("a player can't edit another member's record", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "gyms/g1/members/p2"), {
      uid: "p2", role: "player", gymId: "g1", email: "p2@x.com", status: "active", amountRemaining: 40,
    });
  });
  await assertFails(updateDoc(doc(player(), "gyms/g1/members/p2"), { amountRemaining: 0 }));
  await assertFails(deleteDoc(doc(player(), "gyms/g1/members/p2")));
  await assertSucceeds(getDoc(doc(player(), "gyms/g1/members/p2")));
  // Staff keep their own routes.
  await assertSucceeds(updateDoc(doc(coach(), "gyms/g1/members/p2"), { displayName: "Sami" }));
  await assertSucceeds(updateDoc(doc(owner(), "gyms/g1/members/p2"), { status: "suspended" }));
});

test("the same-gym catch-all still covers everything else under a gym", async () => {
  // gyms/{g}/someOtherThing has no rule of its own — it rides the catch-all.
  await assertSucceeds(setDoc(doc(player(), "gyms/g1/misc/x"), { gymId: "g1", v: 1 }));
  await assertSucceeds(updateDoc(doc(player(), "gyms/g1/misc/x"), { v: 2 }));
  await assertFails(setDoc(doc(player(), "gyms/g1/misc/y"), { gymId: "g2", v: 1 }));
});
