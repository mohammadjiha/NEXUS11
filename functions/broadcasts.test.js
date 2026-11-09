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

test("a gym message goes to every member, or only to the people who run it", () => {
  const doc = (id, data) => ({ id, data: () => data });
  const members = [
    doc("owner", { role: "owner" }),
    doc("admin", { role: "Admin" }),
    doc("gymAdmin", { role: "gym_admin" }),
    doc("coach", { role: "coach" }),
    doc("player", { role: "player" }),
    doc("gone", { role: "admin", isDeleted: true }),
  ];
  const ids = (list) => list.map((m) => m.id);
  const t = mod._internals;
  assert.deepEqual(ids(t._gymRecipients(members, false)),
    ["owner", "admin", "gymAdmin", "coach", "player"]);
  assert.deepEqual(ids(t._gymRecipients(members, true)), ["owner", "admin", "gymAdmin"]);
});
