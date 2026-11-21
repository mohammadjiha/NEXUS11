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

test("invoice money fields come from Stripe metadata, not from the request", () => {
  const meta = {
    gymId: "g1", userUid: "u1", playerName: "Ali", operationType: "add_player",
    months: "3", monthlyPrice: "30", commissionJod: "4.5", creditUsed: "2", rate: "0.05",
  };
  // A request that tries to relabel the payment and skip the credit it used.
  const req = { playerName: "X", months: 12, monthlyPrice: 1, commissionJod: 0.01, rate: 0.03, creditUsed: 0 };
  assert.deepEqual(t._invoiceFields(meta, req), {
    playerName: "Ali", operationType: "add_player", months: 3, monthlyPrice: 30,
    rate: 0.05, commissionJod: 4.5, creditUsed: 2,
  });
});

test("bulk payments use the total commission and fall back for display fields", () => {
  const meta = { userUid: "u1", operationType: "bulk_import", totalCommissionJod: "12.6", creditUsed: "0" };
  const f = t._invoiceFields(meta, { playerName: "5 players", creditUsed: 99 });
  assert.equal(f.commissionJod, 12.6);
  assert.equal(f.playerName, "5 players");
  assert.equal(f.creditUsed, 0, "the request can never set the credit");
});

test("a credit amount is never negative", () => {
  assert.equal(t._invoiceFields({ creditUsed: "-5" }, {}).creditUsed, 0);
});
