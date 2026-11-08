// node --test oversight.test.js
// Super-admin tools: none of them answers a caller who is not signed in.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses } = require("./test_support/endpoints");
const mod = require("./oversight");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    auditGymChanges: "document.write gyms/{gymId}",
    auditPaymentChanges: "document.write users/{uid}/payments/{paymentId}",
    auditUserChanges: "document.write users/{uid}",
    superAdminAiUsage: "callable",
    superAdminChangeEmail: "callable",
    superAdminForceSignOut: "callable",
    superAdminLoginLock: "callable",
  });
});

test("every super-admin tool refuses a signed-out caller", async () => {
  for (const name of ["superAdminForceSignOut", "superAdminChangeEmail", "superAdminLoginLock", "superAdminAiUsage"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
});

test("the audit helpers stay internal", () => {
  assert.ok(t._actorCache instanceof Map);
  for (const name of ["_assertSuperAdmin", "_actorInfo", "_writeAudit"]) {
    assert.equal(typeof t[name], "function", name);
    assert.equal(name in mod, false);
  }
});
