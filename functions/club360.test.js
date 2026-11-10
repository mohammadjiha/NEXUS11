// node --test club360.test.js
// Club 360: where each member is in their journey, and the report windows.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./club360");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    club360Stats: "callable",
    computeMemberJourney: "schedule 30 3 * * * Asia/Amman",
    onCoachChatMessage: "document.create chats/{chatId}/messages/{messageId}",
    onCoachNutritionWritten: "document.write users/{uid}/coachNutritionPlan/current",
    onCoachPlanWritten: "document.write users/{uid}/appData/coach_plan",
    onCoachSessionWritten: "document.write users/{uid}/appData/coach_session",
    onProgressNoteWritten: "document.write users/{uid}/progressNotes/{monthId}",
  });
});

const today = "2026-11-08";
const now = new Date("2026-11-08T12:00:00Z");
const daysAgo = (n) => new Date(now.getTime() - n * 86400000);
const ts = (d) => ({ toDate: () => d });
const keyAgo = (n) => daysAgo(n).toISOString().slice(0, 10);
const member = (over = {}) => ({
  createdAt: ts(daysAgo(60)),
  lastWorkoutDate: keyAgo(2),
  totalSessionsCompleted: 30,
  subscriptionEnd: ts(daysAgo(-60)),
  ...over,
});

test("a frozen member is not chased", () => {
  assert.deepEqual(t._journeyFor(member({ isFrozen: true }), today, 0, now),
    { stage: "frozen", reasons: [{ code: "frozen" }], next: "none" });
});

test("a subscription over for more than two weeks is lapsed", () => {
  const j = t._journeyFor(member({ subscriptionEnd: ts(daysAgo(20)) }), today, 10, now);
  assert.equal(j.stage, "lapsed");
  assert.deepEqual(j.reasons, [{ code: "sub_expired", n: 20 }]);
  assert.equal(j.next, "win_back");
});

test("a new member who has not started gets a welcome after day two", () => {
  const fresh = { createdAt: ts(daysAgo(5)), totalSessionsCompleted: 0 };
  const j = t._journeyFor(fresh, today, 0, now);
  assert.equal(j.stage, "new");
  assert.deepEqual(j.reasons, [{ code: "new_not_started", n: 5 }]);
  assert.equal(j.next, "welcome");
  assert.equal(t._journeyFor({ createdAt: ts(daysAgo(1)) }, today, 0, now).next, "none");
  const hurt = t._journeyFor({ ...fresh, totalSessionsCompleted: 2, lastWorkoutDate: keyAgo(1),
    lastPainFlagAt: ts(daysAgo(1)) }, today, 2, now);
  assert.equal(hurt.next, "review_plan_pain");
});

test("two weeks without training is lapsed", () => {
  const j = t._journeyFor(member({ lastWorkoutDate: keyAgo(20) }), today, 0, now);
  assert.equal(j.stage, "lapsed");
  assert.deepEqual(j.reasons, [{ code: "idle", n: 20 }]);
});

test("a steady member is regular, and their streak is noted", () => {
  const j = t._journeyFor(member({ currentStreak: 4 }), today, 10, now);
  assert.deepEqual(j, {
    stage: "regular",
    reasons: [{ code: "steady", n: 10 }, { code: "streak", n: 4 }],
    next: "none",
  });
  assert.equal(t._journeyFor(member({ pendingPlanSuggestions: 2 }), today, 10, now).next, "review_suggestions");
});

test("attention collects every reason and picks one next step", () => {
  const low = t._journeyFor(member({ amountRemaining: 12.5 }), today, 2, now);
  assert.equal(low.stage, "attention");
  assert.equal(low.next, "review_plan");
  assert.deepEqual(low.reasons, [{ code: "low_frequency", n: 2 }, { code: "owes", n: 12.5 }]);
  const ending = t._journeyFor(member({ subscriptionEnd: ts(daysAgo(-5)) }), today, 10, now);
  assert.equal(ending.next, "renewal");
  assert.deepEqual(ending.reasons, [{ code: "sub_ending", n: 5 }]);
  const idle = t._journeyFor(member({ lastWorkoutDate: keyAgo(8) }), today, 10, now);
  assert.equal(idle.next, "check_in");
});

test("Amman midnight is 21:00 UTC the day before", () => {
  assert.equal(t._ammanMidnight(2026, 1, 1).toISOString(), "2025-12-31T21:00:00.000Z");
});

test("the 30-day report compares with the 30 days before it", () => {
  const w = t._club360Windows("30", now);
  assert.deepEqual(w.keys, {
    curStart: "2026-10-10", curEnd: "2026-11-08", prevStart: "2026-09-10", prevEnd: "2026-10-09",
  });
  assert.equal(w.curEnd.getTime() - w.curStart.getTime(), 30 * 86400000);
  assert.equal(w.iso.curStart, "2026-10-10T00:00:00");
});

test("the month report compares with the same days of last month", () => {
  const w = t._club360Windows("month", now);
  assert.deepEqual(w.keys, {
    curStart: "2026-11-01", curEnd: "2026-11-08", prevStart: "2026-10-01", prevEnd: "2026-10-08",
  });
  const march31 = t._club360Windows("month", new Date("2026-03-31T12:00:00Z"));
  assert.equal(march31.keys.prevEnd, "2026-02-28", "a short month is not overrun");
});

test("a window includes its start and excludes its end", () => {
  assert.equal(t._inWin(1, 1, 5), true);
  assert.equal(t._inWin(5, 1, 5), false);
  assert.equal(t._inWin(null, 1, 5), false);
});

test("club stats need a signed-in caller and a gym", async () => {
  await refuses(mod.club360Stats, {}, {}, "unauthenticated");
  await refuses(mod.club360Stats, {}, signedIn(), "invalid-argument");
});

test("nutrition notification ignores timestamps but detects meal/note changes", () => {
  const original = {meals: [{name: "Lunch", foods: [{name: "Rice", calories: 300}]}], coachNote: "Drink water"};
  assert.equal(t.nutritionPlanChanged(original, {...original, updatedAt: 123}), false);
  assert.equal(t.nutritionPlanChanged(original, {...original, coachNote: "New note"}), true);
  assert.equal(t.nutritionPlanChanged({}, original), true);
  assert.equal(t.nutritionPlanChanged(original, {...original, meals: []}), true);
});
