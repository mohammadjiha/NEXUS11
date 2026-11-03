// node --test functions/training_log.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const t = require("./training_log");

// A Firestore stand-in: the player's settings doc, and what gets added.
function fakeDb(settings) {
  const added = [];
  return {
    added,
    collection(name) {
      if (name === "trainingData") return { add: async (d) => added.push(d) };
      return {
        doc: () => ({
          collection: () => ({
            doc: () => ({
              get: async () => ({ exists: settings !== undefined, data: () => settings }),
            }),
          }),
        }),
      };
    },
  };
}

const ON = { NEXUS_LOG_TRAINING: "on" };
const MSGS = [{ role: "user", content: "You are an elite strength & conditioning coach…" }];

test("the app's own text tasks are kept, nothing else", () => {
  assert.equal(t.taskForLog("You are an elite strength & conditioning coach. Design…"), "workout_plan");
  assert.equal(t.taskForLog("  You are an elite, highly critical AI personal trainer and…"), "nutrition_plan");
  assert.equal(t.taskForLog("You are an elite AI performance analyst for a gym app. Below…"), "tracking_analysis");
  assert.equal(t.taskForLog("You are an elite strength coach. Build a COMPLETE structured weekly gym plan for…"), "tracking_plan");
  assert.equal(t.taskForLog("You are an elite strength coach. Here is a player's current weekly plan:"), "tracking_plan_adjust");
  assert.equal(t.taskForLog("You are an elite nutritionist. Build ONE daily meal schedule for…"), "tracking_meals");
  assert.equal(t.taskForLog("You are an elite nutritionist. Here is a gym player's current daily meal schedule (total"), "tracking_meals_adjust");
  assert.equal(t.taskForLog("Analyze this food image"), null);
  assert.equal(t.taskForLog(""), null);
});

test("saved only with the switch on AND the player's opt-in", async () => {
  for (const [env, settings, saved] of [
    [ON, { shareForTraining: true }, true],
    [{}, { shareForTraining: true }, false],
    [ON, { shareForTraining: false }, false],
    [ON, undefined, false],
  ]) {
    const db = fakeDb(settings);
    assert.equal(await t.maybeLog(db, "uid1", "workout_plan", MSGS, "{}", env), saved);
    assert.equal(db.added.length, saved ? 1 : 0);
  }
});

test("the row keeps a one-way key, never the uid", async () => {
  const db = fakeDb({ shareForTraining: true });
  await t.maybeLog(db, "uid-123", "chat", MSGS, "أهلا", ON);
  const r = db.added[0];
  assert.equal(r.task, "chat");
  assert.equal(r.answer, "أهلا");
  assert.deepEqual(r.messages, MSGS);
  assert.equal(r.player, t.playerKey("uid-123"));
  assert.equal(JSON.stringify(r).includes("uid-123"), false);
});

test("no task, no answer or a failed save: nothing, and no throw", async () => {
  assert.equal(await t.maybeLog(fakeDb({ shareForTraining: true }), "u", null, MSGS, "x", ON), false);
  assert.equal(await t.maybeLog(fakeDb({ shareForTraining: true }), "u", "chat", MSGS, "  ", ON), false);
  const broken = { collection: () => { throw new Error("down"); } };
  assert.equal(await t.maybeLog(broken, "u", "chat", MSGS, "x", ON), false);
});

test("names in the prompt are swapped everywhere, the answer too", () => {
  const msgs = [
    { role: "system", content: "You are NEXUS AI\nUser Name: أحمد\nAccountability buddy: Sami Odeh, weekly target 3\nSubscription gold, gym coach Rami Haddad" },
    { role: "user", content: "شو رأي Rami بخطتي؟" },
  ];
  const out = t.scrub(msgs, "يا أحمد، كابتن Rami Haddad وSami بيحكوا تمام. Ramiro ما إله دخل");
  const all = JSON.stringify(out);
  for (const n of ["أحمد", "Sami", "Odeh", "Rami Haddad", "Haddad"]) assert.equal(all.includes(n), false, n);
  assert.match(out.messages[0].content, /User Name: Player/);
  assert.match(out.messages[1].content, /رأي Coach بخطتي/);
  assert.match(out.answer, /^يا Player، كابتن Coach وBuddy/);
  assert.match(out.answer, /Ramiro/); // a longer word that only starts with a name stays
  assert.deepEqual(t.scrub(MSGS, "x"), { messages: MSGS, answer: "x" });
});
