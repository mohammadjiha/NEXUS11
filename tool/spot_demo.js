/**
 * Fake spot request — to try the whole spotting flow, then remove every trace.
 *
 * A pretend player «سليم (تجربة)» in YOUR gym asks YOU for a spot. You get the
 * box in the middle of the app (or the push), accept, chat, finish and rate.
 * This script can play the other side's part (send a message, press «تمت
 * المساعدة»), and `remove` deletes everything it made and puts your spotting
 * record back exactly as it was.
 *
 * Usage (from the project root):
 *   cd tool && npm install firebase-admin        (once)
 *   key at tool/serviceAccountKey.json          (never commit it)
 *
 *   node spot_demo.js create you@email.com     → the request + the box/push
 *   node spot_demo.js say "أنا عند البنش"      → a message from سليم
 *   node spot_demo.js done                     → سليم presses «تمت المساعدة»
 *                                                 (or confirms, if you pressed it)
 *   node spot_demo.js remove                   → delete all of it
 *
 * Everything it writes is marked demo: true and uses ids starting demo_spot_.
 *
 * NOTE: accepting runs the normal check that you are inside the gym. On a
 * real phone at the gym that just works. On the emulator, set its location
 * to the gym's coordinates (Extended controls → Location) — `create` prints
 * them.
 */
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const path = require('path');

initializeApp({ credential: cert(require(path.join(__dirname, 'serviceAccountKey.json'))) });
const db = getFirestore();

const FAKE_UID = 'demo_spot_requester';
const STATE = db.collection('demoSpot').doc('state');

async function create(who) {
  if (!who) throw new Error('Usage: node spot_demo.js create <your email or uid>');
  let uid = who;
  if (who.includes('@')) uid = (await getAuth().getUserByEmail(who)).uid;
  const me = (await db.collection('users').doc(uid).get()).data();
  if (!me || !me.gymId) throw new Error('That account has no gym.');
  const gymId = me.gymId;

  // Back up your spotting record so `remove` can restore it.
  const statsRef = db.collection('spotterStats').doc(uid);
  const stats = await statsRef.get();

  // For testing away from the gym: widen the gym's circle to cover anywhere
  // (the app's check is "distance ≤ radius"). The real location is backed up
  // once — running create twice never overwrites the original — and `remove`
  // puts it back exactly.
  const gymRef = db.collection('gyms').doc(gymId);
  const prev = (await STATE.get()).data();
  const geoBackup = prev && 'geoBackup' in prev
    ? prev.geoBackup
    : ((await gymRef.get()).data() || {}).spotGeo || null;
  await gymRef.set({
    spotGeo: {
      lat: geoBackup && typeof geoBackup.lat === 'number' ? geoBackup.lat : 31.95,
      lng: geoBackup && typeof geoBackup.lng === 'number' ? geoBackup.lng : 35.91,
      radius: 20000000, // 20,000 km — the whole planet
      demo: true,
    },
  }, { merge: true });

  // The pretend requester — same gym, same gender, beginner, so you qualify.
  await db.collection('users').doc(FAKE_UID).set({
    uid: FAKE_UID,
    firstName: 'سليم (تجربة)',
    lastName: '',
    role: 'player',
    gymId,
    gender: me.gender || 'male',
    fitnessLevel: 'beginner',
    strengthPoints: 0,
    isActive: true,
    demo: true,
  }, { merge: true });

  // You count as "in the gym" for the server's accept check (2 hours).
  // Only the fields the rules allow — the app rewrites this doc on «أقبل»,
  // and any extra key (like a demo marker) makes that write fail.
  const presRef = db.collection('gyms').doc(gymId).collection('spotPresence').doc(uid);
  const presenceBefore = (await presRef.get()).exists;
  await presRef.set({
    uid, accepting: true,
    until: Timestamp.fromDate(new Date(Date.now() + 2 * 3600 * 1000)),
    updatedAt: FieldValue.serverTimestamp(),
    demo: FieldValue.delete(),
  }, { merge: true });

  const ref = db.collection('spotRequests').doc(`demo_spot_${Date.now()}`);
  const base = {
    requesterUid: FAKE_UID,
    requesterName: 'سليم (تجربة)',
    gymId,
    helpType: 'spot',
    zone: 'free_weights',
    exercise: 'بنش',
    weight: 80,
    place: 'عند جهاز البنش',
    demo: true,
  };
  await ref.set({
    ...base,
    status: 'open',
    createdAt: FieldValue.serverTimestamp(),
    expiresAt: Timestamp.fromDate(new Date(Date.now() + 5 * 60 * 1000)),
  });

  // The normal trigger runs on create and may close it (e.g. "no helpers"
  // when nobody else is marked present). Wait for it, then reopen and send
  // the box/push to you directly.
  for (let i = 0; i < 20; i++) {
    await new Promise((r) => setTimeout(r, 1000));
    const s = (await ref.get()).data() || {};
    if (s.status !== 'open' || s.wave) break;
  }
  await ref.set({
    status: 'open',
    expiresAt: Timestamp.fromDate(new Date(Date.now() + 5 * 60 * 1000)),
  }, { merge: true });
  await db.collection('users').doc(uid).collection('notifications').doc(`spot_${ref.id}`).set({
    title: '🙋 سليم (تجربة) بحاجة لمساندة',
    body: 'مساند بالتمرين · بنش · 80 كغ — منطقة الأوزان — عند جهاز البنش',
    type: 'spot_request',
    route: `/spot_request?id=${ref.id}`,
    read: false,
    senderId: FAKE_UID,
    createdAt: FieldValue.serverTimestamp(),
    demo: true,
  });

  await STATE.set({
    requestId: ref.id,
    helperUid: uid,
    gymId,
    statsBackup: stats.exists ? stats.data() : null,
    presenceBefore,
    geoBackup,
    createdAt: FieldValue.serverTimestamp(),
  });

  console.log(`✅ Request ${ref.id} sent to ${me.firstName || uid}. It stays open 5 minutes.`);
  console.log('   📍 Gym circle widened for the test — you count as "in the gym" anywhere.');
  console.log('      Run `node spot_demo.js remove` after testing to restore the real location.');
}

async function state() {
  const s = (await STATE.get()).data();
  if (!s) throw new Error('No demo running. Run create first.');
  return s;
}

async function say(text) {
  const s = await state();
  await db.collection('spotRequests').doc(s.requestId).collection('messages').add({
    from: FAKE_UID, text: String(text || 'أنا وصلت').slice(0, 500), kind: 'text',
    at: FieldValue.serverTimestamp(),
  });
  console.log('💬 sent as سليم');
}

async function done() {
  const s = await state();
  const ref = db.collection('spotRequests').doc(s.requestId);
  const r = (await ref.get()).data() || {};
  if (r.status !== 'accepted') throw new Error(`Request is "${r.status}" — accept it in the app first.`);
  if (r.doneRequestedBy && r.doneRequestedBy !== FAKE_UID) {
    await ref.update({ status: 'done', confirmedBy: FAKE_UID, closedAt: FieldValue.serverTimestamp() });
    console.log('✅ سليم confirmed — the help is completed. Rate it in the app.');
  } else {
    await ref.update({ doneRequestedBy: FAKE_UID, doneRequestedAt: FieldValue.serverTimestamp() });
    console.log('✅ سليم pressed «تمت المساعدة» — confirm it in the app.');
  }
}

async function remove() {
  const s = (await STATE.get()).data() || {};
  const reqs = await db.collection('spotRequests').where('requesterUid', '==', FAKE_UID).get();
  for (const d of reqs.docs) {
    await db.recursiveDelete(d.ref); // request + its messages
    if (s.helperUid) {
      await db.collection('users').doc(s.helperUid).collection('notifications')
        .doc(`spot_${d.id}`).delete().catch(() => {});
    }
  }
  // Any other notifications the demo produced for you (messages, done…).
  if (s.helperUid) {
    const n = await db.collection('users').doc(s.helperUid).collection('notifications')
      .where('route', '>=', '/spot_').where('route', '<', '/spot`').get();
    for (const d of n.docs) {
      const route = String(d.data().route || '');
      if (reqs.docs.some((r) => route.includes(r.id))) await d.ref.delete();
    }
    // Your spotting record, exactly as it was before the demo.
    const statsRef = db.collection('spotterStats').doc(s.helperUid);
    if (s.statsBackup) await statsRef.set(s.statsBackup);
    else await statsRef.delete().catch(() => {});
    if (s.gymId) {
      const p = db.collection('gyms').doc(s.gymId).collection('spotPresence').doc(s.helperUid);
      const pd = (await p.get()).data();
      if (pd && (pd.demo || s.presenceBefore === false)) await p.delete();
    }
  }
  // The gym's real location, exactly as it was (or none, if it had none).
  if (s.gymId && 'geoBackup' in s) {
    await db.collection('gyms').doc(s.gymId).update({
      spotGeo: s.geoBackup ? s.geoBackup : FieldValue.delete(),
    });
    console.log('📍 Gym location restored.');
  }
  await db.collection('spotterStats').doc(FAKE_UID).delete().catch(() => {});
  await db.recursiveDelete(db.collection('users').doc(FAKE_UID));
  await STATE.delete().catch(() => {});
  console.log(`🧹 Removed ${reqs.size} demo request(s), the pretend player, and restored your record.`);
}

const [cmd, arg] = process.argv.slice(2);
const run = { create: () => create(arg), say: () => say(arg), done, remove }[cmd];
if (!run) {
  console.log('Usage: node spot_demo.js create <email|uid> | say "<text>" | done | remove');
  process.exit(1);
}
run().then(() => process.exit(0)).catch((e) => { console.error('❌', e.message); process.exit(1); });
