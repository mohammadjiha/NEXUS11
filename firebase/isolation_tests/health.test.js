// Run: cd firebase/isolation_tests && npm install && npm run test:all   (needs Java for the emulator)
//
// Who may reach a player's training log (workoutHistory) and weekly check
// (weeklyReviews) — the records that hold pain, illness and effort answers.
// The player and the server write them; only the staff member the player
// is assigned to may read them (the project owner chose "his coach only"),
// which can be the club's owner or admin when they coach the player
// themselves; no other coach, no owner/admin for someone else's player, no
// other club and no other player may read or change them.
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
    await setDoc(doc(db, "users/pO"), user("pO", "player", "g1", { assignedCoachUid: "owner1" }));
    await setDoc(doc(db, "users/pO/workoutHistory/s1"), {
      userId: "pO", durationMinutes: 30, completedSets: 3, totalSets: 3,
      exercisesLog: [{ name: "Squat", sets: [{ kg: 40, reps: 8, pain: true }] }],
    });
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

test("the club owner and admin neither read nor change the log", async () => {
  for (const uid of ["owner1", "admin1"]) {
    const db = as(uid);
    await assertFails(getDoc(doc(db, LOG)));
    await assertFails(getDoc(doc(db, WEEK)));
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

// ── Deployment readiness (final review, item 04) ─────────────────────────────

test("an old player record with no assignedCoachUid: no coach or management reads the pain records, the player still does", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/pOld"), user("pOld", "player", "g1"));
    await setDoc(doc(db, "users/pOld/workoutHistory/s1"), {
      userId: "pOld", durationMinutes: 30, completedSets: 3, totalSets: 3,
      exercisesLog: [{ name: "Squat", sets: [{ kg: 40, reps: 8, pain: true }] }],
    });
    await setDoc(doc(db, "users/pOld/weeklyReviews/2026-11-09"), { painRegion: "back" });
  });
  for (const uid of ["coach1", "coach1b"]) {
    await assertFails(getDoc(doc(as(uid), "users/pOld/workoutHistory/s1")));
    await assertFails(getDoc(doc(as(uid), "users/pOld/weeklyReviews/2026-11-09")));
  }
  for (const uid of ["owner1", "admin1"]) {
    await assertFails(getDoc(doc(as(uid), "users/pOld/workoutHistory/s1")));
  }
  await assertSucceeds(getDoc(doc(as("pOld"), "users/pOld/workoutHistory/s1")));
});

test("an owner who coaches a player reads that player's log, read-only, and no one else's", async () => {
  const db = as("owner1");
  await assertSucceeds(getDoc(doc(db, "users/pO/workoutHistory/s1")));
  await assertFails(updateDoc(doc(db, "users/pO/workoutHistory/s1"), { "exercisesLog": [] }));
  await assertFails(deleteDoc(doc(db, "users/pO/workoutHistory/s1")));
  await assertFails(getDoc(doc(db, LOG)), "p1 is coach1's player");
  for (const uid of ["admin1", "coach1", "owner2"]) {
    await assertFails(getDoc(doc(as(uid), "users/pO/workoutHistory/s1")));
  }
});

test("a signed-out request reaches nothing", async () => {
  const db = env.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, LOG)));
  await assertFails(getDoc(doc(db, WEEK)));
  await assertFails(setDoc(doc(db, "users/p1/workoutHistory/x"), { userId: "p1" }));
});

test("a signed-in account with no club and no role reaches nothing", async () => {
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "users/stranger"), user("stranger", "player", ""));
  });
  const db = as("stranger");
  await assertFails(getDoc(doc(db, LOG)));
  await assertFails(getDoc(doc(db, WEEK)));
});

test("the player cannot write the coach's clearance or the specialist's return instructions on themselves", async () => {
  const db = as("p1");
  await assertFails(updateDoc(doc(db, "users/p1"), {
    "healthClearance.returnGuide": { ready: true, startPct: 100 },
  }));
  await assertFails(updateDoc(doc(db, "users/p1"), {
    healthClearance: { byUid: "p1", byName: "me" },
  }));
  // Their own answers (healed, assessed, the specialist's words as they tell them) are theirs.
  await assertSucceeds(updateDoc(doc(db, "users/p1"), {
    healthScreen: { answers: { injury: false }, healed: { injuries: ["knee_pain"], assessed: "yes", note: "light" } },
  }));
});

test("the assigned coach can enter the specialist's return instructions", async () => {
  await assertSucceeds(updateDoc(doc(as("coach1"), "users/p1"), {
    "healthClearance.returnGuide": { ready: false, note: "scan first" },
    "healthClearance.returnGuideBy": "Coach One",
  }));
});

// FINDING, not changed here (needs the owner's decision): any coach of the
// club may still update a player's document — the health check answers and
// the clearance included — and delete it, whether assigned or not. Kept as a
// test so the behaviour is visible; see docs/training/RULES_DEPLOY_PLAN.md.
test("FINDING: an unassigned coach of the same club can still write a player's clearance", async () => {
  await assertSucceeds(updateDoc(doc(as("coach1b"), "users/p1"), {
    "healthClearance.returnGuide": { ready: true, startPct: 100 },
  }));
});
