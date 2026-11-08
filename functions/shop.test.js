// node --test shop.test.js
// Every shop call needs a signed-in caller and names the order it acts on.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./shop");

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    cancelShopOrder: "callable",
    createShopPayment: "callable",
    markShopOrderDelivered: "callable",
    markShopOrderPreparing: "callable",
    requestShopOrderCancellation: "callable",
    respondShopOrderCancellation: "callable",
    verifyShopPayment: "callable",
  });
});

const calls = [
  "createShopPayment", "verifyShopPayment", "markShopOrderDelivered",
  "markShopOrderPreparing", "cancelShopOrder", "requestShopOrderCancellation",
  "respondShopOrderCancellation",
];

test("a signed-out caller is refused by every shop call", async () => {
  for (const name of calls) await refuses(mod[name], {}, {}, "unauthenticated");
});

test("a call without its product, payment or order is refused", async () => {
  for (const name of calls) await refuses(mod[name], {}, signedIn(), "invalid-argument");
});

test("refunds stay an internal helper, not a callable", () => {
  assert.equal(typeof mod._internals._cancelOrderAndRefund, "function");
  assert.equal(Object.keys(mod).includes("_internals"), false);
});
