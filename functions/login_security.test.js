// node --test login_security.test.js
// Sign-in lockout settings, masked emails and the guards on recovery calls.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./login_security");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    checkLoginLock: "callable",
    recordLoginResult: "callable",
    resetPasswordViaPhone: "callable",
    syncMyAccountRecovery: "callable",
    syncPhoneKey: "document.write users/{uid}",
  });
});

test("five failed sign-ins lock the account for fifteen minutes", () => {
  assert.equal(t.MAX_LOGIN_ATTEMPTS, 5);
  assert.equal(t.LOGIN_LOCKOUT_MS, 15 * 60 * 1000);
});

test("a masked email keeps the first and last letter and the domain", () => {
  assert.equal(t._maskEmail("sara@x.com"), "s**a@x.com");
  assert.equal(t._maskEmail("ab@x.com"), "a*@x.com");
  assert.equal(t._maskEmail("a@x.com"), "a*@x.com");
  assert.equal(t._maskEmail("abcdefghijklmnop@x.com"), "a********p@x.com", "at most eight stars");
});

test("something that is not an email masks to nothing", () => {
  assert.equal(t._maskEmail(""), "");
  assert.equal(t._maskEmail(null), "");
  assert.equal(t._maskEmail("@x.com"), "");
  assert.equal(t._maskEmail("no-at-sign"), "");
});

test("recovery calls refuse callers who have not proven who they are", async () => {
  await refuses(mod.checkLoginLock, {}, {}, "invalid-argument");
  await refuses(mod.recordLoginResult, {}, {}, "invalid-argument");
  await refuses(mod.resetPasswordViaPhone, {}, {}, "unauthenticated");
  await refuses(mod.syncMyAccountRecovery, {}, {}, "unauthenticated");
});
