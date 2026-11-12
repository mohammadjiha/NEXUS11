// Run: cd firebase/isolation_tests && npm install && npm run test:attendance   (needs Java)
//
// Coach attendance: the coach writes only their own day, only with server
// times, checks out once; the owner reads and sets hours; nobody else can.
const fs = require("fs");
const path = require("path");
const test = require("node:test");
const { initializeTestEnvironment, assertSucceeds, assertFails } = require("@firebase/rules-unit-testing");
const {
  doc, setDoc, updateDoc, getDoc, getDocs, collection, query, where, serverTimestamp, Timestamp,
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

test.beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, "users/owner1"), user("owner1", "owner", "g1"));
    await setDoc(doc(db, "users/owner2"), user("owner2", "owner", "g2"));
    await setDoc(doc(db, "users/coach1"), user("coach1", "coach", "g1"));
    await setDoc(doc(db, "users/coach1b"), user("coach1b", "coach", "g1"));
    await setDoc(doc(db, "users/p1"), user("p1", "player", "g1"));
    await setDoc(doc(db, "gyms/g1/coachShifts/coach1"), { start: "09:00", end: "17:00", days: [] });
    await setDoc(doc(db, "gyms/g1/coachAttendance/coach1b_2026-11-11"), {
      coachUid: "coach1b", coachName: "B", dateKey: "2026-11-11", checkInAt: Timestamp.now(),
    });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const DAY = "2026-11-12";
const checkIn = (extra = {}) => ({
  coachUid: "coach1", coachName: "Sami", dateKey: DAY, checkInAt: serverTimestamp(),
  checkInDistance: 20, shiftStart: "09:00", shiftEnd: "17:00", tzOffset: 180, ...extra,
});
const rec = (db, id = `coach1_${DAY}`) => doc(db, `gyms/g1/coachAttendance/${id}`);

test("a coach checks in for themselves, with the server time", async () => {
  await assertSucceeds(setDoc(rec(as("coach1")), checkIn()));
});

test("a coach cannot fake the time, the person, the day or extra fields", async () => {
  const db = as("coach1");
  await assertFails(setDoc(rec(db), checkIn({ checkInAt: Timestamp.fromMillis(Date.now() - 3600e3) })));
  await assertFails(setDoc(rec(db, `coach1b_${DAY}`), checkIn({ coachUid: "coach1b" })));
  await assertFails(setDoc(rec(db, `coach1_2026-11-01`), checkIn()));
  await assertFails(setDoc(rec(db), checkIn({ checkOutAt: serverTimestamp() })));
});

test("players and other clubs cannot check in", async () => {
  await assertFails(setDoc(doc(as("p1"), `gyms/g1/coachAttendance/p1_${DAY}`),
    checkIn({ coachUid: "p1" })));
  await assertFails(setDoc(doc(as("owner2"), `gyms/g1/coachAttendance/owner2_${DAY}`),
    checkIn({ coachUid: "owner2" })));
});

test("a coach checks out once, with the server time, and cannot edit the check-in", async () => {
  const db = as("coach1");
  await assertSucceeds(setDoc(rec(db), checkIn()));
  await assertFails(updateDoc(rec(db), { checkInAt: serverTimestamp() }));
  await assertFails(updateDoc(rec(db), { checkOutAt: Timestamp.fromMillis(Date.now() + 3600e3) }));
  await assertSucceeds(updateDoc(rec(db), {
    checkOutAt: serverTimestamp(), checkOutDistance: 15, checkOutInside: true,
  }));
  await assertFails(updateDoc(rec(db), { checkOutAt: serverTimestamp() }));
});

test("a coach reads their own record and shift, not another coach's", async () => {
  const db = as("coach1");
  await assertSucceeds(getDoc(doc(db, "gyms/g1/coachShifts/coach1")));
  await assertFails(getDoc(doc(db, "gyms/g1/coachShifts/coach1b")));
  await assertFails(getDoc(rec(db, "coach1b_2026-11-11")));
  await assertFails(getDocs(query(collection(db, "gyms/g1/coachAttendance"), where("dateKey", "==", "2026-11-11"))));
  await assertFails(setDoc(doc(db, "gyms/g1/coachShifts/coach1"), { start: "10:00", end: "12:00" }));
});

test("the owner sees the day's records and sets hours; another club's owner cannot", async () => {
  const owner = as("owner1");
  await assertSucceeds(getDocs(query(collection(owner, "gyms/g1/coachAttendance"), where("dateKey", "==", "2026-11-11"))));
  await assertSucceeds(setDoc(doc(owner, "gyms/g1/coachShifts/coach1b"), { start: "14:00", end: "22:00", days: [6, 7] }));
  await assertSucceeds(updateDoc(rec(owner, "coach1b_2026-11-11"), { checkOutAt: Timestamp.now() }));

  const other = as("owner2");
  await assertFails(getDocs(query(collection(other, "gyms/g1/coachAttendance"), where("dateKey", "==", "2026-11-11"))));
  await assertFails(setDoc(doc(other, "gyms/g1/coachShifts/coach1b"), { start: "14:00", end: "22:00" }));
  await assertFails(getDoc(doc(as("p1"), "gyms/g1/coachShifts/coach1")));
});
