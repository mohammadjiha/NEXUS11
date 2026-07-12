/**
 * Uploads the curated food database to Firestore, replacing the old bloated
 * `foods` collection.
 *
 * Usage:
 *   1. cd tool
 *   2. npm install firebase-admin
 *   3. Download a service-account key from Firebase Console
 *      (Project settings > Service accounts > Generate new private key)
 *      and save it as tool/serviceAccountKey.json
 *   4. node upload_foods.js            -> wipes old docs, uploads new ones
 *      node upload_foods.js --dry-run  -> shows counts only, writes nothing
 */
// Modular firebase-admin API (works on firebase-admin v10+ / Node 18-24).
// The old `admin.credential.cert` namespace is undefined on newer versions,
// which is what threw "Cannot read properties of undefined (reading 'cert')".
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const fs = require('fs');
const path = require('path');

const DRY = process.argv.includes('--dry-run');
const serviceAccount = require(path.join(__dirname, 'serviceAccountKey.json'));
initializeApp({ credential: cert(serviceAccount) });
const db = getFirestore();

const foods = JSON.parse(
  fs.readFileSync(path.join(__dirname, 'foods_db.json'), 'utf8')
);

async function wipeCollection() {
  const col = db.collection('foods');
  let deleted = 0;
  for (;;) {
    const snap = await col.limit(400).get();
    if (snap.empty) break;
    const batch = db.batch();
    snap.docs.forEach((d) => batch.delete(d.ref));
    await batch.commit();
    deleted += snap.size;
    console.log(`deleted ${deleted} old docs...`);
  }
  return deleted;
}

async function upload() {
  let written = 0;
  for (let i = 0; i < foods.length; i += 400) {
    const batch = db.batch();
    foods.slice(i, i + 400).forEach((item) => {
      const { id, ...doc } = item;
      batch.set(db.collection('foods').doc(id), doc);
    });
    await batch.commit();
    written += Math.min(400, foods.length - i);
    console.log(`uploaded ${written}/${foods.length}...`);
  }
}

(async () => {
  console.log(`foods_db.json contains ${foods.length} items`);
  if (DRY) return console.log('dry run — nothing written.');
  const del = await wipeCollection();
  console.log(`old collection wiped (${del} docs). uploading...`);
  await upload();
  console.log('done ✅');
  process.exit(0);
})().catch((e) => { console.error(e); process.exit(1); });
