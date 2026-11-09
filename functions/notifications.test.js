// node --test notifications.test.js
// Public profile records and the ids a push notification may carry.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf } = require("./test_support/endpoints");
const mod = require("./notifications");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    onCommunityComment: "document.create communityPosts/{postId}/comments/{commentId}",
    onCommunityLike: "document.update communityPosts/{postId}",
    onNotificationCreated: "document.create users/{userId}/notifications/{notifId}",
    syncPublicProfile: "document.write users/{uid}",
  });
});

test("a public profile shows the top records, heaviest first", () => {
  const top = t.topRecords({ a: 100, b: "50", c: 0, d: -3, e: "x", f: 120 }, 2);
  assert.deepEqual(top, { f: 120, a: 100 });
  assert.deepEqual(Object.keys(top), ["f", "a"]);
  assert.deepEqual(t.topRecords({ b: "50" }, 5), { b: 50 });
  assert.deepEqual(t.topRecords(null, 3), {});
});

test("a push carries only short string ids from the allowed list", () => {
  assert.deepEqual(t._linkIds({
    chatId: "c1",
    postId: "",
    playerId: 5,
    senderName: "x".repeat(129),
    senderId: "s1",
    secret: "nope",
  }), { chatId: "c1", senderId: "s1" });
  assert.deepEqual(t._linkIds(null), {});
});

test("a notification with only a title, or only a text, is still pushed", () => {
  const t = mod._internals;
  assert.deepEqual(t._pushFor({ title: "Gym closed tomorrow", body: "" }),
    { title: "🔔 Gym closed tomorrow", body: "" });
  assert.deepEqual(t._pushFor({ title: "  ", body: "Bring your card" }),
    { title: "🔔 Bring your card", body: "" });
  assert.equal(t._pushFor({ title: "", body: "" }), null);
  assert.equal(t._pushFor({}), null);
  assert.equal(t._pushFor(null), null);
});

test("the push headline gets the type's emoji unless it already opens with one", () => {
  const t = mod._internals;
  assert.deepEqual(t._pushFor({ title: "Hello", body: "Text", type: "info" }),
    { title: "ℹ️ Hello", body: "Text" });
  assert.deepEqual(t._pushFor({ title: "⏰ Late", body: "Text", type: "payment_reminder" }),
    { title: "⏰ Late", body: "Text" });
  assert.deepEqual(t._pushFor({ title: "From the top", body: "Text", type: "super_admin_message" }),
    { title: "📣 From the top", body: "Text" });
});
