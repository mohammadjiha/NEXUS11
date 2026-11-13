// node --test attendance.test.js
// Automatic attendance: the deployed functions, what the phone may send, and
// what the club owner is told.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./attendance");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    correctAttendance: "callable",
    presenceSweep: "schedule every 5 minutes Asia/Amman",
    reportPresence: "callable",
  });
});

test("only signed-in callers may report or correct", async () => {
  await refuses(mod.reportPresence, { gymId: "g1", samples: [] }, {}, "unauthenticated");
  await refuses(mod.correctAttendance, { gymId: "g1" }, {}, "unauthenticated");
});

test("samples: future times pulled back, late ones marked, junk dropped", () => {
  const now = 1_800_000_000_000;
  const out = t.normalizeSamples([
    { id: "a", t: now + 3_600_000, lat: 31.9, lng: 35.9, acc: 5 },
    { id: "b", t: now - 10 * 60000, lat: 31.9, lng: 35.9, acc: 5 },
    { id: "c", t: now - 100 * 3600000, lat: 31.9, lng: 35.9, acc: 5 },
    { id: "d", t: "x" },
    { id: "e", t: now - 1000, kind: "unavailable" },
    { id: "f", t: now - 2000, lat: 31.9, lng: 35.9, acc: 5, mock: true },
  ], now, {lat: 31.9, lng: 35.9});
  assert.deepEqual(out.map((s) => s.id), ["b", "f", "e", "a"]);
  assert.equal(out.find((s) => s.id === "a").t, now);
  assert.equal(out.find((s) => s.id === "b").delayed, true);
  assert.equal(out.find((s) => s.id === "e").kind, "unavailable");
  assert.equal(out.find((s) => s.id === "f").mock, true);
  // Coordinates are never kept, even if a phone sends them.
  assert.equal("lat" in out.find((s) => s.id === "f"), false);
  assert.equal(t.normalizeSamples(Array(500).fill({ t: now, lat: 31.9, lng: 35.9, acc: 1 }), now, {lat: 31.9, lng: 35.9}).length, 200);
});

test("verification says how sure the record is", () => {
  assert.equal(t._verification({ status: "closed" }), "verified");
  assert.equal(t._verification({ status: "closed", exitEstimated: true }), "estimated");
  assert.equal(t._verification({ status: "closed", delayed: true }), "device_time");
  assert.equal(t._verification({ status: "open", unverified: [{ from: 1, to: 2 }] }), "unverified");
});

test("the owner is told the detected and the confirmed times, in the club's time", () => {
  const tz = "Asia/Amman";
  const s = {
    entryDetectedAt: Date.parse("2026-11-14T04:55:00Z"), // 7:55
    entryConfirmedAt: Date.parse("2026-11-14T05:05:00Z"),
    exitDetectedAt: Date.parse("2026-11-14T11:00:00Z"), // 14:00
    exitConfirmedAt: Date.parse("2026-11-14T12:00:00Z"),
    lastSeenInsideAt: Date.parse("2026-11-14T10:58:00Z"),
    status: "closed",
  };
  const inMsg = t.managerMessage({ type: "session_opened", session: s }, "سامي", tz);
  assert.match(inMsg.body, /دخل 7:55 ص · تأكّد 8:05 ص/);
  const outMsg = t.managerMessage({ type: "session_closed", session: s }, "سامي", tz);
  assert.match(outMsg.body, /خرج 2:00 م · تأكّد 3:00 م/);
  const unv = t.managerMessage({ type: "session_closed", session: { ...s, status: "unverified" } }, "سامي", tz);
  assert.match(unv.title, /تعذّر التحقق/);
  assert.equal(t.managerMessage({ type: "returned", session: s }, "x", tz), null);
});

test("malformed fixes never become zero distance, and client distance is ignored", () => {
  const now = Date.now(), geo = {lat: 31.9, lng: 35.9};
  assert.equal(t.normalizeSamples([{t: now, d: 0, acc: null}, {t: now, lat: null, lng: 0, acc: 1}], now, geo).length, 0);
  const [s] = t.normalizeSamples([{t: now, d: 0, lat: 32.9, lng: 35.9, acc: 1}], now, geo);
  assert.ok(s.distance > 100000);
  const E = require('./presence_engine');
  assert.equal(E.classify({distance: null, accuracy: null}, 150, E.sanitizeSettings({})), 'unknown');
});
test("cross-account outboxes are refused before database access", async () => {
  await refuses(mod.reportPresence, {gymId: 'g1', subjectUid: 'other'}, {auth: {uid: 'me'}}, 'failed-precondition');
});

test('invalid fixes cannot keep a previously verified visit alive', () => {
  const E = require('./presence_engine'), cfg = E.sanitizeSettings({coachEntryConfirmMin:1,staleMin:5});
  const start = 1800000000000;
  const inside = E.run(E.initialState('coach'), [0,60000].map(dt => ({t:start+dt,distance:0,accuracy:5})), start+60000,150,cfg);
  assert.equal(inside.state.phase, 'Inside');
  const result = E.run(inside.state, [120000,240000,360000].map(dt => ({t:start+dt,distance:null,accuracy:null})), start+360000,150,cfg);
  assert.equal(result.state.phase, 'LocationUnverified');
});
