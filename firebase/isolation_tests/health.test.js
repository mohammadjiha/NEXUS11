// Run: cd firebase/isolation_tests && npm install && npm run test:all   (needs Java for the emulator)
//
// Who may reach a player's training log (workoutHistory) and weekly check
// (weeklyReviews) — the records that hold pain, illness and effort answers.
// The player and the server write them; the club's owner/admin and the
// player's assigned coach may read them; no other coach, no other club and
// no other player may read or change them.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const { doc, setDoc, updateDoc, deleteDoc, getDoc } = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-health",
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

const LOG = "users/p1/workoutHistory/s1";
const WEEK = "users/p1/weeklyReviews/2026-11-09";

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/sa"), user("sa", "SuperAdmin", ""));
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/admin1"), user("admin1", "admin", "g1"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/coach1b"), user("coach1b", "coach", "g1"));
    await setDoc(doc(db, "users/coach2"), user("coach2", "coach", "g2"));
    await setDoc(doc(db, "users/owner2"), user("owner2", "owner", "g2"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1", { assignedCoachUid: "coach1" }));
    await setDoc(doc(db, "users/p1b"), user("p1b", "player", "g1", { assignedCoachUid: "coach1" }));
    for (const g of ["g1", "g2"]) {
      await setDoc(doc(db, `gyms/${g}`), { name: g, ownerId: `owner${g.slice(1)}`, isActive: true });
    }
    await setDoc(doc(db, LOG), {
      userId: "p1", durationMinutes: 40, completedSets: 9, totalSets: 9,
      exercisesLog: [{ name: "Squat", painCheck: "mild", sets: [{ kg: 60, reps: 8, pain: true }] }],
    });
    await setDoc(doc(db, WEEK), { weekStart: "2026-11-09", painRegion: "knee", energy: 3 });
  });
});

const as = (uid) => env.authenticatedContext(uid, { email: `${uid}@x.com`, email_verified: true }).firestore();

test("the player reads their own training log and weekly check", async () => {
  await assertSucceeds(getDoc(doc(as("p1"), LOG)));
  await assertSucceeds(getDoc(doc(as("p1"), WEEK)));
});

test("the assigned coach reads the log and the weekly check, but cannot change or delete them", async () => {
  const db = as("coach1");
  await assertSucceeds(getDoc(doc(db, LOG)));
  await assertSucceeds(getDoc(doc(db, WEEK)));
  await assertFails(updateDoc(doc(db, LOG), { "exercisesLog": [] }));
  await assertFails(deleteDoc(doc(db, LOG)));
  await assertFails(setDoc(doc(db, "users/p1/workoutHistory/forged"), { userId: "p1" }));
  await assertFails(updateDoc(doc(db, WEEK), { painRegion: "" }));
});

test("a coach of the same club who is not assigned to the player cannot read or write the pain records", async () => {
  const db = as("coach1b");
  await assertFails(getDoc(doc(db, LOG)));
  await assertFails(getDoc(doc(db, WEEK)));
  await assertFails(updateDoc(doc(db, LOG), { "exercisesLog": [] }));
  await assertFails(deleteDoc(doc(db, LOG)));
});

test("the club owner and admin read the log, read-only", async () => {
  for (const uid of ["owner1", "admin1"]) {
    const db = as(uid);
    await assertSucceeds(getDoc(doc(db, LOG)));
    await assertSucceeds(getDoc(doc(db, WEEK)));
    await assertFails(updateDoc(doc(db, LOG), { "exercisesLog": [] }));
    await assertFails(deleteDoc(doc(db, LOG)));
  }
});

test("another club's staff and another player reach nothing", async () => {
  for (const uid of ["coach2", "owner2", "p1b"]) {
    const db = as(uid);
    await assertFails(getDoc(doc(db, LOG)));
    await assertFails(getDoc(doc(db, WEEK)));
    await assertFails(updateDoc(doc(db, LOG), { "exercisesLog": [] }));
  }
});

test("after reassignment, the old coach loses access and the new one gains it", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await updateDoc(doc(c.firestore(), "users/p1"), { assignedCoachUid: "coach1b" });
  });
  await assertFails(getDoc(doc(as("coach1"), LOG)));
  await assertSucceeds(getDoc(doc(as("coach1b"), LOG)));
});

test("the super admin keeps access", async () => {
  await assertSucceeds(getDoc(doc(as("sa"), LOG)));
  await assertSucceeds(getDoc(doc(as("sa"), WEEK)));
});
