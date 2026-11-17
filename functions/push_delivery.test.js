const test = require("node:test");
const assert = require("node:assert/strict");
const {deliverPush} = require("./push_delivery");
function harness(legacy, tokens) {
  const userData = {fcmToken: legacy};
  const records = tokens.map(token => ({token, exists: true}));
  const refs = records.map(data => ({data}));
  const snap = ref => ({exists: ref === user ? true : (ref.data?.exists ?? false),
    data: () => ref === user ? userData : ref.data});
  const user = {
    id: "u",
    get: async () => snap(user),
    collection: () => ({get: async () => ({docs: refs.map(ref => ({...snap(ref), ref}))})}),
    firestore: {doc: () => ({get:async () => ({exists:false,data:() => undefined})}), runTransaction: async fn => fn({
      get: async ref => snap(ref),
      delete: ref => {ref.data.exists = false;},
      update: (_, data) => Object.assign(userData, data),
    })},
  };
  return {user, userData, records};
}
test("sends to both devices and deduplicates the legacy token", async () => {
  const h = harness("a", ["a", "b"]);
  const sent = [];
  assert.equal(await deliverPush(h.user, async t => sent.push(t), () => null), "sent");
  assert.deepEqual(sent.sort(), ["a", "b"]);
});
test("one dead device does not suppress or delete a working device", async () => {
  const h = harness("a", ["a", "b"]);
  assert.equal(await deliverPush(h.user, async t => {
    if (t === "a") throw {code: "messaging/registration-token-not-registered"};
  }, () => null), "sent");
  assert.equal(h.records[0].exists, false);
  assert.equal(h.records[1].exists, true);
  assert.equal(h.userData.fcmToken, null);
});
test("a registration rotated during delivery is retained", async () => {
  const h = harness("a", ["a"]);
  assert.equal(await deliverPush(h.user, async () => {
    h.records[0].token = "new";
    h.userData.fcmToken = "new";
    throw {code: "messaging/registration-token-not-registered"};
  }, () => null), "token_dead");
  assert.equal(h.records[0].exists, true);
  assert.equal(h.userData.fcmToken, "new");
});
test("invalid payload does not delete a token; missing token is explicit", async () => {
  const h = harness("a", ["a"]);
  assert.equal(await deliverPush(h.user, async () => {
    throw {code: "messaging/invalid-argument"};
  }, () => null), "failed");
  assert.equal(h.records[0].exists, true);
  assert.equal(await deliverPush(harness(null, []).user, async () => {}, () => null), "no_token");
});
test("Apple refusing Firebase's APNs credentials is reported as apns_key", async () => {
  for (const code of ["messaging/third-party-auth-error", "messaging/invalid-apns-credentials"]) {
    const h = harness("a", []);
    assert.equal(await deliverPush(h.user, async () => { throw {code}; }, () => null), "apns_key");
    assert.equal(h.userData.fcmToken, "a");
  }
});
