// node --test accounts.test.js
// Player accounts: generated sign-in emails and the guards on account calls.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./accounts");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    auditPlayerAccounts: "callable",
    deleteMyAccount: "callable",
    deletePlayerAccount: "callable",
    fixGymPlayerEmails: "callable",
    updatePlayerPassword: "callable",
  });
});

test("Arabic names are transliterated to plain Latin letters", () => {
  assert.equal(t._transliterate("محمد"), "mhmd");
  assert.equal(t._transliterate("علي"), "aly");
  assert.equal(t._transliterate("الحسن"), "alhsn");
  assert.equal(t._transliterate("John Smith"), "johnsmith");
  assert.equal(t._transliterate("مُحَمَّد"), "mhmd", "diacritics are dropped");
});

test("a name with nothing to transliterate falls back to 'player'", () => {
  assert.equal(t._transliterate(""), "player");
  assert.equal(t._transliterate(null), "player");
  assert.equal(t._transliterate("123 !!"), "player");
});

test("a generated email is first.last.random at gmail", () => {
  const e = t._genEmail("محمد", "علي");
  assert.match(e, /^mhmd\.aly\.[a-z2-9]{6}@gmail\.com$/);
  assert.notEqual(t._genEmail("Sara", "Ali"), t._genEmail("Sara", "Ali"));
});

test("emails the old flows produced are recognised as needing repair", () => {
  for (const bad of ["", "  ", "سارة@gmail.com", "sara@gym.nexus", "u1234567890@x.com",
    "p0912345@x.com", "sara@gym-12.com"]) {
    assert.equal(t._isBadEmail(bad), true, bad);
  }
  assert.equal(t._isBadEmail("sara.ali.k3x9pq@gmail.com"), false);
});

test("account calls refuse signed-out callers and missing input", async () => {
  for (const name of ["deletePlayerAccount", "deleteMyAccount", "fixGymPlayerEmails", "auditPlayerAccounts"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
  await refuses(mod.deletePlayerAccount, {}, signedIn(), "invalid-argument");
  await refuses(mod.fixGymPlayerEmails, {}, signedIn(), "invalid-argument");
  await refuses(mod.updatePlayerPassword, { targetUid: "p1", newPassword: "123" }, signedIn(), "invalid-argument");
});
