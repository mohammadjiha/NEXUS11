// node --test functions/admin_audit.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const a = require("./admin_audit");

const ts = (ms) => ({ toDate: () => new Date(ms) });

test("only tracked fields that really changed are reported", () => {
  const before = { role: "player", isActive: true, currentStreak: 3 };
  const after = { role: "coach", isActive: true, currentStreak: 4 };
  assert.deepEqual(a.diffFields(before, after, a.USER_FIELDS), [
    { field: "role", before: "player", after: "coach" },
  ]);
});

test("timestamps compare by value, not identity", () => {
  const before = { subscriptionEnd: ts(1000) };
  const after = { subscriptionEnd: ts(1000) };
  assert.deepEqual(a.diffFields(before, after, a.USER_FIELDS), []);
  const later = { subscriptionEnd: ts(2000) };
  assert.equal(a.diffFields(before, later, a.USER_FIELDS).length, 1);
});

test("a stamped write names its actor; an unstamped one does not", () => {
  const before = { lastEditedBy: "owner1", lastEditedAt: ts(1) };
  assert.equal(a.resolveActor(before, { lastEditedBy: "sa", lastEditedAt: ts(2) }), "sa");
  // Same stamp as before: this write did not stamp, so the old name must not
  // be blamed for it.
  assert.equal(a.resolveActor(before, { ...before, role: "coach" }), null);
  assert.equal(a.resolveActor(null, { lastEditedBy: "x", lastEditedAt: ts(5) }), "x");
  assert.equal(a.resolveActor(before, {}), null);
});

test("user actions are labelled by their most telling change", () => {
  const ch = (f) => [{ field: f }];
  assert.equal(a.userAction(null, {}, []), "user.create");
  assert.equal(a.userAction({}, null, []), "user.delete");
  assert.equal(a.userAction({}, { isActive: false }, ch("isActive")), "user.suspend");
  assert.equal(a.userAction({}, { isActive: true }, ch("isActive")), "user.activate");
  assert.equal(a.userAction({}, { isFrozen: true }, ch("isFrozen")), "user.freeze");
  assert.equal(a.userAction({}, {}, ch("amountPaid")), "user.subscription");
  assert.equal(a.userAction({}, {}, ch("aiDisabled")), "user.features");
  assert.equal(a.userAction({}, {}, ch("phone")), "user.update");
});

test("gym actions", () => {
  assert.equal(a.gymAction({}, { archived: true }, [{ field: "archived" }]), "gym.archive");
  assert.equal(a.gymAction({}, { isActive: false }, [{ field: "isActive" }]), "gym.suspend");
  assert.equal(a.gymAction({}, {}, [{ field: "ownerId" }]), "gym.owner");
  assert.equal(a.gymAction({}, {}, [{ field: "city" }]), "gym.update");
});

test("user label falls back from name to email to phone", () => {
  assert.equal(a.userLabel({ firstName: "علي", lastName: "" }), "علي");
  assert.equal(a.userLabel({ email: "x@y.z" }), "x@y.z");
  assert.equal(a.userLabel({ phone: "079" }), "079");
  assert.equal(a.userLabel(null), "");
});
