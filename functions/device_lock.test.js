// node --test device_lock.test.js
// One phone per player: what the server reads from a call and what it answers.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./device_lock");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    decideDeviceRequest: "callable",
    deviceCheckIn: "callable",
    deviceResetBinding: "callable",
    requestDeviceApproval: "callable",
    startDeviceTransfer: "callable",
    transferDevice: "callable",
  });
});

test("the device sent by the phone is trimmed and capped", () => {
  assert.deepEqual(t._deviceFromCall({ deviceId: " abc ", deviceName: "x".repeat(100), platform: "Android" }), {
    id: "abc", name: "x".repeat(60), platform: "android",
  });
  assert.equal(t._deviceFromCall({ deviceId: "a", platform: "web" }).platform, "");
  assert.deepEqual(t._deviceFromCall(null), { id: "", name: "", platform: "" });
});

test("a person is named by their full name, else their email", () => {
  assert.equal(t._personName({ firstName: "Sara", lastName: "Ali" }), "Sara Ali");
  assert.equal(t._personName({ firstName: "Sara" }), "Sara");
  assert.equal(t._personName({ email: "s@x.com" }), "s@x.com");
  assert.equal(t._personName(null), "");
});

test("only a player on a second phone is locked", () => {
  const now = Date.now();
  const player = { role: "player", boundDeviceId: "A", boundDevice: { name: "Pixel", platform: "android" } };
  assert.equal(t._deviceStatusFor(player, { id: "A" }, true, now).status, "ok");
  assert.equal(t._deviceStatusFor(player, { id: "B" }, true, now).status, "locked");
  assert.equal(t._deviceStatusFor(player, { id: "B" }, false, now).status, "off");
  assert.equal(t._deviceStatusFor({ ...player, role: "coach" }, { id: "B" }, true, now).status, "exempt");
  assert.equal(t._deviceStatusFor({ role: "player" }, { id: "B" }, true, now).status, "ok", "first phone binds");
});

test("moving the account yourself is off, so no transfers are offered", () => {
  const s = t._deviceStatusFor({ role: "player", phone: "0791234567" }, { id: "A" }, true, Date.now());
  assert.equal(t.DEVICE_SELF_TRANSFER, false);
  assert.equal(s.selfTransfer, false);
  assert.equal(s.transfersLeft, 0);
  assert.equal(s.nextTransferAtMs, 0);
  assert.equal(s.hasPhone, true);
});

test("a call with no device id is refused", () => {
  assert.throws(() => t._requireDevice({ id: "" }), { code: "invalid-argument", message: "DEVICE_UNKNOWN" });
  assert.doesNotThrow(() => t._requireDevice({ id: "A" }));
});

test("device calls refuse signed-out callers and missing targets", async () => {
  for (const name of ["deviceCheckIn", "startDeviceTransfer", "transferDevice",
    "requestDeviceApproval", "decideDeviceRequest", "deviceResetBinding"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
  await refuses(mod.requestDeviceApproval, {}, signedIn(), "invalid-argument");
  await refuses(mod.decideDeviceRequest, {}, signedIn(), "invalid-argument");
  await refuses(mod.deviceResetBinding, {}, signedIn(), "invalid-argument");
});
