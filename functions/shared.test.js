// node --test shared.test.js
// Helpers more than one feature uses: phones, emails, days, devices, roles.
const test = require("node:test");
const assert = require("node:assert/strict");
require("./test_support/endpoints");
const s = require("./shared");

test("phone numbers normalise to +962 whatever way they were typed", () => {
  for (const typed of ["0791234567", "791234567", "962791234567", "+962791234567",
    "00962 79 123 4567", "(079) 123-4567", "٠٧٩١٢٣٤٥٦٧", "۰۷۹۱۲۳۴۵۶۷", "079‏1234567"]) {
    assert.equal(s.normalizePhone(typed), "+962791234567", typed);
  }
  assert.equal(s.normalizePhone("+44 20 7946 0958"), "+442079460958");
  assert.equal(s.normalizePhone(""), "");
  assert.equal(s.normalizePhone(null), "");
});

test("a phone key is digits only, and empty for a fragment", () => {
  assert.equal(s.phoneKeyOf("0791234567"), "962791234567");
  assert.equal(s.phoneKeyOf("079"), "");
  assert.equal(s.phoneKeyOf("+962"), "");
  assert.equal(s.phoneKeyOf(""), "");
});

test("email keys are trimmed and lower-cased", () => {
  assert.equal(s.normalizeEmailKey("  Sara@Gmail.COM "), "sara@gmail.com");
  assert.equal(s.normalizeEmailKey(null), "");
});

test("both spellings of the super admin role are recognised", () => {
  assert.equal(s._isSuperAdminRole("SuperAdmin"), true);
  assert.equal(s._isSuperAdminRole("super_admin"), true);
  assert.equal(s._isSuperAdminRole("admin"), false);
  assert.equal(s._isSuperAdminRole(null), false);
  assert.equal(s.COACH_ACTION_ROLES.has("coach"), true);
  assert.equal(s.COACH_ACTION_ROLES.has("player"), false);
});

test("day keys are Amman days, not UTC days", () => {
  assert.equal(s._dayKey(new Date("2026-11-08T20:59:00Z")), "2026-11-08");
  assert.equal(s._dayKey(new Date("2026-11-08T21:00:00Z")), "2026-11-09");
  assert.equal(s._daysBetweenKeys("2026-02-27", "2026-03-01"), 2);
  assert.equal(s._daysBetweenKeys("2026-03-01", "2026-02-27"), -2);
  assert.equal(s._dayKeyDaysAgo("2026-03-01", 1), "2026-02-28");
  assert.equal(s._dayKeyDaysAgo("2026-01-01", 1), "2025-12-31");
});

test("Amman's clock gives the day, the ISO weekday and the minute", () => {
  assert.deepEqual(s._ammanNow(new Date("2026-11-08T21:30:00Z")),
    { dateKey: "2026-11-09", weekday: 1, minutes: 30 });
  assert.deepEqual(s._ammanNow(new Date("2026-11-08T09:15:00Z")),
    { dateKey: "2026-11-08", weekday: 7, minutes: 12 * 60 + 15 });
});

test("a trophy week starts on Saturday", () => {
  assert.deepEqual(s._trophyDay(new Date("2026-11-08T12:00:00Z")), { day: "2026-11-08", week: "2026-11-07" });
  assert.deepEqual(s._trophyDay(new Date("2026-11-07T12:00:00Z")), { day: "2026-11-07", week: "2026-11-07" });
  assert.deepEqual(s._trophyDay(new Date("2026-11-13T12:00:00Z")), { day: "2026-11-13", week: "2026-11-07" });
});

test("a session's date is the server stamp, else the phone's", () => {
  const d = new Date("2026-01-01T10:00:00Z");
  assert.equal(s._sessionDate({ createdAt: { toDate: () => d } }), d);
  assert.equal(s._sessionDate({ timestampIso: "2026-01-02T00:00:00Z" }).toISOString(), "2026-01-02T00:00:00.000Z");
  assert.ok(s._sessionDate({}) instanceof Date);
});

test("timestamps of every stored shape read as milliseconds", () => {
  assert.equal(s._tsToMs(5), 5);
  assert.equal(s._tsToMs({ toMillis: () => 7 }), 7);
  assert.equal(s._tsToMs({ _seconds: 2 }), 2000);
  assert.equal(s._tsToMs("1970-01-01T00:00:01Z"), 1000);
  assert.equal(s._tsToMs("never"), 0);
  assert.equal(s._tsToMs(null), 0);
});

test("only self-service moves from the last 30 days count, oldest first", () => {
  const now = Date.now();
  const day = 86400000;
  const u = { deviceTransfers: [now - 40 * day, now - day, now - 5 * day, "junk"] };
  assert.deepEqual(s._recentDeviceTransfers(u, now), [now - 5 * day, now - day]);
  assert.deepEqual(s._recentDeviceTransfers({}, now), []);
  assert.equal(s.DEVICE_TRANSFER_LIMIT, 2);
});

test("only the player role is device-locked", () => {
  assert.equal(s._isPlayerAccount({ role: "Player" }), true);
  assert.equal(s._isPlayerAccount({ role: "coach" }), false);
  assert.equal(s._isPlayerAccount(null), false);
});

test("binding a device closes any open request", () => {
  const f = s._deviceBindFields({ id: "A", name: "Pixel", platform: "android" }, null);
  assert.equal(f.boundDeviceId, "A");
  assert.equal(f.boundDevice.name, "Pixel");
  assert.equal(f.deviceChangeRequested, false);
  assert.equal("deviceTransfers" in f, false);
  assert.deepEqual(s._deviceBindFields({ id: "A" }, [1, 2]).deviceTransfers, [1, 2]);
});

test("Auth failures become codes the app can act on", () => {
  const quiet = console.error;
  console.error = () => {};
  try {
    const code = (c) => s._authUpdateError({ code: c }, "u1");
    assert.deepEqual([code("auth/user-not-found").code, code("auth/user-not-found").message],
      ["data-loss", "auth-account-missing:u1"]);
    assert.equal(code("auth/user-disabled").code, "permission-denied");
    assert.equal(code("auth/email-already-exists").code, "already-exists");
    assert.equal(code("auth/weak-password").code, "invalid-argument");
    assert.equal(code("auth/other").code, "internal");
    assert.equal(s._authUpdateError(null, "u1").code, "internal");
  } finally {
    console.error = quiet;
  }
});

test("JOD converts to USD at the fixed rate", () => {
  assert.equal(s.JOD_TO_USD, 1.41);
  assert.equal(typeof s.getStripe, "function");
});

test("a push shows a title and a text, or whichever one there is as the message", () => {
  assert.deepEqual(s._pushText("Title", "Text"), { title: "Title", body: "Text" });
  assert.deepEqual(s._pushText("Only a title", ""), { body: "Only a title" });
  assert.deepEqual(s._pushText("", "  Only a text  "), { body: "Only a text" });
  assert.deepEqual(s._pushText(undefined, null), { body: "" });
});

test("every super admin spelling that is queried for is one the role check accepts", () => {
  for (const role of s._SUPER_ADMIN_ROLE_SPELLINGS) {
    assert.equal(s._isSuperAdminRole(role), true, role);
  }
  assert.ok(s._SUPER_ADMIN_ROLE_SPELLINGS.includes("superadmin"));
});
