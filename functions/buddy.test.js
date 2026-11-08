// node --test buddy.test.js
// Gym buddies: pair ids, names, plan text and the session-day rules.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./buddy");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    buddyAvailability: "callable",
    buddyBadge: "callable",
    buddyCheckIn: "callable",
    buddyCheer: "callable",
    buddyConfirm: "callable",
    buddyDone: "callable",
    buddyEnd: "callable",
    buddyInvite: "callable",
    buddyPlan: "callable",
    buddyRespond: "callable",
    buddyRsvp: "callable",
    buddySettings: "callable",
    buddyTick: "schedule every 15 minutes Asia/Amman",
    onBuddyWorkout: "document.create users/{uid}/workoutHistory/{sessionId}",
  });
});
const { _trophyDay } = require("./shared");

test("a pair has one id whichever member asks", () => {
  assert.equal(t._pairId("b", "a"), "a_b");
  assert.equal(t._pairId("a", "b"), "a_b");
});

test("names fall back to «رفيقك»", () => {
  assert.equal(t._firstName({ firstName: " Sara " }), "Sara");
  assert.equal(t._firstName(null), "رفيقك");
  const p = { members: ["a", "b"], names: { a: "Sara" } };
  assert.equal(t._otherOf(p, "a"), "b");
  assert.equal(t._nameOf(p, "a"), "Sara");
  assert.equal(t._nameOf(p, "b"), "رفيقك");
});

test("a pair is ongoing unless it says once", () => {
  assert.equal(t._kindOf({ kind: "once" }), "once");
  assert.equal(t._kindOf({}), "ongoing");
  assert.equal(t._kindOf(null), "ongoing");
});

test("times are written on a 12-hour clock in Arabic", () => {
  assert.equal(t._buddyTime("18:30"), "6:30 مساءً");
  assert.equal(t._buddyTime("07:05"), "7:05 صباحاً");
  assert.equal(t._buddyTime("00:00"), "12:00 صباحاً");
  assert.equal(t._buddyTime("12:00"), "12:00 مساءً");
  assert.equal(t._buddyTime("late"), "late");
});

test("a plan reads as its days and time", () => {
  assert.equal(t._buddyPlanText({ plan: { days: ["sat", "mon"], time: "18:30" } }),
    "كل السبت والاثنين 6:30 مساءً");
  assert.equal(t._buddyPlanText({ kind: "once", plan: { date: "2026-11-08", time: "18:30" } }),
    "الأحد 6:30 مساءً");
});

test("a new week starts everyone's progress at zero", () => {
  const now = new Date("2026-11-08T12:00:00Z");
  const { week } = _trophyDay(now);
  const old = { week: "2026-10-31", members: ["a", "b"], progress: { a: 3, b: 1 } };
  assert.deepEqual(t._buddyThisWeek(old, now).progress, { a: 0, b: 0 });
  const cur = { ...old, week };
  assert.deepEqual(t._buddyThisWeek(cur, now).progress, { a: 3, b: 1 });
});

test("a session day must be a real day in range", () => {
  const today = "2026-11-08";
  assert.equal(t._buddySessionDay({}, today, { past: false }), today);
  assert.equal(t._buddySessionDay({ day: "2026-11-20" }, today, { past: false }), "2026-11-20");
  assert.throws(() => t._buddySessionDay({ day: "2026-11-30" }, today, { past: false }), { code: "failed-precondition" });
  assert.throws(() => t._buddySessionDay({ day: "2026-11-07" }, today, { past: false }), { code: "failed-precondition" });
  assert.equal(t._buddySessionDay({ day: "2026-11-06" }, today, { past: true }), "2026-11-06");
  assert.throws(() => t._buddySessionDay({ day: "2026-11-01" }, today, { past: true }), { code: "failed-precondition" });
  assert.throws(() => t._buddySessionDay({ day: "Sunday" }, today, { past: true }), { code: "invalid-argument" });
});

test("a session trained together is counted once", () => {
  const p = { members: ["a", "b"], kind: "ongoing", togetherTotal: 4 };
  const s = { out: { a: "together", b: "together" } };
  const fields = {};
  assert.equal(t._buddySettle(p, "2026-11-08", s, fields), "together");
  assert.equal(fields["sessions.2026-11-08.counted"], true);
  assert.equal(fields.togetherTotal, 5);
  assert.equal(fields.together.n, 1);

  const again = {};
  t._buddySettle(p, "2026-11-08", { ...s, counted: true }, again);
  assert.equal(again.togetherTotal, undefined);
});

test("a one-off put off goes back to choosing a day", () => {
  const fields = {};
  const status = t._buddySettle({ members: ["a", "b"], kind: "once" }, "2026-11-08",
    { rsvp: { a: "postpone" } }, fields);
  assert.equal(status, "postponed");
  assert.equal(fields["plan.agreed"], false);
});

test("every buddy call refuses a signed-out caller", async () => {
  for (const name of ["buddyInvite", "buddyRespond", "buddyAvailability", "buddyPlan", "buddyRsvp",
    "buddyConfirm", "buddyDone", "buddyCheer", "buddySettings", "buddyCheckIn", "buddyBadge", "buddyEnd"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
});
