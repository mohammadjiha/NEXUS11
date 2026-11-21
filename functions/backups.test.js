// node --test backups.test.js
// The nightly Firestore export: its schedule and the request it sends.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf } = require("./test_support/endpoints");
const mod = require("./backups");
const t = mod._internals;

test("deploys the nightly backup on its schedule", () => {
  assert.deepEqual(triggersOf(mod), {
    scheduledFirestoreBackup: "schedule 0 2 * * * Asia/Amman",
  });
});

test("exports every collection into a dated folder of the default bucket", () => {
  const { day, request } = t._backupRequest("nexus-90e55", undefined, Date.UTC(2026, 10, 20, 23));
  assert.equal(day, "2026-11-20");
  assert.deepEqual(request, {
    name: "projects/nexus-90e55/databases/(default)",
    outputUriPrefix: "gs://nexus-90e55-firestore-backups/2026-11-20",
    collectionIds: [],
  });
});

test("BACKUP_BUCKET overrides the bucket, with or without gs://", () => {
  const a = t._backupRequest("p", "gs://my-bucket/", 0).request.outputUriPrefix;
  const b = t._backupRequest("p", "my-bucket", 0).request.outputUriPrefix;
  assert.equal(a, "gs://my-bucket/1970-01-01");
  assert.equal(b, "gs://my-bucket/1970-01-01");
});
