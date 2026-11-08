// node --test trial.test.js
// Free trials: error mapping, request history and the guards on trial calls.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./trial");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    answerTrialRequest: "callable",
    checkTrialPhone: "callable",
    onTrialAccountJoinedGym: "document.update users/{uid}",
    reviewTrialRequest: "callable",
    startMyTrial: "callable",
    submitTrialRequest: "callable",
    trialMaintenance: "schedule 0 9 * * * Asia/Amman",
  });
});
const functions = require("firebase-functions");
const trialRules = require("./trial_requests");

test("errors reach the app as HttpsErrors with a usable code", () => {
  const own = new functions.https.HttpsError("not-found", "x");
  assert.equal(t._trialHttps(own), own);
  const rule = t._trialHttps(new trialRules.TrialError("failed-precondition", "TOO_SOON"));
  assert.equal(rule.code, "failed-precondition");
  assert.equal(rule.message, "TOO_SOON");
  const quiet = console.error;
  console.error = () => {};
  try {
    assert.equal(t._trialHttps(new Error("boom")).code, "internal");
  } finally {
    console.error = quiet;
  }
});

test("a history entry names who did it, and keeps a short note", () => {
  const h = t._trialHistory("approved", "sa1", "super_admin", "ok");
  assert.equal(h.status, "approved");
  assert.equal(h.by, "sa1");
  assert.equal(h.byRole, "super_admin");
  assert.equal(h.note, "ok");
  assert.ok(h.at);
  const sys = t._trialHistory("expired", null, "system");
  assert.equal(sys.by, "system");
  assert.equal("note" in sys, false);
  assert.equal(t._trialHistory("x", "a", "b", "n".repeat(500)).note.length, 300);
});

test("trial calls refuse callers who are not signed in", async () => {
  for (const name of ["submitTrialRequest", "answerTrialRequest", "reviewTrialRequest", "startMyTrial"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
  await refuses(mod.answerTrialRequest, {}, signedIn(), "invalid-argument");
});
