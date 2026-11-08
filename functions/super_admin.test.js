// node --test super_admin.test.js
// Deleting and moving users: refused outright without a signed-in caller.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./super_admin");

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    superAdminDeleteUser: "callable",
    superAdminTransferPlayer: "callable",
  });
});

test("deleting or moving a user needs a signed-in caller", async () => {
  await refuses(mod.superAdminDeleteUser, { uid: "p1" }, {}, "unauthenticated");
  await refuses(mod.superAdminTransferPlayer, { uid: "p1", toGymId: "g2" }, {}, "unauthenticated");
});
