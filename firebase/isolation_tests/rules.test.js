// Run: cd firebase/isolation_tests && npm install && npm test   (needs Java for the emulator)
//
// Two clubs, g1 and g2, each with an owner, a coach and players. Every test
// asks one question: can this person reach that data? A club must never see
// or change another club's people, and a player must never raise their own
// role, move gyms without an invite, or touch their money fields.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const { doc, setDoc, updateDoc, deleteDoc, getDoc } = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-isolation",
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
    await setDoc(doc(db, "users/sa"), user("sa", "SuperAdmin", ""));
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/owner2"), user("owner2", "owner", "g2"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/coach2"), user("coach2", "coach", "g2"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1",
      { firstName: "A", amountPaid: 20, amountRemaining: 30, totalAmount: 50, assignedCoachUid: "coach1" }));
    await setDoc(doc(db, "users/p1b"), user("p1b", "player", "g1"));
    await setDoc(doc(db, "users/p2"), user("p2", "player", "g2"));
    await setDoc(doc(db, "users/p1/credentials/current"), { password: "temp-123" });
    for (const g of ["g1", "g2"]) {
      await setDoc(doc(db, `gyms/${g}`), { name: g, ownerId: `owner${g.slice(1)}`, isActive: true });
    }
    await setDoc(doc(db, "gyms/g1/members/p1"), { uid: "p1", role: "player", gymId: "g1", email: "p1@x.com", status: "active" });
    await setDoc(doc(db, "gyms/g2/members/p2"), { uid: "p2", role: "player", gymId: "g2", email: "p2@x.com", status: "active" });
    await setDoc(doc(db, "gyms/g1/memberEmails/new@x.com"), { role: "player", status: "active" });
    await setDoc(doc(db, "accountRecovery/962790000001"), { gymId: "g1", uid: "p1", email: "p1@x.com" });
    await setDoc(doc(db, "diet_templates/t1"), { name: "Cut" });
  });
});

const as = (uid, opts = {}) => env.authenticatedContext(uid, {
  email: opts.email ?? `${uid}@x.com`, email_verified: opts.verified ?? true,
}).firestore();
const anon = () => env.unauthenticatedContext().firestore();

test("consumed recovery proofs cannot be forged, read, changed or deleted by any client", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "usedRecoveryProofs/used"), {uid: 'p1', gymId: 'g1'});
  });
  for (const uid of ['p1', 'coach1', 'owner1', 'sa']) {
    const db = as(uid);
    await assertFails(getDoc(doc(db, 'usedRecoveryProofs/used')));
    await assertFails(updateDoc(doc(db, 'usedRecoveryProofs/used'), {uid}));
    await assertFails(deleteDoc(doc(db, 'usedRecoveryProofs/used')));
    await assertFails(setDoc(doc(db, 'usedRecoveryProofs/new'), {uid, gymId: 'g1'}));
    await assertFails(setDoc(doc(db, 'usedRecoveryProofs/new/nested/proof'), {uid, gymId: 'g1'}));
  }
});

// ── Reading people ───────────────────────────────────────────────────────────

test("a player reads their own profile and no other player's", async () => {
  await assertSucceeds(getDoc(doc(as("p1"), "users/p1")));
  await assertFails(getDoc(doc(as("p1"), "users/p1b")));   // same club
  await assertFails(getDoc(doc(as("p1"), "users/p2")));    // other club
  await assertFails(getDoc(doc(anon(), "users/p1")));
});

test("a player reads their assigned coach, and no other staff", async () => {
  await assertSucceeds(getDoc(doc(as("p1"), "users/coach1")));
  await assertFails(getDoc(doc(as("p1"), "users/coach2")));
  await assertFails(getDoc(doc(as("p1"), "users/owner1")));
});

test("staff read their own club's people, never another club's", async () => {
  await assertSucceeds(getDoc(doc(as("coach1"), "users/p1")));
  await assertSucceeds(getDoc(doc(as("owner1"), "users/p1")));
  await assertFails(getDoc(doc(as("coach2"), "users/p1")));
  await assertFails(getDoc(doc(as("owner2"), "users/p1")));
  await assertSucceeds(getDoc(doc(as("sa"), "users/p1")));
});

test("a club's member list stays inside that club", async () => {
  await assertSucceeds(getDoc(doc(as("coach1"), "gyms/g1/members/p1")));
  await assertFails(getDoc(doc(as("coach2"), "gyms/g1/members/p1")));
  await assertFails(getDoc(doc(as("p2"), "gyms/g1/members/p1")));
});

// ── Changing people ──────────────────────────────────────────────────────────

test("staff can't change another club's player", async () => {
  await assertSucceeds(updateDoc(doc(as("coach1"), "users/p1"), { firstName: "B", updatedBy: "coach1" }));
  await assertFails(updateDoc(doc(as("coach2"), "users/p1"), { firstName: "B", updatedBy: "coach2" }));
  await assertFails(updateDoc(doc(as("owner2"), "users/p1"), { firstName: "B", updatedBy: "owner2" }));
  await assertFails(deleteDoc(doc(as("coach2"), "users/p1")));
  await assertFails(deleteDoc(doc(as("owner2"), "users/p1")));
});

test("an owner can't move their player into another club", async () => {
  await assertFails(updateDoc(doc(as("owner1"), "users/p1"), { gymId: "g2", updatedBy: "owner1" }));
});

test("a player edits their profile but never their role, club, coach or money", async () => {
  await assertSucceeds(updateDoc(doc(as("p1"), "users/p1"), { firstName: "Z" }));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { role: "coach" }));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { role: "owner" }));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { gymId: "g2" }));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { assignedCoachUid: "coach2" }));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { amountPaid: 50, amountRemaining: 0 }));
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { isActive: true, subscriptionEnd: new Date(2099, 0, 1) }));
});

test("a player can't join another club without its invite", async () => {
  await assertFails(updateDoc(doc(as("p1"), "users/p1"), { gymId: "g2", role: "player" }));
});

// ── Signing up ───────────────────────────────────────────────────────────────

test("sign-up needs a verified email that the club invited, for that role", async () => {
  const profile = (over = {}) => ({ uid: "new", email: "new@x.com", role: "player", gymId: "g1", ...over });
  // Not invited to g2.
  await assertFails(setDoc(doc(as("new", { email: "new@x.com" }), "users/new"), profile({ gymId: "g2" })));
  // Invited as a player, not as a coach.
  await assertFails(setDoc(doc(as("new", { email: "new@x.com" }), "users/new"), profile({ role: "coach" })));
  // Email not verified yet.
  await assertFails(setDoc(doc(as("new", { email: "new@x.com", verified: false }), "users/new"), profile()));
  // No club at all.
  await assertFails(setDoc(doc(as("new", { email: "new@x.com" }), "users/new"), profile({ gymId: "" })));
  // Someone else's uid.
  await assertFails(setDoc(doc(as("other", { email: "new@x.com" }), "users/new"), profile()));
  await assertSucceeds(setDoc(doc(as("new", { email: "new@x.com" }), "users/new"), profile()));
});

test("nobody signs up as super admin with another email", async () => {
  await assertFails(setDoc(doc(as("x", { email: "x@x.com" }), "users/x"),
    { uid: "x", email: "x@x.com", role: "SuperAdmin" }));
});

// ── Passwords and phone recovery ─────────────────────────────────────────────

test("a temporary password is readable only by its own club's staff", async () => {
  await assertSucceeds(getDoc(doc(as("coach1"), "users/p1/credentials/current")));
  await assertFails(getDoc(doc(as("coach2"), "users/p1/credentials/current")));
  await assertFails(getDoc(doc(as("p1b"), "users/p1/credentials/current")));
  // The player can't read or rewrite it, only delete it once they set a real one.
  await assertFails(getDoc(doc(as("p1"), "users/p1/credentials/current")));
  await assertFails(setDoc(doc(as("p1"), "users/p1/credentials/current"), { password: "x" }));
  await assertSucceeds(deleteDoc(doc(as("p1"), "users/p1/credentials/current")));
});

test("phone recovery records stay inside their club", async () => {
  await assertSucceeds(getDoc(doc(as("coach1"), "accountRecovery/962790000001")));
  await assertFails(getDoc(doc(as("coach2"), "accountRecovery/962790000001")));
  await assertFails(deleteDoc(doc(as("coach2"), "accountRecovery/962790000001")));
  await assertFails(getDoc(doc(as("p1"), "accountRecovery/962790000001")));
  // A number nobody has yet: staff of any club may check it is free.
  await assertSucceeds(getDoc(doc(as("coach2"), "accountRecovery/962790000099")));
  await assertFails(setDoc(doc(as("coach2"), "accountRecovery/962790000099"), { gymId: "g1", uid: "p1" }));
  await assertSucceeds(setDoc(doc(as("coach2"), "accountRecovery/962790000099"), { gymId: "g2", uid: "p2" }));
});

// ── Shared library ───────────────────────────────────────────────────────────

test("diet templates are read by all and written only by the super admin", async () => {
  await assertSucceeds(getDoc(doc(anon(), "diet_templates/t1")));
  await assertFails(setDoc(doc(as("p1"), "diet_templates/t2"), { name: "x" }));
  await assertFails(updateDoc(doc(as("coach1"), "diet_templates/t1"), { name: "x" }));
  await assertFails(deleteDoc(doc(as("owner1"), "diet_templates/t1")));
  await assertSucceeds(setDoc(doc(as("sa"), "diet_templates/t2"), { name: "Bulk" }));
});

// ── Subscriptions: the server-side gate behind the app's own lock screen ─────

const { Timestamp } = require("firebase/firestore");
const daysAgo = (n) => Timestamp.fromMillis(Date.now() - n * 86400000);

async function setPlayer(fields) {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "users/p1"), user("p1", "player", "g1", fields));
    await setDoc(doc(c.firestore(), "users/p1/metrics/m1"), { weight: 80 });
  });
}

test("an active subscription opens the player's own data", async () => {
  await setPlayer({ subscriptionEnd: daysAgo(-30) });
  await assertSucceeds(getDoc(doc(as("p1"), "users/p1/metrics/m1")));
});

test("an expired, suspended or frozen account is locked out of its data", async () => {
  // Ended two days ago (the server allows one day of grace).
  await setPlayer({ subscriptionEnd: daysAgo(2) });
  await assertFails(getDoc(doc(as("p1"), "users/p1/metrics/m1")));

  await setPlayer({ subscriptionEnd: daysAgo(-30), isActive: false });
  await assertFails(getDoc(doc(as("p1"), "users/p1/metrics/m1")));

  await setPlayer({ subscriptionEnd: daysAgo(-30), isFrozen: true, frozenAt: daysAgo(1), freezeDays: 7 });
  await assertFails(getDoc(doc(as("p1"), "users/p1/metrics/m1")));

  // A freeze with no length lasts until someone lifts it.
  await setPlayer({ subscriptionEnd: daysAgo(-30), isFrozen: true });
  await assertFails(getDoc(doc(as("p1"), "users/p1/metrics/m1")));
});

test("a freeze lifts by itself once its days are up, and the last day still counts", async () => {
  await setPlayer({ subscriptionEnd: daysAgo(-30), isFrozen: true, frozenAt: daysAgo(10), freezeDays: 7 });
  await assertSucceeds(getDoc(doc(as("p1"), "users/p1/metrics/m1")));
  // Ended a few hours ago: still inside the one-day grace.
  await setPlayer({ subscriptionEnd: Timestamp.fromMillis(Date.now() - 3 * 3600000) });
  await assertSucceeds(getDoc(doc(as("p1"), "users/p1/metrics/m1")));
});

test("a locked player's coach still reaches their data", async () => {
  await setPlayer({ subscriptionEnd: daysAgo(5) });
  await assertSucceeds(getDoc(doc(as("coach1"), "users/p1/metrics/m1")));
  await assertFails(getDoc(doc(as("coach2"), "users/p1/metrics/m1")));
});

test("chat outsiders cannot self-add or remove real participants", async () => {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), "chats/coach1_p1"), {participants: ["coach1", "p1"]});
    await setDoc(doc(c.firestore(), "chats/coach1_p1/messages/m"), {senderId: "p1", text: "private"});
  });
  await assertFails(updateDoc(doc(as("p2"), "chats/coach1_p1"), {participants: ["p2", "p1"]}));
  await assertFails(getDoc(doc(as("p2"), "chats/coach1_p1/messages/m")));
  await assertFails(updateDoc(doc(as("p1"), "chats/coach1_p1"), {participants: ["p1", "p2"]}));
  await assertSucceeds(updateDoc(doc(as("p1"), "chats/coach1_p1"), {participants: ["p1", "coach1"], unreadCounts: {p1: 0}}));
});

test("staff deletion is restricted to the conversation's gym", async () => {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), "chats/coach1_p1"), {participants: ["coach1", "p1"]});
    await setDoc(doc(c.firestore(), "chats/coach1_p1/messages/m"), {senderId: "p1"});
  });
  await assertFails(deleteDoc(doc(as("coach2"), "chats/coach1_p1/messages/m")));
  await assertFails(deleteDoc(doc(as("owner2"), "chats/coach1_p1")));
  await assertSucceeds(deleteDoc(doc(as("owner1"), "chats/coach1_p1/messages/m")));
});

test("new chat accepts same-gym staff and accepted buddies only", async () => {
  await assertSucceeds(setDoc(doc(as("p1"), "chats/coach1_p1"), {participants: ["coach1", "p1"]}));
  await assertFails(setDoc(doc(as("p1"), "chats/coach2_p1"), {participants: ["coach2", "p1"]}));
  await assertFails(setDoc(doc(as("p1"), "chats/p1_p1b"), {participants: ["p1", "p1b"]}));
  await env.withSecurityRulesDisabled(c => setDoc(doc(c.firestore(), "buddies/p1_p1b"),
    {members: ["p1", "p1b"], status: "active"}));
  await assertSucceeds(setDoc(doc(as("p1"), "chats/p1_p1b"), {participants: ["p1", "p1b"]}));
});

test("push devices are private, validated and independent", async () => {
  const {serverTimestamp} = require("firebase/firestore");
  const a = "a".repeat(32), b = "b".repeat(32);
  const data = () => ({token: "device-token", platform: "ios", updatedAt: serverTimestamp()});
  await assertSucceeds(setDoc(doc(as("p1"), `users/p1/pushDevices/${a}`), data()));
  await assertSucceeds(setDoc(doc(as("p1"), `users/p1/pushDevices/${b}`), data()));
  await assertFails(getDoc(doc(as("p2"), `users/p1/pushDevices/${a}`)));
  await assertFails(setDoc(doc(as("p2"), `users/p1/pushDevices/${a}`), data()));
  await assertFails(updateDoc(doc(as("p1"), `users/p1/pushDevices/${a}`), {token: 12}));
  await assertSucceeds(deleteDoc(doc(as("p1"), `users/p1/pushDevices/${a}`)));
  const remaining = await assertSucceeds(getDoc(doc(as("p1"), `users/p1/pushDevices/${b}`)));
  require("node:assert/strict").equal(remaining.exists(), true);
});

test("gymId catch-all cannot override private chat rules", async () => {
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), "chats/coach1_p1"), {participants: ["coach1", "p1"], gymId: "g1"});
    await setDoc(doc(c.firestore(), "chats/coach1_p1/messages/m"), {senderId: "p1", gymId: "g1"});
  });
  await assertFails(getDoc(doc(as("p1b"), "chats/coach1_p1")));
  await assertFails(getDoc(doc(as("p1b"), "chats/coach1_p1/messages/m")));
  await assertFails(updateDoc(doc(as("p1b"), "chats/coach1_p1"), {participants: ["p1b", "p1"]}));
  await assertFails(setDoc(doc(as("p1"), "chats/arbitrary"), {participants: ["p1", "p2"], gymId: "g1"}));
  await assertFails(updateDoc(doc(as("p1"), "chats/coach1_p1"), {lastMessageAt: null}));
});

test("first chat message and notification commit together; reply and receipts work", async () => {
  const {writeBatch, serverTimestamp} = require("firebase/firestore");
  const db = as("p1");
  const batch = writeBatch(db);
  batch.set(doc(db, "chats/coach1_p1"), {
    id: "coach1_p1", participants: ["p1", "coach1"],
    lastMessage: "Hello", lastMessageTime: new Date().toISOString(),
    lastMessageAt: serverTimestamp(), unreadCounts: {coach1: 1},
  });
  batch.set(doc(db, "chats/coach1_p1/messages/m"), {senderId: "p1", text: "Hello"});
  batch.set(doc(db, "users/coach1/notifications/chat"), {
    type: "chat", chatId: "coach1_p1", senderId: "p1", title: "Hi", body: "Hello",
  });
  await assertSucceeds(batch.commit());
  await assertSucceeds(getDoc(doc(as("coach1"), "chats/coach1_p1/messages/m")));
  await assertSucceeds(updateDoc(doc(as("coach1"), "chats/coach1_p1"), {
    participants: ["coach1", "p1"], unreadCounts: {coach1: 0},
  }));
});
