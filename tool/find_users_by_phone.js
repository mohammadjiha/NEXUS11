/**
 * Lists every account that uses a given phone number — and, only when asked,
 * deletes them — so the number can be registered again (e.g. for the Super
 * Admin's own 2FA).
 *
 * SAFE BY DEFAULT: without --delete it only PRINTS what it found.
 *
 * Usage (from the project root):
 *   1. cd tool && npm install firebase-admin
 *   2. Put a service-account key at tool/serviceAccountKey.json
 *      (Firebase Console → Project settings → Service accounts →
 *       Generate new private key). Never commit it — it is in .gitignore.
 *   3. node find_users_by_phone.js 0790370846            → list only
 *      node find_users_by_phone.js 0790370846 --delete   → asks you to type
 *                                                          DELETE, then deletes
 *
 * What "delete" removes, per matching account:
 *   • the Firebase Auth user,
 *   • users/{uid} and ALL its subcollections,
 *   • accountRecovery/{phoneKey} if it points at that uid.
 * Gym membership/email allow-list entries are listed but NOT removed — check
 * them in the console if the account belonged to a gym.
 */
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const path = require('path');
const readline = require('readline');

const arg = process.argv[2];
const DELETE = process.argv.includes('--delete');
if (!arg) {
  console.log('Usage: node find_users_by_phone.js <phone> [--delete]');
  process.exit(1);
}

// Same normalisation as functions/index.js normalizePhone / phoneKeyOf.
function normalizePhone(input) {
  let v = String(input).replace(/[\s\-().]/g, '').trim();
  if (v.startsWith('00')) v = '+' + v.slice(2);
  if (v.startsWith('+')) return v;
  if (v.startsWith('962')) return '+' + v;
  if (v.startsWith('0')) return '+962' + v.slice(1);
  return '+962' + v;
}
const e164 = normalizePhone(arg);
const key = e164.replace(/[^0-9]/g, '');
const local = '0' + key.slice(3);

initializeApp({ credential: cert(require(path.join(__dirname, 'serviceAccountKey.json'))) });
const db = getFirestore();
const auth = getAuth();

(async () => {
  console.log(`\nLooking for ${e164} (key ${key}, local ${local})\n`);
  const found = new Map(); // uid -> info

  const queries = [
    db.collection('users').where('phoneKey', '==', key).get(),
    ...[e164, local, key, arg].map((v) =>
      db.collection('users').where('phone', '==', v).get()),
  ];
  for (const snap of await Promise.all(queries)) {
    for (const d of snap.docs) {
      const u = d.data();
      found.set(d.id, {
        uid: d.id,
        name: `${u.firstName || ''} ${u.lastName || ''}`.trim(),
        email: u.email || '',
        role: u.role || '',
        gymId: u.gymId || '',
        phone: u.phone || '',
      });
    }
  }
  try {
    const au = await auth.getUserByPhoneNumber(e164);
    if (!found.has(au.uid)) {
      found.set(au.uid, { uid: au.uid, name: au.displayName || '', email: au.email || '',
        role: '(auth only)', gymId: '', phone: au.phoneNumber });
    }
  } catch (_) { /* no auth user with this phone */ }

  const rec = await db.collection('accountRecovery').doc(key).get();

  if (found.size === 0 && !rec.exists) {
    console.log('Nothing found. The number is free.');
    return;
  }
  console.table([...found.values()]);
  if (rec.exists) console.log(`accountRecovery/${key} → uid ${rec.data().uid || '?'}`);

  if (!DELETE) {
    console.log('\nList only. Re-run with --delete to remove these accounts.');
    return;
  }

  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  const answer = await new Promise((r) =>
    rl.question(`\nThis PERMANENTLY deletes ${found.size} account(s). Type DELETE to continue: `, r));
  rl.close();
  if (answer.trim() !== 'DELETE') {
    console.log('Cancelled. Nothing was deleted.');
    return;
  }

  for (const u of found.values()) {
    try { await auth.deleteUser(u.uid); console.log(`auth deleted   ${u.uid}`); }
    catch (e) { console.log(`auth skip      ${u.uid} (${e.code || e.message})`); }
    try {
      await db.recursiveDelete(db.collection('users').doc(u.uid));
      console.log(`users deleted  ${u.uid}`);
    } catch (e) { console.log(`users FAILED   ${u.uid}: ${e.message}`); }
  }
  if (rec.exists && found.has(rec.data().uid)) {
    await rec.ref.delete();
    console.log(`accountRecovery/${key} deleted`);
  }
  console.log('\nDone.');
})().catch((e) => { console.error(e); process.exit(1); });
