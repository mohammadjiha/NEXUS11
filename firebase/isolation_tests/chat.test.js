// Run: cd firebase/isolation_tests && npm install && npm run test:chat   (needs Java for the emulator)
//
// Private chats. The two people in a room — and nobody else — may read it,
// and only the owner/admin of the gym BOTH of them belong to (or a super
// admin) may clear it out. Regression tests for the player integration audit:
//   * an outsider who knew a chat id could add their uid to participants and
//     then read the messages;
//   * a coach from another gym could delete messages from a chat that was
//     not in their gym.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const {
  doc, setDoc, updateDoc, deleteDoc, getDoc, getDocs, collection, writeBatch, serverTimestamp, arrayUnion,
} = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-chat",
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

const CHAT = "p1_coach1"; // "<player>_<coach>", as the app names it

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/sa"), user("sa", "SuperAdmin", ""));
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/coach1b"), user("coach1b", "coach", "g1"));
    await setDoc(doc(db, "users/coach2"), user("coach2", "coach", "g2"));
    await setDoc(doc(db, "users/owner2"), user("owner2", "owner", "g2"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1", { assignedCoachUid: "coach1" }));
    await setDoc(doc(db, "users/p1b"), user("p1b", "player", "g1"));
    await setDoc(doc(db, "users/p1c"), user("p1c", "player", "g1"));
    await setDoc(doc(db, "users/p2"), user("p2", "player", "g2"));
    await setDoc(doc(db, "users/outsider"), user("outsider", "player", "g2"));
    await setDoc(doc(db, `chats/${CHAT}`), {
      id: CHAT, participants: ["p1", "coach1"], lastMessage: "hi",
    });
    await setDoc(doc(db, `chats/${CHAT}/messages/m1`), {
      id: "m1", senderId: "coach1", text: "private plan", timestamp: new Date().toISOString(),
    });
    await setDoc(doc(db, "buddies/p1_p1b"), { members: ["p1", "p1b"], status: "active", gymId: "g1" });
  });
});

const as = (uid) => env.authenticatedContext(uid, {
  email: `${uid}@x.com`, email_verified: true,
}).firestore();

// ── Finding 1: joining someone else's chat ───────────────────────────────

test("an outsider cannot read a chat or its messages", async () => {
  await assertFails(getDoc(doc(as("outsider"), `chats/${CHAT}`)));
  await assertFails(getDocs(collection(as("outsider"), `chats/${CHAT}/messages`)));
});

test("an outsider cannot add themselves to an existing chat", async () => {
  const db = as("outsider");
  await assertFails(updateDoc(doc(db, `chats/${CHAT}`), { participants: arrayUnion("outsider") }));
  await assertFails(updateDoc(doc(db, `chats/${CHAT}`), { participants: ["p1", "coach1", "outsider"] }));
  await assertFails(setDoc(doc(db, `chats/${CHAT}`),
    { participants: ["p1", "coach1", "outsider"] }, { merge: true }));
  // ...so the messages stay unreadable.
  await assertFails(getDocs(collection(db, `chats/${CHAT}/messages`)));
});

test("a same-gym player who is not in the chat cannot join it either", async () => {
  await assertFails(updateDoc(doc(as("p1c"), `chats/${CHAT}`), { participants: arrayUnion("p1c") }));
});

test("a participant cannot swap the other person out or add a third", async () => {
  await assertFails(updateDoc(doc(as("coach1"), `chats/${CHAT}`), { participants: ["coach1", "p1b"] }));
  await assertFails(updateDoc(doc(as("p1"), `chats/${CHAT}`), { participants: arrayUnion("p1c") }));
});

test("participants keep using the chat: send, mark read, reopen", async () => {
  const db = as("p1");
  // ChatRepository.sendMessage: message + chat metadata + notification, one batch.
  const b = writeBatch(db);
  b.set(doc(db, `chats/${CHAT}/messages/m2`), {
    id: "m2", senderId: "p1", text: "ok", timestamp: new Date().toISOString(),
  });
  b.set(doc(db, `chats/${CHAT}`), {
    id: CHAT, participants: ["p1", "coach1"], lastMessage: "ok",
    lastMessageTime: new Date().toISOString(), lastMessageAt: serverTimestamp(),
    participantNames: { p1: "P", coach1: "C" },
  }, { merge: true });
  await assertSucceeds(b.commit());
  // The other side writes the participants in the other order — still the same two people.
  await assertSucceeds(setDoc(doc(as("coach1"), `chats/${CHAT}`),
    { id: CHAT, participants: ["coach1", "p1"] }, { merge: true }));
  // markAsRead
  await assertSucceeds(setDoc(doc(as("coach1"), `chats/${CHAT}`), { unreadCounts: { coach1: 0 } }, { merge: true }));
  await assertSucceeds(getDocs(collection(as("coach1"), `chats/${CHAT}/messages`)));
});

test("new rooms: only between people who have a reason to talk", async () => {
  // Assigned coach ↔ player (either side may open it).
  await env.withSecurityRulesDisabled(async (c) => { await deleteDoc(doc(c.firestore(), `chats/${CHAT}`)); });
  await assertSucceeds(setDoc(doc(as("p1"), `chats/${CHAT}`), { id: CHAT, participants: ["p1", "coach1"] }));
  // An active buddy pair.
  await assertSucceeds(setDoc(doc(as("p1b"), "chats/p1_p1b"), { id: "p1_p1b", participants: ["p1b", "p1"] }));
  // Staff ↔ member of the same gym.
  await assertSucceeds(setDoc(doc(as("owner1"), "chats/p1c_owner1"), { participants: ["p1c", "owner1"] }));
  // A stranger from another gym cannot open a room with a player.
  await assertFails(setDoc(doc(as("outsider"), "chats/p1_outsider"), { participants: ["p1", "outsider"] }));
  // Two players with no buddy link cannot either.
  await assertFails(setDoc(doc(as("p1c"), "chats/p1b_p1c"), { participants: ["p1b", "p1c"] }));
  // A coach from another gym cannot open a room with a g1 player.
  await assertFails(setDoc(doc(as("coach2"), "chats/p1c_coach2"), { participants: ["p1c", "coach2"] }));
  // The id must name exactly the two participants.
  await assertFails(setDoc(doc(as("p1"), "chats/random-id"), { participants: ["p1", "coach1"] }));
  await assertFails(setDoc(doc(as("p1"), "chats/p1_coach1x"), { participants: ["p1", "coach1", "outsider"] }));
  // You cannot create a room for two other people.
  await assertFails(setDoc(doc(as("outsider"), "chats/p1_p1b"), { participants: ["p1", "p1b"] }));
});

// ── Finding 2: staff deleting outside their gym ─────────────────────────

test("a coach from another gym cannot delete a message or the chat", async () => {
  await assertFails(deleteDoc(doc(as("coach2"), `chats/${CHAT}/messages/m1`)));
  await assertFails(deleteDoc(doc(as("coach2"), `chats/${CHAT}`)));
  await assertFails(deleteDoc(doc(as("owner2"), `chats/${CHAT}/messages/m1`)));
  await assertFails(deleteDoc(doc(as("owner2"), `chats/${CHAT}`)));
});

test("a coach in the same gym who is not in the chat cannot delete it", async () => {
  await assertFails(deleteDoc(doc(as("coach1b"), `chats/${CHAT}/messages/m1`)));
  await assertFails(deleteDoc(doc(as("coach1b"), `chats/${CHAT}`)));
});

test("participants can clear their own conversation (messages first, chat last)", async () => {
  const db = as("coach1");
  await assertSucceeds(deleteDoc(doc(db, `chats/${CHAT}/messages/m1`)));
  await assertSucceeds(deleteDoc(doc(db, `chats/${CHAT}`)));
});

test("the owner of the gym both people belong to can moderate; a super admin can too", async () => {
  await assertSucceeds(deleteDoc(doc(as("owner1"), `chats/${CHAT}/messages/m1`)));
  await assertSucceeds(deleteDoc(doc(as("owner1"), `chats/${CHAT}`)));
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), `chats/${CHAT}`), { participants: ["p1", "coach1"] });
    await setDoc(doc(c.firestore(), `chats/${CHAT}/messages/m1`), { senderId: "p1", text: "x" });
  });
  await assertSucceeds(deleteDoc(doc(as("sa"), `chats/${CHAT}/messages/m1`)));
  await assertSucceeds(deleteDoc(doc(as("sa"), `chats/${CHAT}`)));
});

test("an owner cannot moderate a chat that reaches outside their gym", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "chats/p2_coach1"), { participants: ["p2", "coach1"] });
    await setDoc(doc(c.firestore(), "chats/p2_coach1/messages/m1"), { senderId: "p2", text: "x" });
  });
  await assertFails(deleteDoc(doc(as("owner1"), "chats/p2_coach1/messages/m1")));
  await assertFails(deleteDoc(doc(as("owner1"), "chats/p2_coach1")));
});
