// node --test meal_vendors.test.js
// Kitchen accounts: only signed-in callers may create, link or delete one.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./meal_vendors");

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    checkVendorLoginPhone: "callable",
    createMealVendor: "callable",
    deleteMealVendor: "callable",
    setVendorLoginPhone: "callable",
  });
});

test("managing a kitchen needs a signed-in caller", async () => {
  for (const name of ["setVendorLoginPhone", "createMealVendor", "deleteMealVendor"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
});

test("a number that is not a phone number is answered without a lookup", async () => {
  assert.deepEqual(await mod.checkVendorLoginPhone.run({ phone: "12" }, {}), { status: "invalid" });
  assert.deepEqual(await mod.checkVendorLoginPhone.run({}, {}), { status: "invalid" });
});
