// node --test coach_attendance.test.js
// Coach attendance: what the gym's owner is told on check-in and check-out.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf } = require("./test_support/endpoints");
const mod = require("./coach_attendance");
const t = mod._internals;

const ts = (iso) => ({ toDate: () => new Date(iso) });

test("deploys one trigger on the attendance records", () => {
  assert.deepEqual(triggersOf(mod), {
    onCoachAttendanceWritten: "document.write gyms/{gymId}/coachAttendance/{recId}",
  });
});

test("times are shown in the coach phone's local time", () => {
  // 06:05 UTC at UTC+3 is 9:05 in the morning.
  assert.equal(t._clock(new Date("2026-11-12T06:05:00Z"), 180), "9:05 ص");
  assert.equal(t._clock(new Date("2026-11-12T14:30:00Z"), 180), "5:30 م");
  assert.equal(t._clock(new Date("2026-11-12T21:00:00Z"), 180), "12:00 ص");
});

test("minutes from the shift's start, in local time", () => {
  assert.equal(t._minutesFromShift(new Date("2026-11-12T06:25:00Z"), "2026-11-12", "09:00", 180), 25);
  assert.equal(t._minutesFromShift(new Date("2026-11-12T05:50:00Z"), "2026-11-12", "09:00", 180), -10);
  assert.equal(t._minutesFromShift(new Date(), "2026-11-12", null, 180), null);
  assert.equal(t._minutesFromShift(new Date(), "bad", "09:00", 180), null);
});

test("a check-in tells the owner the time, and lateness past the grace", () => {
  const onTime = t._messageFor(null, {
    coachName: "سامي", dateKey: "2026-11-12", shiftStart: "09:00", shiftEnd: "17:00",
    tzOffset: 180, checkInAt: ts("2026-11-12T06:05:00Z"),
  });
  assert.equal(onTime.kind, "in");
  assert.match(onTime.title, /سامي سجّل حضور/);
  assert.doesNotMatch(onTime.body, /متأخر/);

  const late = t._messageFor(null, {
    coachName: "سامي", dateKey: "2026-11-12", shiftStart: "09:00", shiftEnd: "17:00",
    tzOffset: 180, checkInAt: ts("2026-11-12T06:40:00Z"),
  });
  assert.match(late.body, /متأخر 40 دقيقة/);
});

test("a check-out tells the owner once, with time worked and leaving from outside", () => {
  const before = { coachName: "سامي", tzOffset: 180, checkInAt: ts("2026-11-12T06:00:00Z") };
  const after = { ...before, checkOutAt: ts("2026-11-12T14:15:00Z"), checkOutInside: false };
  const out = t._messageFor(before, after);
  assert.equal(out.kind, "out");
  assert.match(out.body, /5:15 م/);
  assert.match(out.body, /برّا النادي/);
  assert.match(out.body, /8س 15د/);
  // An owner's later correction of a checked-out record says nothing.
  assert.equal(t._messageFor(after, { ...after, coachName: "x" }), null);
});
