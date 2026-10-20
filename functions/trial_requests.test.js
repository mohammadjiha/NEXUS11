// node --test functions/trial_requests.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const t = require("./trial_requests");

const S = t.STATUS;

test("only the super admin decides a pending request", () => {
  for (const to of [S.approved, S.active, S.rejected, S.needsInfo]) {
    assert.equal(t.canTransition(S.pending, to, "admin"), true, to);
    assert.equal(t.canTransition(S.pending, to, "requester"), false, to);
    assert.equal(t.canTransition(S.pending, to, "system"), false, to);
  }
});

test("the requester can only answer a question or start an approved trial", () => {
  assert.equal(t.canTransition(S.needsInfo, S.pending, "requester"), true);
  assert.equal(t.canTransition(S.approved, S.active, "requester"), true);
  assert.equal(t.canTransition(S.needsInfo, S.approved, "requester"), false);
  assert.equal(t.canTransition(S.rejected, S.pending, "requester"), false);
  assert.equal(t.canTransition(S.expired, S.active, "requester"), false);
});

test("a decided request cannot be decided again", () => {
  for (const from of [S.approved, S.active, S.rejected, S.expired, S.member]) {
    for (const to of [S.approved, S.active, S.rejected, S.needsInfo]) {
      assert.equal(t.canTransition(from, to, "admin"), false, `${from}→${to}`);
    }
  }
});

test("only the system expires a trial or marks it a member", () => {
  assert.equal(t.canTransition(S.active, S.expired, "system"), true);
  assert.equal(t.canTransition(S.active, S.member, "system"), true);
  assert.equal(t.canTransition(S.expired, S.member, "system"), true);
  assert.equal(t.canTransition(S.active, S.expired, "admin"), false);
  assert.equal(t.canTransition(S.rejected, S.member, "system"), false);
});

test("submission: name and goal required, no extra fields kept", () => {
  const ok = t.validateSubmission({
    name: "  عدي   محمد ", city: "عمّان", goal: "strength", injuries: "ركبة", role: "super_admin",
  });
  assert.deepEqual(ok, { name: "عدي محمد", city: "عمّان", goal: "strength", goalNote: null });
  assert.throws(() => t.validateSubmission({ name: "x", goal: "strength" }), t.TrialError);
  assert.throws(() => t.validateSubmission({ name: "عدي", goal: "admin" }), t.TrialError);
  assert.equal(t.validateSubmission({ name: "عدي", goal: "fitness", city: "" }).city, null);
  assert.equal(t.validateSubmission({ name: "a".repeat(500), goal: "fitness" }).name.length, t.LIMITS.name);
});

test("decision: approve defaults, bounds and unknown features dropped", () => {
  const a = t.validateDecision({ decision: "approve" });
  assert.equal(a.days, t.LIMITS.defaultDays);
  assert.deepEqual(a.features, [...t.DEFAULT_FEATURES]);
  assert.equal(a.startMode, "first_login");
  const b = t.validateDecision({
    decision: "approve", days: 7, features: ["nutrition", "nutrition", "isSuperAdmin", "proFoodScan"],
    startMode: "on_approval",
  });
  assert.deepEqual(b.features, ["nutrition", "proFoodScan"]);
  assert.equal(b.startMode, "on_approval");
  assert.throws(() => t.validateDecision({ decision: "approve", days: 0 }), t.TrialError);
  assert.throws(() => t.validateDecision({ decision: "approve", days: 91 }), t.TrialError);
  assert.throws(() => t.validateDecision({ decision: "approve", days: 2.5 }), t.TrialError);
  assert.throws(() => t.validateDecision({ decision: "approve", features: ["nope"] }), t.TrialError);
  assert.throws(() => t.validateDecision({ decision: "needs_info", question: "" }), t.TrialError);
  assert.equal(t.validateDecision({ decision: "reject" }).reason, null);
  assert.throws(() => t.validateDecision({ decision: "delete" }), t.TrialError);
});

test("one open request per phone, three in total", () => {
  assert.equal(t.checkPhoneAllowance(null, []).ok, true);
  assert.equal(t.checkPhoneAllowance({ count: 2 }, [{ id: "a", status: S.rejected }]).ok, true);
  const open = t.checkPhoneAllowance({ count: 1 }, [{ id: "a", status: S.needsInfo }]);
  assert.deepEqual(open, { ok: false, reason: "open", requestId: "a" });
  assert.deepEqual(t.checkPhoneAllowance({ count: 3 }, [{ id: "a", status: S.expired }]),
    { ok: false, reason: "limit" });
});

test("maintenance: remind once at 2 days and on the last day, then expire", () => {
  const D = t.DAY_MS;
  const now = 1_000 * D;
  const active = (left, sent = []) => ({ status: S.active, endsAtMs: now + left, remindersSent: sent });
  assert.deepEqual(t.maintenanceAction(active(2 * D + 5), now), { kind: "remind", daysLeft: 2 });
  assert.equal(t.maintenanceAction(active(2 * D + 5, [2]), now), null);
  assert.equal(t.maintenanceAction(active(1 * D + 5), now), null);
  assert.deepEqual(t.maintenanceAction(active(5), now), { kind: "remind", daysLeft: 0 });
  assert.deepEqual(t.maintenanceAction(active(0), now), { kind: "expire", why: "ended" });
  assert.deepEqual(
    t.maintenanceAction({ status: S.approved, activateByMs: now - 1 }, now),
    { kind: "expire", why: "never_started" });
  assert.equal(t.maintenanceAction({ status: S.approved, activateByMs: now + D }, now), null);
  assert.equal(t.maintenanceAction({ status: S.expired, endsAtMs: now - D }, now), null);
});

test("an approved trial that is never opened still has an end", () => {
  const D = t.DAY_MS;
  assert.equal(t.provisionalEnd(0, 14), (t.LIMITS.activationWindowDays + 14) * D);
  assert.deepEqual(t.trialWindow(10, 3), { startMs: 10, endMs: 10 + 3 * D });
});

test("name split for the user document", () => {
  assert.deepEqual(t.splitName("عدي محمد الأحمد"), { firstName: "عدي", lastName: "محمد الأحمد" });
  assert.deepEqual(t.splitName("عدي"), { firstName: "عدي", lastName: "" });
});
