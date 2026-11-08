// node --test support.test.js
// Support tickets, feedback and content reports are all Firestore triggers.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf } = require("./test_support/endpoints");
const mod = require("./support");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    onContentReportCreated: "document.create contentReports/{id}",
    onFeedbackCreated: "document.create feedback/{id}",
    onSupportMessageCreated: "document.create supportTickets/{ticketId}/messages/{messageId}",
  });
});

test("every feedback kind the app sends has an Arabic label", () => {
  for (const kind of ["bug", "idea", "support", "app_issue", "sponsor"]) {
    assert.equal(typeof t._FEEDBACK_LABELS[kind], "string", kind);
    assert.ok(t._FEEDBACK_LABELS[kind].length > 0);
  }
});
