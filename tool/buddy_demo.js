/**
 * Fake commitment buddy («رفيق الالتزام») — to see the buddy screens and the
 * private chat from your own account, then remove every trace.
 *
 * A pretend player «رامي (تجربة)» in YOUR gym invites YOU to be his buddy.
 * You get the invite in the app, accept it, then see the shared goal, cheers
 * and «رسالة خاصة». This script can play رامي's part (a message, a workout,
 * a cheer), and `remove` deletes everything it made.
 *
 * Usage (from the project root):
 *   cd tool && npm install firebase-admin        (once)
 *   key at tool/serviceAccountKey.json          (never commit it)
 *
 *   node buddy_demo.js create you@email.com     → رامي invites you (accept it in the app)
 *   node buddy_demo.js create you@email.com --active
 *                                               → already buddies, no invite step
 *   node buddy_demo.js say "يلا عالجيم؟"        → a private message from رامي
 *   node buddy_demo.js done                     → رامي logs a workout (+1 to his count)
 *   node buddy_demo.js cheer proud              → رامي cheers you
 *                                                 (push | one_left | proud | together | rest)
 *   node buddy_demo.js remove                   → delete all of it
 *
 * What it creates (and `remove` deletes, nothing else):
 *   • users/demo_buddy_player (the pretend player, and its subcollections)
 *   • buddies/{pair} — the pair between you and رامي
 *   • chats/{pair} and its messages — your private chat with him
 *   • the notifications it sends you (their ids are kept in demoBuddy/state)
 *   • demoBuddy/state
 * Notices the app sends رامي (your cheers, your messages) live under his
 * user doc and go with it.
 */
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const path = require('path');

initializeApp({ credential: cert(require(path.join(__dirname, 'serviceAccountKey.json'))) });
const db = getFirestore();

const FAKE_UID = 'demo_buddy_player';
const FAKE_NAME = 'رامي (تجربة)';
const STATE = db.collection('demoBuddy').doc('state');
const CHEERS = {
  push: 'شد حيلك 💪',
  one_left: 'باقي تمرين واحد 🔥',
  proud: 'فخور فيك 👏',
  together: 'يلا نكمّل سوا 🤝',
  rest: 'ارتاح منيح وارجع أقوى 😴',
};

// Same as functions/index.js _pairId / _trophyDay: the two uids sorted, and
// the week keyed by its Saturday in Amman.
const pairIdOf = (a, b) => [a, b].sort().join('_');
function ammanDay(d = new Date()) {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Amman' }).format(d);
}
function ammanWeek(d = new Date()) {
  const day = new Date(`${ammanDay(d)}T00:00:00Z`);
  day.setUTCDate(day.getUTCDate() - ((day.getUTCDay() + 1) % 7));
  return day.toISOString().slice(0, 10);
}

async function notify(uid, title, body) {
  const ref = db.collection('users').doc(uid).collection('notifications').doc();
  await ref.set({
    title, body,
    type: 'buddy',
    route: '/buddy',
    read: false,
    createdAt: FieldValue.serverTimestamp(),
  });
  await STATE.set({ notificationIds: FieldValue.arrayUnion(ref.id) }, { merge: true });
}

async function create(who, active) {
  if (!who) throw new Error('Usage: node buddy_demo.js create <your email or uid> [--active]');
  if ((await STATE.get()).exists) throw new Error('A demo is already running. Run remove first.');
  let uid = who;
  if (who.includes('@')) uid = (await getAuth().getUserByEmail(who)).uid;
  const me = (await db.collection('users').doc(uid).get()).data();
  if (!me || !me.gymId) throw new Error('That account has no gym.');
  if (String(me.role || '').toLowerCase() !== 'player') {
    throw new Error(`That account is a "${me.role}", not a player — buddies are for players.`);
  }
  // The app shows one buddy at a time, so a real one would hide the demo.
  const open = await db.collection('buddies').where('members', 'array-contains', uid)
    .where('status', 'in', ['pending', 'active']).get();
  if (!open.empty) throw new Error('You already have a buddy (or an invite) — end it in the app first.');

  const myName = String(me.firstName || '').trim() || 'رفيقك';
  const pairId = pairIdOf(uid, FAKE_UID);
  await STATE.set({ uid, pairId, notificationIds: [], createdAt: FieldValue.serverTimestamp() });

  // The pretend player — same gym, so the server treats him like a gym mate.
  await db.collection('users').doc(FAKE_UID).set({
    uid: FAKE_UID,
    firstName: FAKE_NAME,
    lastName: '',
    role: 'player',
    gymId: me.gymId,
    gender: me.gender || 'male',
    isActive: true,
    demo: true,
  });

  const week = ammanWeek();
  await db.collection('buddies').doc(pairId).set({
    members: [uid, FAKE_UID].sort(),
    gymId: me.gymId,
    names: { [uid]: myName, [FAKE_UID]: FAKE_NAME },
    status: active ? 'active' : 'pending',
    invitedBy: FAKE_UID,
    target: 3,
    week,
    // رامي starts one workout in, so the screen has something to show.
    progress: { [uid]: 0, [FAKE_UID]: active ? 1 : 0 },
    lastDone: active ? { [FAKE_UID]: ammanDay() } : {},
    goalDone: {},
    hideProgress: {},
    muted: {},
    cheers: {},
    notes: {},
    ...(active ? { startedAt: FieldValue.serverTimestamp() } : {}),
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
    demo: true,
  });

  if (active) {
    await notify(uid, '🤝 صار عندك رفيق التزام', `${FAKE_NAME} صار رفيقك. هدفكم: 3 تمارين هالأسبوع — يلا!`);
    console.log(`✅ ${FAKE_NAME} is now ${myName}'s buddy. Open «رفيق الالتزام» in the app.`);
  } else {
    await notify(uid, '🤝 دعوة رفيق التزام',
      `${FAKE_NAME} بدّه يكون رفيق التزامك: 3 تمارين بالأسبوع، وكل واحد بيشجّع التاني. اقبل أو ارفض.`);
    console.log(`✅ ${FAKE_NAME} invited ${myName}. Open «رفيق الالتزام» in the app and accept.`);
  }
  console.log('   Run `node buddy_demo.js remove` when done.');
}

async function state() {
  const s = (await STATE.get()).data();
  if (!s) throw new Error('No demo running. Run create first.');
  return s;
}

async function activePair() {
  const s = await state();
  const ref = db.collection('buddies').doc(s.pairId);
  const p = (await ref.get()).data() || {};
  if (p.status !== 'active') throw new Error(`The pair is "${p.status}" — accept the invite in the app first.`);
  return { s, ref, p };
}

async function say(text) {
  const { s, p } = await activePair();
  const msg = String(text || 'يلا عالجيم اليوم؟ 💪').slice(0, 1000);
  const chatRef = db.collection('chats').doc(s.pairId);
  const msgRef = chatRef.collection('messages').doc();
  const batch = db.batch();
  batch.set(msgRef, { id: msgRef.id, senderId: FAKE_UID, text: msg, timestamp: new Date() });
  batch.set(chatRef, {
    id: s.pairId,
    participants: [FAKE_UID, s.uid],
    lastMessage: msg,
    lastMessageTime: new Date().toISOString(),
    lastMessageAt: FieldValue.serverTimestamp(),
    participantNames: { [FAKE_UID]: FAKE_NAME, [s.uid]: (p.names || {})[s.uid] || '' },
    unreadCounts: { [s.uid]: FieldValue.increment(1) },
  }, { merge: true });
  await batch.commit();
  console.log(`💬 sent as ${FAKE_NAME}`);
}

async function done() {
  const { s, ref, p } = await activePair();
  const week = ammanWeek();
  const n = (p.week === week ? ((p.progress || {})[FAKE_UID] || 0) : 0) + 1;
  const progress = p.week === week ? { ...(p.progress || {}) } : { [s.uid]: 0 };
  progress[FAKE_UID] = n;
  const reached = n >= (p.target || 3);
  // Unlike the real one, not limited to once a day, so the goal can be reached now.
  await ref.update({
    week,
    progress,
    [`lastDone.${FAKE_UID}`]: ammanDay(),
    ...(reached ? { [`goalDone.${FAKE_UID}`]: week } : {}),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await notify(s.uid,
    reached ? '🎉 رفيقك حقق هدف الأسبوع' : '💪 رفيقك تمرّن اليوم',
    reached ? `${FAKE_NAME} خلّص هدف الأسبوع: ${n} من ${p.target || 3} 🎉`
      : `${FAKE_NAME} أنجز تمرينه رقم ${n} من أصل ${p.target || 3}.`);
  console.log(`🏋️ ${FAKE_NAME}: ${n} of ${p.target || 3} this week`);
}

async function cheer(key) {
  const k = key || 'push';
  if (!CHEERS[k]) throw new Error(`Cheer must be one of: ${Object.keys(CHEERS).join(', ')}`);
  const { s, ref } = await activePair();
  await ref.update({
    lastCheer: { from: FAKE_UID, key: k, at: FieldValue.serverTimestamp() },
    updatedAt: FieldValue.serverTimestamp(),
  });
  await notify(s.uid, `${FAKE_NAME} بعتلك تشجيع`, CHEERS[k]);
  console.log(`📣 ${FAKE_NAME}: ${CHEERS[k]}`);
}

async function remove() {
  const s = (await STATE.get()).data() || {};
  let n = 0;
  if (s.pairId) {
    await db.recursiveDelete(db.collection('chats').doc(s.pairId)); // chat + messages
    await db.collection('buddies').doc(s.pairId).delete();
  }
  if (s.uid) {
    const notes = db.collection('users').doc(s.uid).collection('notifications');
    for (const id of s.notificationIds || []) {
      await notes.doc(id).delete();
      n++;
    }
  }
  await db.recursiveDelete(db.collection('users').doc(FAKE_UID));
  await STATE.delete();
  console.log(`🧹 Removed the pair, its chat, ${n} notification(s) and ${FAKE_NAME}.`);
}

const [cmd, arg, flag] = process.argv.slice(2);
const run = {
  create: () => create(arg, flag === '--active' || arg === '--active'),
  say: () => say(arg),
  done,
  cheer: () => cheer(arg),
  remove,
}[cmd];
if (!run) {
  console.log('Usage: node buddy_demo.js create <email|uid> [--active] | say "<text>" | done | cheer <key> | remove');
  process.exit(1);
}
run().then(() => process.exit(0)).catch((e) => { console.error('❌', e.message); process.exit(1); });
