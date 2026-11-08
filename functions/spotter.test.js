// node --test spotter.test.js
// Spotter requests: who may help whom, and the limits on asking.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./spotter");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    acceptSpotRequest: "callable",
    onGymVisitWritten: "document.write gyms/{gymId}/visits/{visitId}",
    onSpotMessageCreated: "document.create spotRequests/{id}/messages/{mid}",
    onSpotRequestCreated: "document.create spotRequests/{id}",
    onSpotRequestRated: "document.update spotRequests/{id}",
  });
});

test("fitness levels rank beginner, intermediate, advanced", () => {
  assert.equal(t._levelRank("Beginner"), 0);
  assert.equal(t._levelRank(""), 0);
  assert.equal(t._levelRank("intermediate"), 1);
  assert.equal(t._levelRank("متوسط"), 1);
  assert.equal(t._levelRank("Advanced"), 2);
  assert.equal(t._levelRank("متقدم"), 2);
});

test("staff can always help", () => {
  assert.deepEqual(t._spotEligible({ gender: "female" }, { role: "Coach" }), { ok: true, staff: true });
});

test("a player helps only the same gender, at the same level or above, and strong enough", () => {
  const me = { gender: "male", fitnessLevel: "intermediate", strengthPoints: 100 };
  assert.deepEqual(t._spotEligible(me, { gender: "female", fitnessLevel: "advanced" }), { ok: false, why: "gender" });
  assert.deepEqual(t._spotEligible(me, { gender: "male", fitnessLevel: "beginner" }), { ok: false, why: "level" });
  assert.deepEqual(t._spotEligible(me, { gender: "male", fitnessLevel: "advanced", strengthPoints: 79 }),
    { ok: false, why: "strength" });
  assert.deepEqual(t._spotEligible(me, { gender: " Male ", fitnessLevel: "intermediate", strengthPoints: 80 }),
    { ok: true, staff: false });
  assert.deepEqual(t._spotEligible({}, { gender: "male" }), { ok: false, why: "gender" });
});

test("asking for a spot is rate limited", () => {
  assert.equal(t.SPOT_COOLDOWN_MS, 5 * 60 * 1000);
  assert.equal(t.SPOT_HOURLY_CAP, 6);
  assert.ok(t.SPOT_WAVE_GAP_MS < t.SPOT_COOLDOWN_MS);
  assert.equal(t.AUTO_CHECKIN_MS, 30 * 60 * 1000);
});

test("a player with no first name is called «لاعب»", () => {
  assert.equal(t._spotFirstName({ firstName: " Sara " }), "Sara");
  assert.equal(t._spotFirstName({}), "لاعب");
});

test("accepting a request needs a signed-in caller and its id", async () => {
  await refuses(mod.acceptSpotRequest, {}, {}, "unauthenticated");
  await refuses(mod.acceptSpotRequest, {}, signedIn(), "invalid-argument");
});
