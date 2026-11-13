// Run: cd firebase/isolation_tests && npm install && npm run test:attendance   (needs Java)
//
// Automatic attendance (functions/attendance.js). The server is the only
// writer of attendance; the phone cannot add, change or delete a record.
// Each person reads their own; the club's owner/admin reads the club; a coach
// never sees another coach's; no club sees another club's.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const {
  doc, setDoc, updateDoc, deleteDoc, getDoc, getDocs, collection, query, where,
} = require("firebase/firestore");

let env;
test.before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-attendance",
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
const session = (uid) => ({
  userId: uid, gymId: "g1", role: "coach", dateKey: "2026-11-14",
  entryDetectedAt: 1, entryConfirmedAt: 2, status: "closed",
});

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/owner2"), user("owner2", "owner", "g2"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/coach1b"), user("coach1b", "coach", "g1"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1"));
    await setDoc(doc(db, "gyms/g1/coachShifts/coach1"), { schedule: { 6: [{ start: "08:00", end: "16:00" }] } });
    await setDoc(doc(db, "gyms/g1/coachShifts/coach1b"), { schedule: {} });
    for (const u of ["coach1", "coach1b"]) {
      await setDoc(doc(db, `gyms/g1/attendanceSessions/${u}_1`), session(u));
      await setDoc(doc(db, `gyms/g1/attendanceDays/${u}_2026-11-14`), { ...session(u), presenceMin: 60 });
      await setDoc(doc(db, `gyms/g1/presenceState/${u}`), { uid: u, gymId: "g1", phase: "Inside" });
    }
    await setDoc(doc(db, "gyms/g1/attendanceCorrections/c1"), { gymId: "g1", userId: "coach1", field: "exitDetectedAt" });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();

test("18. a coach reads only their own records and cannot add, change or delete any", async () => {
  const db = as("coach1");
  await assertSucceeds(getDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1")));
  await assertSucceeds(getDoc(doc(db, "gyms/g1/attendanceDays/coach1_2026-11-14")));
  await assertSucceeds(getDoc(doc(db, "gyms/g1/presenceState/coach1")));
  await assertSucceeds(getDocs(query(collection(db, "gyms/g1/attendanceDays"), where("userId", "==", "coach1"))));
  await assertSucceeds(getDoc(doc(db, "gyms/g1/coachShifts/coach1")));

  await assertFails(updateDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1"), { entryDetectedAt: 0 }));
  await assertFails(deleteDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1")));
  await assertFails(setDoc(doc(db, "gyms/g1/attendanceSessions/coach1_2"), session("coach1")));
  await assertFails(updateDoc(doc(db, "gyms/g1/attendanceDays/coach1_2026-11-14"), { presenceMin: 600 }));
  await assertFails(setDoc(doc(db, "gyms/g1/presenceState/coach1"), { phase: "Inside", gymId: "g1" }));
  await assertFails(setDoc(doc(db, "gyms/g1/coachShifts/coach1"), { schedule: {} }));
  await assertFails(getDoc(doc(db, "gyms/g1/attendanceCorrections/c1")));
});

test("a coach cannot see another coach's records", async () => {
  const db = as("coach1");
  await assertFails(getDoc(doc(db, "gyms/g1/attendanceSessions/coach1b_1")));
  await assertFails(getDoc(doc(db, "gyms/g1/attendanceDays/coach1b_2026-11-14")));
  await assertFails(getDoc(doc(db, "gyms/g1/presenceState/coach1b")));
  await assertFails(getDoc(doc(db, "gyms/g1/coachShifts/coach1b")));
  await assertFails(getDocs(query(collection(db, "gyms/g1/attendanceDays"), where("dateKey", "==", "2026-11-14"))));
});

test("a player of the same gym cannot reach staff attendance", async () => {
  const db = as("p1");
  await assertFails(getDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1")));
  await assertFails(updateDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1"), { status: "x" }));
  await assertFails(deleteDoc(doc(db, "gyms/g1/attendanceDays/coach1_2026-11-14")));
});

test("the owner reads the whole club, sets hours, but cannot edit records directly", async () => {
  const db = as("owner1");
  await assertSucceeds(getDocs(query(collection(db, "gyms/g1/attendanceDays"), where("dateKey", "==", "2026-11-14"))));
  await assertSucceeds(getDocs(collection(db, "gyms/g1/presenceState")));
  await assertSucceeds(getDoc(doc(db, "gyms/g1/attendanceCorrections/c1")));
  await assertSucceeds(setDoc(doc(db, "gyms/g1/coachShifts/coach1b"), { schedule: { 6: [{ start: "14:00", end: "22:00" }] } }));
  // Corrections go through correctAttendance (audited), never a direct edit.
  await assertFails(updateDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1"), { exitDetectedAt: 5 }));
  await assertFails(deleteDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1")));
  await assertFails(setDoc(doc(db, "gyms/g1/attendanceCorrections/c2"), { gymId: "g1" }));
});

test("19. another club's owner sees nothing and changes nothing", async () => {
  const db = as("owner2");
  await assertFails(getDocs(query(collection(db, "gyms/g1/attendanceDays"), where("dateKey", "==", "2026-11-14"))));
  await assertFails(getDoc(doc(db, "gyms/g1/attendanceSessions/coach1_1")));
  await assertFails(getDocs(collection(db, "gyms/g1/presenceState")));
  await assertFails(setDoc(doc(db, "gyms/g1/coachShifts/coach1b"), { schedule: {} }));
});

test('opening hours and gym location remain administration-only even with forged gymId', async () => {
  const {serverTimestamp} = require('firebase/firestore');
  const path = 'gyms/g1/attendanceConfig/openingHours';
  const hours = uid => ({schedule: {'1': [{start:'08:00',end:'22:00'}]}, updatedBy: uid, updatedAt: serverTimestamp()});
  await assertSucceeds(setDoc(doc(as('owner1'), path), hours('owner1')));
  await assertSucceeds(getDoc(doc(as('p1'), path)));
  for (const uid of ['coach1','p1','owner2']) {
    await assertFails(setDoc(doc(as(uid), path), {...hours(uid), gymId: uid === 'owner2' ? 'g2' : 'g1'}));
    await assertFails(setDoc(doc(as(uid), 'gyms/g1'), {gymId: uid === 'owner2' ? 'g2' : 'g1', spotGeo:{lat:0,lng:0}}));
  }
  await assertFails(setDoc(doc(as('p1'), 'gyms/g1/visits/p1_2026-11-14'), {uid:'p1',gymId:'g1',dateKey:'2026-11-14',firstSeenAt:serverTimestamp(),lastSeenAt:serverTimestamp()}));
});

test('opening hours reject malformed times, forged updater and oversized days on create/update', async () => {
  const {serverTimestamp} = require('firebase/firestore');
  const ref = doc(as('owner1'), 'gyms/g1/attendanceConfig/openingHours');
  const valid = {schedule:{'1':[{start:'08:00',end:'20:00'}]},updatedBy:'owner1',updatedAt:serverTimestamp()};
  await assertFails(setDoc(ref, {...valid, schedule:{'1':[{start:'28:00',end:'20:00'}]}}));
  await assertSucceeds(setDoc(ref,valid));
  await assertFails(updateDoc(ref, {updatedBy:'owner2'}));
  await assertFails(updateDoc(ref, {schedule:{'1':Array(5).fill({start:'08:00',end:'20:00'})},updatedAt:serverTimestamp()}));
});

test('admin and superadmin set schedules; maximum opening-hours document is accepted', async () => {
  const {serverTimestamp} = require('firebase/firestore');
  await env.withSecurityRulesDisabled(async c => {
    await setDoc(doc(c.firestore(), 'users/a1'), user('a1','admin','g1'));
    await setDoc(doc(c.firestore(), 'users/sa'), user('sa','super_admin',null));
  });
  const schedule = Object.fromEntries([1,2,3,4,5,6,7].map(d => [d, [
    {start:'01:00',end:'02:00'},{start:'03:00',end:'04:00'}
  ]]));
  for (const uid of ['a1','sa']) {
    await assertSucceeds(setDoc(doc(as(uid),'gyms/g1/attendanceConfig/openingHours'), {schedule,updatedBy:uid,updatedAt:serverTimestamp()}));
    await assertSucceeds(setDoc(doc(as(uid),'gyms/g1/coachShifts/coach1'), {schedule}));
  }
});
