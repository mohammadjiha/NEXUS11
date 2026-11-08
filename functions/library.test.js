// node --test library.test.js
// The shared exercise and food library: submissions, names and their keys.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./library");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    onMachineReport: "document.create gyms/{gymId}/machine_reports/{reportId}",
    reviewLibrarySubmission: "callable",
    submitLibraryItem: "callable",
  });
});

test("players, independents and coaches may submit, others may not", () => {
  for (const r of ["player", "independent", "coach"]) assert.ok(t.LIB_SUBMITTER_ROLES.has(r));
  for (const r of ["owner", "vendor", "super_admin"]) assert.ok(!t.LIB_SUBMITTER_ROLES.has(r));
});

test("an item is shown by its Arabic name when it has one", () => {
  assert.equal(t._libDisplayName("exercise", { Name: "Squat", NameAr: "سكوات" }), "سكوات");
  assert.equal(t._libDisplayName("exercise", { Name: "Squat" }), "Squat");
  assert.equal(t._libDisplayName("food", { name: "Rice", nameAr: "رز" }), "رز");
  assert.equal(t._libDisplayName("food", { name: "Rice" }), "Rice");
});

test("duplicate keys come from both names, folded and de-duplicated", () => {
  const keys = t._libKeys("food", { name: "Brown Rice", nameAr: "رز بني" });
  assert.equal(keys.length, 2);
  assert.ok(keys.includes("brownrice"));
  assert.deepEqual(t._libKeys("exercise", { Name: "Squat", NameAr: "" }), ["squat"]);
  assert.deepEqual(t._libKeys("food", { name: "A" }), [], "one letter is no key");
});

test("an invalid submission is refused as invalid-argument", () => {
  assert.throws(() => t._libValidate("food", {}, []), { code: "invalid-argument" });
  assert.throws(() => t._libValidate("food", null, []), { code: "invalid-argument" });
});

test("a submitted food is saved privately as a one-serving item", () => {
  const doc = t._libPrivateDoc("food", { name: "Rice", nameAr: "رز" }, "s1", "pending");
  assert.equal(doc.id, "sub_s1");
  assert.equal(doc.servings, 1);
  assert.equal(doc.source, "submission");
  assert.equal(doc.status, "pending");
  assert.ok(Array.isArray(doc.namePrefixes) && doc.namePrefixes.length > 0);
  const ex = t._libPrivateDoc("exercise", { Name: "Squat" }, "s2", "approved");
  assert.equal(ex.submissionId, "s2");
  assert.equal(ex.Name, "Squat");
});

test("library calls refuse signed-out callers and unknown kinds", async () => {
  await refuses(mod.submitLibraryItem, {}, {}, "unauthenticated");
  await refuses(mod.submitLibraryItem, { kind: "drink" }, signedIn(), "invalid-argument");
  await refuses(mod.reviewLibrarySubmission, {}, {}, "unauthenticated");
});
