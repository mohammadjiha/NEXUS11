const test = require("node:test");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const fs = require("node:fs");
function harness() {
  const source = fs.readFileSync(require.resolve("./club360"), "utf8");
  const records = new Map();
  const context = {
    exports: {}, require,
    functions: {firestore: {document: () => ({onWrite: fn => fn})}},
    FieldValue: {serverTimestamp: () => 123},
    _logCoachAction: async () => {},
    getFirestore: () => ({collection: () => ({doc: uid => ({
      collection: () => ({doc: id => ({create: async data => {
        const key = uid + "/" + id;
        if (records.has(key)) throw {code: 6};
        records.set(key, data);
      }})}),
    })})}),
  };
  vm.runInNewContext(source.slice(source.indexOf("function nutritionPlanChanged("),
    source.indexOf("// ─── onProgressNoteWritten")), context);
  const snap = data => ({exists: data != null, data: () => data});
  return {
    records,
    call: (before, after, eventId = "event-1") =>
      context.exports.onCoachNutritionWritten({before: snap(before), after: snap(after)},
        {eventId, params: {uid: "player"}}),
  };
}
test("new nutrition plan creates one routed notification despite event retry", async () => {
  const h = harness();
  const plan = {coachUid: "coach", meals: [{name: "Lunch"}]};
  await h.call(null, plan);
  await h.call(null, plan);
  assert.equal(h.records.size, 1);
  const notification = [...h.records.values()][0];
  assert.equal(notification.type, "nutrition_plan_updated");
  assert.equal(notification.route, "/dashboard?tab=nutrition");
  assert.equal(notification.senderId, "coach");
});
test("metadata-only writes and deletion do not notify; meal change does", async () => {
  const h = harness();
  const plan = {coachUid: "coach", meals: [{name: "Lunch"}]};
  await h.call(plan, {...plan, updatedAt: 456});
  await h.call(plan, null);
  assert.equal(h.records.size, 0);
  await h.call(plan, {...plan, meals: [{name: "Dinner"}]}, "event-2");
  assert.equal(h.records.size, 1);
});
