// node --test meal_orders.test.js
// Meal orders: kitchen hours and the reasons an order is refused.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf } = require("./test_support/endpoints");
const mod = require("./meal_orders");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    autoConfirmMealDeliveries: "schedule 0 * * * * Asia/Amman",
    onMealDelivered: "document.update mealOrders/{orderId}",
    onMealOrderCancelled: "document.update mealOrders/{orderId}",
    onMealOrderCreated: "document.create mealOrders/{orderId}",
    onMealOrderReady: "document.update mealOrders/{orderId}",
    onMealRated: "document.update mealOrders/{orderId}",
    onVendorStatusChanged: "document.update vendors/{vendorId}",
  });
});

test("kitchen hours are read as minutes after midnight", () => {
  assert.equal(t._hhmm("08:30"), 510);
  assert.equal(t._hhmm("8:05"), 485);
  assert.equal(t._hhmm(" 23:59 "), 1439);
  assert.equal(t._hhmm("8"), null);
  assert.equal(t._hhmm(""), null);
  assert.equal(t._hhmm(null), null);
});

test("every refusal reason has an Arabic explanation", () => {
  for (const why of ["closed", "closed_today", "after_cutoff", "full", "sold_out",
    "offer_over", "price_changed", "unavailable", "below_minimum", "invalid"]) {
    assert.ok(t._REFUSE_AR[why], why);
  }
});
