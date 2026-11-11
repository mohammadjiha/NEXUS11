// node --test adaptive_coaching.test.js
// Adaptive coaching: reading a logged exercise and what change it suggests.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf } = require("./test_support/endpoints");
const mod = require("./adaptive_coaching");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    onHealthScreenChanged: "document.update users/{uid}",
    onPlanSuggestionDecided: "document.update users/{uid}/planSuggestions/{sid}",
    onTrainingSetupChanged: "document.update users/{uid}/appData/split_setup",
    onWeeklyReviewWritten: "document.write users/{uid}/weeklyReviews/{weekId}",
    onWorkoutFeedback: "document.update users/{uid}/workoutHistory/{sessionId}",
  });
});

const exLog = (reps, over = {}) => ({
  targetSets: 3, targetReps: "8-12", targetWeight: 60,
  sets: reps.map((r) => ({ reps: r, kg: 60 })),
  ...over,
});

test("rep ranges and single targets are both read", () => {
  assert.deepEqual(t._parseRepRange("8-12"), [8, 12]);
  assert.deepEqual(t._parseRepRange("6 – 8"), [6, 8]);
  assert.deepEqual(t._parseRepRange("10"), [10, 10]);
  assert.equal(t._parseRepRange("max"), null);
  assert.equal(t._parseRepRange(""), null);
});

test("weights round to the nearest 2.5 kg, never below zero", () => {
  assert.equal(t._round25(51), 50);
  assert.equal(t._round25(52), 52.5);
  assert.equal(t._round25(-3), 0);
  assert.equal(t._fmtKg(60), "60");
  assert.equal(t._fmtKg(62.5), "62.5");
});

test("exercise names become safe document ids", () => {
  assert.equal(t._exerciseSlug("Bench Press (Barbell)"), "bench_press_barbell");
  assert.equal(t._exerciseSlug("سكوات"), "سكوات");
  assert.equal(t._exerciseSlug(""), "exercise");
  assert.equal(t._exerciseSlug("x".repeat(200)).length, 80);
});

test("every set at the top of the range reads as easy", () => {
  const a = t._appearance(exLog([12, 12, 12]), null);
  assert.equal(a.easy, true);
  assert.equal(a.hard, false);
  assert.equal(a.maxKg, 60);
  assert.equal(t._appearance(exLog([12, 12, 12]), { rating: 3 }).easy, false, "rated hard is not easy");
});

test("missed sets or reps below the range read as hard", () => {
  const skipped = exLog([10, 10]);
  skipped.sets.push({ skipped: true });
  assert.equal(t._appearance(skipped, null).hard, true);
  assert.equal(t._appearance(exLog([10, 7, 6]), null).hard, true);
  assert.equal(t._appearance(exLog([10, 10, 10]), { rating: 4 }).hard, true);
});

test("two easy sessions suggest more weight", () => {
  const easy = t._appearance(exLog([12, 12, 12]), null);
  const s = t._suggestFor("Squat", [easy, easy]);
  assert.equal(s.kind, "weight_up");
  assert.equal(s.proposed.weight, 62.5);
  assert.equal(s.current.weight, 60);
});

test("two easy sessions with no weight suggest one more set", () => {
  const easy = t._appearance(exLog([12, 12, 12], { targetWeight: 0, sets: [12, 12, 12].map((r) => ({ reps: r })) }), null);
  const s = t._suggestFor("Push-up", [easy, easy]);
  assert.equal(s.kind, "volume_up");
  assert.equal(s.proposed.sets, 4);
});

test("two hard sessions suggest less weight", () => {
  const hard = t._appearance(exLog([10, 7, 6]), null);
  const s = t._suggestFor("Squat", [hard, hard]);
  assert.equal(s.kind, "weight_down");
  assert.equal(s.proposed.weight, 57.5, "about 5 %, on 2.5 kg steps — never more than 10 %");
  assert.match(s.reasonEn, /reps fell short/);
});

test("one session is not enough to suggest anything", () => {
  const easy = t._appearance(exLog([12, 12, 12]), null);
  assert.equal(t._suggestFor("Squat", [easy]), null);
  assert.equal(t._suggestFor("Squat", []), null);
});

const DAY = 86400000;
const flatAt = (daysAgo) => t._appearance(exLog([10, 10, 10]), null, true, Date.UTC(2026, 10, 30) - daysAgo * DAY);

test("four flat sessions over three weeks at one weight suggest a lighter week", () => {
  const s = t._suggestFor("Squat", [flatAt(0), flatAt(7), flatAt(14), flatAt(21)]);
  assert.equal(s.kind, "deload");
  assert.equal(s.proposed.weight, 55);
  assert.match(s.reasonEn, /^4 sessions/);
});

test("three flat sessions, or four within a fortnight, are not a plateau yet", () => {
  assert.equal(t._suggestFor("Squat", [flatAt(0), flatAt(7), flatAt(14)]), null);
  assert.equal(t._suggestFor("Squat", [flatAt(0), flatAt(3), flatAt(7), flatAt(10)]), null);
  const undated = t._appearance(exLog([10, 10, 10]), null);
  assert.equal(t._suggestFor("Squat", [undated, undated, undated, undated]), null);
});

test("a set flagged for pain or form breakdown is never 'easy'", () => {
  const painful = exLog([12, 12, 12]);
  painful.sets[2].pain = true;
  const sloppy = exLog([12, 12, 12]);
  sloppy.sets[0].formBreak = true;
  assert.equal(t._appearance(painful, null).easy, false);
  assert.equal(t._appearance(sloppy, null).easy, false);
  const ok = t._appearance(exLog([12, 12, 12]), null);
  assert.equal(t._suggestFor("Squat", [t._appearance(painful, null), ok]), null);
});

test("weight goes up by the smallest step, and not when that step is too big a jump", () => {
  const heavy = t._appearance(exLog([12, 12, 12], { targetWeight: 100 }), null);
  assert.equal(t._suggestFor("Squat", [heavy, heavy]).proposed.weight, 102.5);
  const light = t._appearance(exLog([12, 12, 12], { targetWeight: 10 }), null);
  assert.equal(t._suggestFor("Lateral raise", [light, light]), null);
});

test("weekly set targets rise with the level", () => {
  assert.deepEqual(t._weeklySetRange("beginner"), { low: 6, high: 12 });
  assert.deepEqual(t._weeklySetRange("Intermediate"), { low: 10, high: 20 });
  assert.deepEqual(t._weeklySetRange("متقدم"), { low: 12, high: 22 });
});

test("a week was kept well when most sessions were done, sleep was fine and no fatigue", () => {
  assert.equal(t._reviewKeptWell({ sessionsPlanned: 4, sessionsDone: 4, sleepBucket: 1 }), true);
  assert.equal(t._reviewKeptWell({ sessionsPlanned: 5, sessionsDone: 3, sleepBucket: 2 }), false);
  assert.equal(t._reviewKeptWell({ sessionsDone: 2, sleepBucket: 1 }), true);
  assert.equal(t._reviewKeptWell({ sessionsPlanned: 4, sessionsDone: 4, sleepBucket: 0 }), false);
  assert.equal(t._reviewKeptWell({ sessionsPlanned: 4, sessionsDone: 4, sleepBucket: 1, fatigue: true }), false);
});

test("each muscle gets a status from two weekly reviews", () => {
  const well = { sessionsPlanned: 4, sessionsDone: 4, sleepBucket: 2 };
  const r0 = {
    ...well,
    soreness: { legs: 2 },
    muscles: {
      Chest: { sets: 8, trend: "flat" },
      Back: { sets: 14, trend: "flat", stalled: ["Row", 5] },
      Legs: { sets: 10, trend: "down" },
      Biceps: { sets: 6, trend: "up" },
      Abs: { sets: 0, trend: "up" },
    },
  };
  const r1 = { ...well, muscles: { Chest: { trend: "flat" }, Back: { trend: "flat" } } };
  const st = t._muscleStatuses(r0, r1, "beginner");
  assert.equal(st.Chest.status, "plateau");
  assert.equal(st.Chest.action, "muscle_volume_up");
  assert.equal(st.Back.action, "muscle_swap", "already at the top of the range");
  assert.deepEqual(st.Back.stalled, ["Row"]);
  assert.equal(st.Legs.status, "strain");
  assert.equal(st.Legs.action, "muscle_lighten");
  assert.equal(st.Biceps.status, "progress");
  assert.equal("Abs" in st, false, "untrained muscles are left out");
  assert.equal(t._muscleStatuses(r0, null, "beginner").Chest.status, "steady");
});

test("each muscle action becomes a suggestion of its own kind", () => {
  for (const action of ["muscle_lighten", "muscle_volume_up", "muscle_swap"]) {
    const s = t._muscleSuggestion("Chest", { action, sets: 8, stalled: [] });
    assert.equal(s.kind, action);
    assert.equal(s.proposed.muscle, "Chest");
    assert.match(s.reasonAr, /الصدر/);
  }
});

test("injuries are listed by their Arabic names", () => {
  assert.equal(t._injuryText(["knee", "mystery"]), "الركبة، mystery");
  assert.equal(t._injuryText(null), "");
  for (const area of Object.values(t.MUSCLE_AREA)) {
    assert.ok(["chest", "back", "shoulders", "legs", "arms"].includes(area));
  }
});

// ── One decision in the app and on the server ──────────────────────────────
// test/fixtures/progression_parity.json is read by the app's tests too
// (test/unit/utils/progression_parity_test.dart).
const parity = require("../test/fixtures/progression_parity.json");
const DAY_MS = 86400000;

function parityApps(c) {
  const base = Date.UTC(2026, 10, 2);
  return c.sessions.map((s) => t._appearance({
    targetSets: s.sets.length,
    targetReps: "8-12",
    targetRir: 2,
    targetWeight: s.sets[0][0],
    ...(s.painCheck ? { painCheck: s.painCheck } : {}),
    sets: s.sets.map(([kg, reps, rir, flag]) => ({
      kg, reps, rir, ...(flag ? { [flag]: true } : {}),
    })),
  }, null, true, base - s.daysAgo * DAY_MS));
}

for (const c of parity.cases) {
  test(`parity: ${c.name}`, () => {
    const sug = t._suggestFor("Exercise", parityApps(c));
    assert.equal(sug ? sug.kind : "none", c.server);
    if (c.weight !== undefined && sug) assert.equal(sug.proposed.weight, c.weight);
    // Never looser than the app.
    if (sug && sug.kind === "weight_up") assert.equal(c.client, "up");
    if (sug && sug.kind === "weight_down") assert.equal(c.client, "down");
  });
}
