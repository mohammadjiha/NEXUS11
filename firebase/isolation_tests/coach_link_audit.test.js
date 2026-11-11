// Run: node --test firebase/isolation_tests/coach_link_audit.test.js   (no emulator needed)
const test = require("node:test");
const assert = require("node:assert");
const { auditCoachLinks } = require("../coach_link_audit.js");

const users = [
  { id: "c1", role: "coach", gymId: "g1" },
  { id: "c2", role: "coach", gymId: "g2" },
  { id: "c3", role: "coach", gymId: "g1" },
  { id: "o1", role: "owner", gymId: "g1" },
  { id: "pOk", role: "player", gymId: "g1", assignedCoachUid: "c1" },
  { id: "pNone", role: "player", gymId: "g1" },
  { id: "pBlank", role: "player", gymId: "g1", assignedCoachUid: "  " },
  { id: "pGone", role: "player", gymId: "g1", assignedCoachUid: "deleted" },
  { id: "pOwner", role: "player", gymId: "g1", assignedCoachUid: "o1" },
  { id: "pPlayer", role: "player", gymId: "g1", assignedCoachUid: "pOk" },
  { id: "pAway", role: "player", gymId: "g1", assignedCoachUid: "c2" },
  { id: "pNoGym", role: "player", gymId: "" },
];

test("every way a player's link would hide their record from the coach is listed", () => {
  const r = auditCoachLinks(users);
  assert.strictEqual(r.players, 7);
  assert.strictEqual(r.linked, 2, "pOk, and pOwner coached by the owner");
  assert.deepStrictEqual(r.noCoach, ["pNone", "pBlank"]);
  assert.deepStrictEqual(r.coachMissing, ["pGone"]);
  assert.deepStrictEqual(r.notACoach, ["pPlayer"]);
  assert.deepStrictEqual(r.otherGym, ["pAway"]);
  assert.deepStrictEqual(r.coachesWithoutPlayers.sort(), ["c2", "c3"]);
  assert.strictEqual(r.ready, false);
});

test("all linked: ready", () => {
  const r = auditCoachLinks([users[0], users[4]]);
  assert.strictEqual(r.ready, true);
});

test("the report carries ids and counts only, never names, emails or health data", () => {
  const r = auditCoachLinks([
    { id: "p", role: "player", gymId: "g", email: "x@y.z", firstName: "A", healthScreen: { answers: { injury: true } } },
  ]);
  assert.ok(!JSON.stringify(r).includes("x@y.z"));
  assert.ok(!JSON.stringify(r).includes("injury"));
});
