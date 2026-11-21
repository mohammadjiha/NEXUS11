// Cloud Functions: backups. Loaded by index.js.
//
// A nightly export of the whole Firestore database to a Cloud Storage bucket,
// so a bad deploy, a buggy script or a deleted collection can be undone. The
// export is Google's managed one: it does not read documents through this
// function, so it costs nothing in reads and finishes on its own after the
// function returns.
//
// One-time setup (docs/LAUNCH_CHECKLIST.md, item 10, has the exact commands):
//  1. Create the bucket (default gs://<project>-firestore-backups) with a
//     lifecycle rule that deletes exports older than 30 days.
//  2. Give the functions' service account the "Cloud Datastore Import Export
//     Admin" role, and "Storage Admin" on that bucket.
// BACKUP_BUCKET in functions/.env overrides the bucket.
//
// Every run is logged in /backupRuns/{day} (Admin SDK only, closed in
// firestore.rules) so the super admin can see the last good backup.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");

function _projectId() {
  return process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT || "";
}

// gs://bucket/YYYY-MM-DD — one folder per night, so a restore picks a date.
function _backupRequest(projectId, bucket, now) {
  const base = (bucket || `gs://${projectId}-firestore-backups`).replace(/\/+$/, "");
  const day = new Date(now).toISOString().slice(0, 10);
  return {
    day,
    request: {
      name: `projects/${projectId}/databases/(default)`,
      outputUriPrefix: `${base.startsWith("gs://") ? base : "gs://" + base}/${day}`,
      // Empty = every collection, including ones added after this was written.
      collectionIds: [],
    },
  };
}

exports.scheduledFirestoreBackup = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .pubsub.schedule("0 2 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const projectId = _projectId();
    const { day, request } = _backupRequest(projectId, process.env.BACKUP_BUCKET, Date.now());
    const log = getFirestore().collection("backupRuns").doc(day);
    // Loaded here, not at the top, to keep the CLI's deploy discovery fast.
    const client = new (require("firebase-admin").firestore.v1.FirestoreAdminClient)();
    try {
      const [operation] = await client.exportDocuments(request);
      await log.set({
        ok: true,
        outputUriPrefix: request.outputUriPrefix,
        operation: operation.name || "",
        startedAt: FieldValue.serverTimestamp(),
      });
      console.log(`Firestore backup started: ${request.outputUriPrefix}`);
    } catch (e) {
      // Logged as an error so it shows in Cloud Logging / error alerts; the
      // run record makes a missed night visible without opening the console.
      console.error("Firestore backup FAILED", e);
      await log.set({
        ok: false,
        error: String((e && e.message) || e).slice(0, 500),
        startedAt: FieldValue.serverTimestamp(),
      });
      throw e;
    }
  });

// Tests only — kept out of the deployed exports.
Object.defineProperty(exports, "_internals", {
  enumerable: false,
  value: { _backupRequest },
});
