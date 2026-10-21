// node --test functions/buddy_rules.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const b = require("./buddy_rules");

test("slots are cleaned, deduplicated and in week order", () => {
  assert.deepEqual(b.cleanSlots(["tue_e", "sat_m", "sat_m", "xyz_e", "sun_q", 3]), ["sat_m", "tue_e"]);
  assert.deepEqual(b.cleanSlots("sat_m"), []);
});

test("the shared time is where both are free", () => {
  assert.deepEqual(b.overlap(["sat_e", "sun_m", "tue_e"], ["tue_e", "sat_e", "mon_e"]), ["sat_e", "tue_e"]);
  assert.deepEqual(b.overlap(["sat_e"], []), []);
});

test("an ongoing plan is weekdays and a time", () => {
  assert.deepEqual(b.cleanPlan({ days: ["tue", "sat", "nope"], time: "18:00" }, "ongoing", "2026-10-21"),
    { days: ["sat", "tue"], date: "", time: "18:00" });
  assert.equal(b.cleanPlan({ days: [], time: "18:00" }, "ongoing", "2026-10-21"), null);
  assert.equal(b.cleanPlan({ days: ["sat"], time: "25:00" }, "ongoing", "2026-10-21"), null);
  assert.equal(b.cleanPlan({ days: ["sat"], time: "6:30" }, "ongoing", "2026-10-21").time, "06:30");
});

test("a one-off plan is one date, today to a month on", () => {
  assert.deepEqual(b.cleanPlan({ date: "2026-10-24", time: "18:00" }, "once", "2026-10-21"),
    { days: [], date: "2026-10-24", time: "18:00" });
  assert.equal(b.cleanPlan({ date: "2026-10-20", time: "18:00" }, "once", "2026-10-21"), null);
  assert.equal(b.cleanPlan({ date: "2026-12-30", time: "18:00" }, "once", "2026-10-21"), null);
});

test("which days are session days", () => {
  const plan = { days: ["sat", "tue"], time: "18:00", agreed: true };
  assert.equal(b.dayNameOf("2026-10-24"), "sat");
  assert.equal(b.isSessionDay(plan, "ongoing", "2026-10-24"), true);
  assert.equal(b.isSessionDay(plan, "ongoing", "2026-10-25"), false);
  assert.equal(b.isSessionDay({ ...plan, agreed: false }, "ongoing", "2026-10-24"), false);
  assert.equal(b.isSessionDay({ date: "2026-10-25", agreed: true }, "once", "2026-10-25"), true);
});

test("a session: together only when both say so; an apology is never «missed»", () => {
  const m = ["a", "b"];
  assert.equal(b.sessionStatus({ out: { a: "together" } }, m), "open");
  assert.equal(b.sessionStatus({ out: { a: "together", b: "together" } }, m), "together");
  assert.equal(b.sessionStatus({ out: { a: "together", b: "excused" } }, m), "excused");
  assert.equal(b.sessionStatus({ rsvp: { b: "excuse" } }, m), "excused");
  assert.equal(b.sessionStatus({ rsvp: { a: "postpone" }, out: {} }, m), "postponed");
  assert.equal(b.sessionStatus({}, m), "open");
});

test("the reminder two hours before, the question after", () => {
  const start = 18 * 60;
  assert.deepEqual(b.dueNotices(start, 16 * 60), { remind: true, ask: false });
  assert.deepEqual(b.dueNotices(start, 16 * 60 + 15), { remind: false, ask: false });
  assert.deepEqual(b.dueNotices(start, 19 * 60 + 30), { remind: false, ask: true });
});

test("old sessions are dropped", () => {
  const s = { "2026-09-20": {}, "2026-10-20": {}, junk: {} };
  assert.deepEqual(Object.keys(b.prunedSessions(s, "2026-10-21")), ["2026-10-20"]);
});
