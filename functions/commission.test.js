// node --test commission.test.js
// Commission maths and the own-account guard on every money-moving call.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./commission");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    addCommissionCredit: "callable",
    createBulkCommissionPayment: "callable",
    createCommissionPayment: "callable",
    saveCreditInvoice: "callable",
    verifyCommissionPayment: "callable",
  });
});

test("longer subscriptions pay a lower commission rate", () => {
  assert.equal(t.getCommissionRate(1), 0.07);
  assert.equal(t.getCommissionRate(2), 0.07);
  assert.equal(t.getCommissionRate(3), 0.05);
  assert.equal(t.getCommissionRate(5), 0.05);
  assert.equal(t.getCommissionRate(6), 0.03);
  assert.equal(t.getCommissionRate(12), 0.03);
});

test("commission is the rate of the whole subscription, in JOD and US cents", () => {
  assert.deepEqual(t.calcCommission(20, 1), {
    rate: 0.07,
    subscriptionTotal: 20,
    commissionJod: 1.4,
    commissionUsdCents: 197,
  });
  const c = t.calcCommission(30, 6);
  assert.equal(c.subscriptionTotal, 180);
  assert.equal(c.commissionJod, 5.4);
  assert.equal(c.commissionUsdCents, Math.round(5.4 * 1.41 * 100));
});

test("commission in JOD is rounded to the fils", () => {
  const c = t.calcCommission(33.333, 1);
  assert.equal(c.commissionJod, Math.round(33.333 * 0.07 * 1000) / 1000);
  assert.ok(Number.isInteger(c.commissionUsdCents));
});

test("only the signed-in user may act on their own account", () => {
  assert.throws(() => t._assertOwnUid({}, "u1"), { code: "unauthenticated" });
  assert.throws(() => t._assertOwnUid(signedIn("u1"), "u2"), { code: "permission-denied" });
  assert.throws(() => t._assertOwnUid(signedIn("u1"), ""), { code: "permission-denied" });
  assert.doesNotThrow(() => t._assertOwnUid(signedIn("u1"), "u1"));
});

test("payment calls refuse missing fields and other people's accounts", async () => {
  await refuses(mod.createCommissionPayment, {}, signedIn(), "invalid-argument");
  await refuses(mod.createBulkCommissionPayment, {}, signedIn(), "invalid-argument");
  await refuses(mod.addCommissionCredit, {}, signedIn(), "invalid-argument");
  await refuses(mod.verifyCommissionPayment, {}, signedIn(), "invalid-argument");
  const full = { monthlyPrice: 30, months: 3, gymId: "g1", userUid: "u2" };
  await refuses(mod.createCommissionPayment, full, {}, "unauthenticated");
  await refuses(mod.createCommissionPayment, full, signedIn("u1"), "permission-denied");
  await refuses(mod.saveCreditInvoice, {}, {}, "unauthenticated");
  await refuses(mod.saveCreditInvoice, { userUid: "u2" }, signedIn("u1"), "permission-denied");
});
