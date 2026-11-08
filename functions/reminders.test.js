// node --test reminders.test.js
// Subscription and inactivity reminders: their wording and their dates.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./reminders");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    inactivityNudgeStats: "callable",
    sendDailyNudges: "schedule 0 20 * * * Asia/Amman",
    sendInactivityNudges: "schedule 0 18 * * * Asia/Amman",
    sendSubscriptionReminders: "schedule 0 8 * * * Asia/Amman",
    subscriptionMaintenance: "schedule 5 0 * * * Asia/Amman",
  });
});

test("each expiry day has its own message, addressed by name", () => {
  for (const days of [3, 2, 1, 0]) {
    const m = t._buildExpiryMessage(days, "Sara");
    assert.ok(m.title.length > 0);
    assert.ok(m.body.startsWith("Sara"), `${days}: ${m.body}`);
  }
  assert.match(t._buildExpiryMessage(3, "Sara").title, /3/);
  assert.deepEqual(t._buildExpiryMessage(9, "Sara"), { title: "تذكير الاشتراك", body: "" });
});

test("a week starts on Saturday", () => {
  const at = (d) => new Date(Date.UTC(2026, 10, d, 12));
  assert.equal(t._weekStartKey(at(7)), "2026-11-07"); // Saturday
  assert.equal(t._weekStartKey(at(11)), "2026-11-07"); // Wednesday
  assert.equal(t._weekStartKey(at(13)), "2026-11-07"); // Friday
  assert.equal(t._weekStartKey(at(14)), "2026-11-14"); // next Saturday
});

test("the inactivity nudge grows warmer the longer someone is away", () => {
  assert.equal(t.INACTIVITY_DAYS, 4);
  const short = t._inactivityMessage(4, "Sara");
  const week = t._inactivityMessage(7, "Sara");
  const long = t._inactivityMessage(14, "Sara");
  assert.equal(new Set([short.title, week.title, long.title]).size, 3);
  assert.match(short.body, /^Sara، .*4/);
  assert.match(long.body, /14/);
  assert.ok(!t._inactivityMessage(5, "").body.startsWith("،"));
});

test("a subscription date ends at midnight in Amman", () => {
  assert.equal(t._endOfAmmanDay("2026-11-08").toDate().toISOString(), "2026-11-08T20:59:59.000Z");
  assert.equal(t._endOfAmmanDay("2026-11-08T05:00:00Z").toDate().toISOString(), "2026-11-08T20:59:59.000Z");
  assert.equal(t._endOfAmmanDay("soon"), null);
  assert.equal(t._endOfAmmanDay(null), null);
});

test("nudge stats need a signed-in caller and a gym", async () => {
  await refuses(mod.inactivityNudgeStats, {}, {}, "unauthenticated");
  await refuses(mod.inactivityNudgeStats, {}, signedIn(), "invalid-argument");
});
