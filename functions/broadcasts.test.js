// node --test broadcasts.test.js
// Broadcasts: signed-in callers only, with a title, a body and an audience.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./broadcasts");

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    broadcastGymNotification: "callable",
    broadcastToAllUsers: "callable",
    broadcastToGym: "callable",
    coachBroadcastToPlayers: "callable",
  });
});

test("every broadcast refuses a signed-out caller", async () => {
  for (const name of ["broadcastGymNotification", "coachBroadcastToPlayers", "broadcastToGym", "broadcastToAllUsers"]) {
    await refuses(mod[name], { title: "t", body: "b" }, {}, "unauthenticated");
  }
});

test("a broadcast with nothing to say is refused", async () => {
  await refuses(mod.broadcastGymNotification, {}, signedIn(), "invalid-argument");
  await refuses(mod.broadcastGymNotification, { gymId: "g1", title: "t", body: "b", targets: [] },
    signedIn(), "invalid-argument");
  await refuses(mod.coachBroadcastToPlayers, { title: "t" }, signedIn(), "invalid-argument");
});
