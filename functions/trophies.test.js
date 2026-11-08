// node --test trophies.test.js
// Trophy points: what a workout and a nutrition day earn, and the levels.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./trophies");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    onNutritionDayFinished: "document.write users/{uid}/daily_nutrition/{date}",
    onWorkoutSessionCreated: "document.create users/{uid}/workoutHistory/{sessionId}",
    superAdminRecomputeTrophies: "callable",
  });
});
const { _trophyDay } = require("./shared");

const when = new Date("2026-11-08T12:00:00Z"); // a Sunday in Amman
const sets = (n) => Array.from({ length: n }, () => ({ kg: 50, reps: 10 }));
const workout = (over = {}) => ({
  completedSets: 10, totalSets: 12, durationMinutes: 45, exercisesLog: [], ...over,
});

test("trophy levels start at 100, 300, 700 and 1500", () => {
  assert.equal(t.getTrophyLevel(0), "none");
  assert.equal(t.getTrophyLevel(99), "none");
  assert.equal(t.getTrophyLevel(100), "bronze");
  assert.equal(t.getTrophyLevel(300), "silver");
  assert.equal(t.getTrophyLevel(700), "gold");
  assert.equal(t.getTrophyLevel(1500), "diamond");
});

test("a real workout earns the base points, a full one the bonus too", () => {
  assert.equal(t._scoreWorkout(workout(), {}, when).points, 10);
  assert.equal(t._scoreWorkout(workout({ completedSets: 12 }), {}, when).points, 15);
});

test("a short or tiny session earns nothing but still keeps its records", () => {
  const s = workout({ durationMinutes: 10, exercisesLog: [{ name: "Squat", sets: sets(3) }] });
  const r = t._scoreWorkout(s, {}, when);
  assert.equal(r.points, 0);
  assert.equal(r.next.records.Squat, 50);
  assert.equal(t._scoreWorkout(workout({ completedSets: 5 }), {}, when).points, 0);
});

test("only the first counted workout of a day pays", () => {
  const first = t._scoreWorkout(workout(), {}, when);
  assert.equal(t._scoreWorkout(workout(), first.next, when).points, 0);
});

test("beating an existing record pays, a first weight or a typo does not", () => {
  const log = (kg) => [{ name: "Squat", sets: [{ kg, reps: 5 }] }];
  const state = { records: { Squat: 100 } };
  const pr = t._scoreWorkout(workout({ exercisesLog: log(110) }), state, when);
  assert.equal(pr.paidPrs.length, 1);
  assert.equal(pr.points, 15);
  const typo = t._scoreWorkout(workout({ exercisesLog: log(200) }), state, when);
  assert.equal(typo.paidPrs.length, 0);
  assert.equal(typo.next.records.Squat, 200, "the record is still kept");
  assert.equal(t._scoreWorkout(workout({ exercisesLog: log(80) }), {}, when).paidPrs.length, 0);
  const tooHeavy = t._scoreWorkout(workout({ exercisesLog: log(500) }), state, when);
  assert.equal(tooHeavy.next.records.Squat, 100, "above any real lift is ignored");
});

test("at most two records pay in one workout", () => {
  const ex = ["A", "B", "C"].map((name) => ({ name, sets: [{ kg: 110, reps: 5 }] }));
  const state = { records: { A: 100, B: 100, C: 100 } };
  assert.equal(t._scoreWorkout(workout({ exercisesLog: ex }), state, when).paidPrs.length, 2);
});

test("the third counted workout of the week pays the weekly bonus", () => {
  const { week } = _trophyDay(when);
  const state = { trophyWeek: week, trophyWeekWorkouts: 2, trophyDay: "2026-11-07" };
  const r = t._scoreWorkout(workout(), state, when);
  assert.equal(r.weekBonus, 10);
  assert.equal(r.points, 20);
  assert.equal(r.next.trophyWeekWorkouts, 3);
});

test("a nutrition day pays when half the planned calories were eaten", () => {
  assert.equal(t._nutritionPoints({ totalCaloriesTarget: 2000, caloriesCurrent: 1000 }), 5);
  assert.equal(t._nutritionPoints({ totalCaloriesTarget: 2000, caloriesCurrent: 999 }), 0);
  assert.equal(t._nutritionPoints({ totalCaloriesTarget: 0, caloriesCurrent: 5000 }), 0);
  // No calorie figure: counted from the macros (4/4/9 kcal per gram).
  assert.equal(t._nutritionPoints({
    totalCaloriesTarget: 2000, proteinCurrent: 100, carbsCurrent: 100, fatCurrent: 30,
  }), 5);
});

test("recomputing trophies needs a signed-in caller", async () => {
  await refuses(mod.superAdminRecomputeTrophies, {}, {}, "unauthenticated");
});
