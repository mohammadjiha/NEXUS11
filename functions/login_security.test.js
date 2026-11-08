// node --test login_security.test.js
// Auth recovery endpoints and compatibility behavior.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./login_security");

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    checkLoginLock: "callable",
    finalizeNativeMfaEnrollment: "callable",
    recordLoginResult: "callable",
    resetPasswordViaPhone: "callable",
    syncMyAccountRecovery: "callable",
    syncPhoneKey: "document.write users/{uid}",
  });
});

test("legacy login reporting cannot lock or unlock another account", async () => {
  for (const success of [true, false]) {
    const result = await mod.recordLoginResult.run(
      {email: "victim@example.com", success},
      {},
    );
    assert.deepEqual(result, {
      locked: false,
      attemptsRemaining: 5,
      lockedUntilMs: null,
    });
  }
});

test("recovery calls refuse callers who have not proven who they are", async () => {
  await refuses(mod.resetPasswordViaPhone, {}, {}, "unauthenticated");
  await refuses(mod.syncMyAccountRecovery, {}, {}, "unauthenticated");
  await refuses(mod.finalizeNativeMfaEnrollment, {}, {}, "unauthenticated");
});
