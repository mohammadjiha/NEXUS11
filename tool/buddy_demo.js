/**
 * Fake commitment buddy («رفيق الالتزام») — to try every buddy screen from
 * your own account, then remove every trace.
 *
 * A pretend player «رامي (تجربة)» in YOUR gym invites YOU — as a standing
 * buddy, or for one workout together (--once). You accept in the app, set
 * your free times, agree on a time, answer the reminder, and say «تمرّنا
 * سوا» after. This script plays رامي's part in each step, and `remove`
 * deletes everything it made.
 *
 * Usage (from the project root):
 *   cd tool && npm install firebase-admin        (once)
 *   key at tool/serviceAccountKey.json          (never commit it)
 *
 *   node buddy_demo.js create you@email.com [--active] [--once]
 *                       → رامي invites you (accept it in the app);
 *                         --active: already buddies; --once: a one-off
 *   node buddy_demo.js avail sat_e,tue_e,thu_m  → رامي's free times (day_m|a|e;
 *                                                 the overlap with yours is shown)
 *   node buddy_demo.js propose sat,tue 18:00    → رامي suggests days and a time
 *   node buddy_demo.js propose 2026-10-24 18:00 → (a one-off) one day
 *   node buddy_demo.js propose today            → today, an hour from now (to try
 *                                                 the reminder and the answers now)
 *   node buddy_demo.js accept                   → رامي agrees to YOUR suggestion
 *   node buddy_demo.js remind                   → the shared reminder, now
 *   node buddy_demo.js rsvp coming              → رامي: coming | postpone | excuse
 *   node buddy_demo.js confirm together         → after: together | postponed | excused
 *                                                 (add a yyyy-mm-dd for another day)
 *   node buddy_demo.js say "يلا عالجيم؟"        → a private message from رامي
 *   node buddy_demo.js cheer arrived            → a quick message from رامي
 *                       (arrived | waiting | on_way | late | well_done |
 *                        push | one_left | proud | together | rest)
 *   node buddy_demo.js done                     → رامي trains on his own today
 *   node buddy_demo.js history                  → رامي agrees to show the history
 *   node buddy_demo.js share                    → رامي shares today's workout (names only)
 *   node buddy_demo.js checkin [yes]            → the private «حاب تكملوا؟» opens now
 *                                                 (yes: رامي answers yes)
 *   node buddy_demo.js badge [yes]              → 10 sessions together, so the badge
 *                                                 is offered (yes: رامي agrees)
 *   node buddy_demo.js remove                   → delete all of it
 *
 * What it creates (and `remove` deletes, nothing else):
 *   • users/demo_buddy_player (the pretend player, and its subcollections)
 *   • buddies/{pair} and its avail/ times — the pair between you and رامي
 *   • chats/{pair} and its messages — your private chat with him
 *   • the notifications it sends you (their ids are kept in demoBuddy/state)
 *   • the badge on your public profile, if it was switched on
 *   • demoBuddy/state
 * Notices the app sends رامي (your cheers, your messages) live under his
 * user doc and go with it.
 */
const { initializeApp, cert } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const path = require('path');
// The same rules the buddy functions use, so the demo cannot drift from them.
const rules = require(path.join(__dirname, '..', 'functions', 'buddy_rules.js'));

initializeApp({ credential: cert(require(path.join(__dirname, 'serviceAccountKey.json'))) });
const db = getFirestore();

const FAKE_UID = 'demo_buddy_player';
const FAKE_NAME = 'رامي (تجربة)';
const STATE = db.collection('demoBuddy').doc('state');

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
function ammanHourFromNow() {
  const t = new Intl.DateTimeFormat('en-GB', {
    timeZone: 'Asia/Amman', hour: '2-digit', minute: '2-digit', hour12: false,
  }).format(new Date(Date.now() + 3600000));
  return t.replace(/^24/, '00');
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

async function create(who, active, once) {
  if (!who || who.startsWith('--')) {
    throw new Error('Usage: node buddy_demo.js create <your email or uid> [--active] [--once]');
  }
  if ((await STATE.get()).exists) throw new Error('A demo is already running. Run remove first.');
  let uid = who;
  if (who.includes('@')) uid = (await getAuth().getUserByEmail(who)).uid;
  const me = (await db.collection('users').doc(uid).get()).data();
  if (!me || !me.gymId) throw new Error('That account has no gym.');
  if (String(me.role || '').toLowerCase() !== 'player') {
    throw new Error(`That account is a "${me.role}", not a player — buddies are for players.`);
  }
  // One standing buddy and one one-off at a time: a real one of the same
  // kind would stop the demo's invite.
  const kind = once ? 'once' : 'ongoing';
  const open = await db.collection('buddies').where('members', 'array-contains', uid)
    .where('status', 'in', ['pending', 'active']).get();
  if (open.docs.some((d) => (d.data().kind === 'once' ? 'once' : 'ongoing') === kind)) {
    throw new Error(`You already have a ${kind === 'once' ? 'one-off' : 'standing'} buddy (or an invite) — end it in the app first.`);
  }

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
    kind,
    target: once ? 1 : 2,
    week,
    progress: { [uid]: 0, [FAKE_UID]: 0 },
    together: { week, n: 0 },
    togetherTotal: 0,
    lastDone: {},
    goalDone: {},
    hideProgress: {},
    muted: {},
    muteReminders: {},
    shareHistory: {},
    shareWorkout: {},
    shared: {},
    overlap: [],
    availSet: {},
    sessions: {},
    cheers: {},
    notes: {},
    ...(active ? { startedAt: FieldValue.serverTimestamp(), lastCheckInAt: FieldValue.serverTimestamp() } : {}),
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
    demo: true,
  });

  const what = once ? 'تمرين مشترك مرة وحدة' : 'رفيق التزام دائم: تتمرّنوا سوا مرتين بالأسبوع';
  if (active) {
    await notify(uid, '🤝 قبل الدعوة', `${FAKE_NAME} وإنت صرتوا سوا (${what}). حدّدوا أوقاتكم.`);
    console.log(`✅ ${FAKE_NAME} and ${myName} are buddies (${kind}). Open «رفيق الالتزام» in the app.`);
  } else {
    await notify(uid, once ? '🤝 دعوة لتمرين مشترك' : '🤝 دعوة رفيق التزام', `${FAKE_NAME} بدّه: ${what}. اقبل أو ارفض.`);
    console.log(`✅ ${FAKE_NAME} invited ${myName} (${kind}). Open «رفيق الالتزام» in the app and accept.`);
  }
  console.log('   Next: node buddy_demo.js avail sat_e,tue_e   — then set yours in the app.');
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

async function avail(list) {
  const { s, ref } = await activePair();
  const slots = rules.cleanSlots(String(list || 'sat_e,tue_e,thu_e').split(','));
  if (slots.length === 0) throw new Error('Slots look like sat_e,tue_m (day_m|a|e).');
  await ref.collection('avail').doc(FAKE_UID).set({ slots, updatedAt: FieldValue.serverTimestamp() });
  const mine = ((await ref.collection('avail').doc(s.uid).get()).data() || {}).slots || [];
  const overlap = rules.overlap(slots, mine);
  await ref.update({ overlap, [`availSet.${FAKE_UID}`]: true, updatedAt: FieldValue.serverTimestamp() });
  console.log(`🗓️ ${FAKE_NAME} is free: ${slots.join(', ')}`);
  console.log(`   Overlap with yours: ${overlap.length ? overlap.join(', ') : '(none yet — set yours in the app)'}`);
}

async function propose(when, time) {
  const { s, ref, p } = await activePair();
  const once = p.kind === 'once';
  const today = ammanDay();
  let input;
  if (when === 'today') {
    const t = ammanHourFromNow();
    input = once ? { date: today, time: t } : { days: [rules.dayNameOf(today)], time: t };
  } else if (rules.isDayKey(when)) {
    input = { date: when, time: time || '18:00' };
  } else {
    input = { days: String(when || 'sat,tue').split(','), time: time || '18:00' };
  }
  const plan = rules.cleanPlan(input, once ? 'once' : 'ongoing', today);
  if (!plan) {
    throw new Error(once ? 'A one-off needs a date: propose 2026-10-24 18:00 (or: propose today)'
      : 'Days look like sat,tue — and a time like 18:00 (or: propose today)');
  }
  await ref.update({
    plan: { ...plan, by: FAKE_UID, agreed: false, at: FieldValue.serverTimestamp() },
    updatedAt: FieldValue.serverTimestamp(),
  });
  await notify(s.uid, '🗓️ موعد مقترح', `${FAKE_NAME} اقترح موعد. وافق أو اقترح غيره.`);
  console.log(`🗓️ ${FAKE_NAME} suggested ${plan.date || plan.days.join(', ')} at ${plan.time}. Agree in the app.`);
}

async function accept() {
  const { s, ref, p } = await activePair();
  const plan = p.plan || {};
  if (!plan.time || plan.agreed === true || plan.by !== s.uid) {
    throw new Error('No suggestion from you to accept — suggest a time in the app first.');
  }
  await ref.update({ 'plan.agreed': true, 'plan.agreedOn': ammanDay(), updatedAt: FieldValue.serverTimestamp() });
  await notify(s.uid, '✅ اتفقتوا على موعد', `${FAKE_NAME} وافق على موعدك. بنذكّركم قبلها بساعتين.`);
  console.log(`✅ ${FAKE_NAME} agreed to ${plan.date || (plan.days || []).join(', ')} at ${plan.time}.`);
}

async function remind() {
  const { s, p } = await activePair();
  const plan = p.plan || {};
  if (plan.agreed !== true) throw new Error('No agreed time yet.');
  await notify(s.uid, `🤝 تمرينك مع ${FAKE_NAME} الساعة ${plan.time}`, 'جاي اليوم؟ افتح وردّ: جاي، تأجيل، أو اعتذار.');
  console.log('🔔 The shared reminder is in your notifications.');
}

/// Like buddyRsvp / buddyConfirm on the server: the answer, then what the
/// session became, and the together count once both said so.
async function answer(field, value, day) {
  const { s, ref, p } = await activePair();
  const d = day || ammanDay();
  const s0 = (p.sessions || {})[d] || {};
  const sess = { ...s0, [field]: { ...(s0[field] || {}), [FAKE_UID]: value } };
  const status = rules.sessionStatus(sess, p.members);
  const f = {
    [`sessions.${d}.${field}.${FAKE_UID}`]: value,
    [`sessions.${d}.status`]: status,
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (status === 'together' && s0.counted !== true) {
    const week = ammanWeek(new Date(`${d}T12:00:00Z`));
    const t = p.together || {};
    f[`sessions.${d}.counted`] = true;
    f.together = { week, n: (t.week === week ? (t.n || 0) : 0) + 1 };
    f.togetherTotal = (p.togetherTotal || 0) + 1;
    if (p.kind === 'once') f.checkIn = { open: true, reason: 'once', at: FieldValue.serverTimestamp(), votes: {} };
  }
  if (status === 'postponed' && p.kind === 'once') f['plan.agreed'] = false;
  await ref.update(f);
  return { s, status, d };
}

async function rsvp(value) {
  if (!rules.RSVPS.includes(value)) throw new Error(`rsvp must be one of: ${rules.RSVPS.join(', ')}`);
  const { s, status } = await answer('rsvp', value);
  const body = { coming: `${FAKE_NAME} جاي اليوم 👍`, postpone: `${FAKE_NAME} بدّه يأجّل تمرين اليوم.`, excuse: `${FAKE_NAME} اعتذر عن تمرين اليوم 🙏` }[value];
  await notify(s.uid, '🤝 رفيق الالتزام', body);
  console.log(`📨 ${FAKE_NAME}: ${value} (the session is now "${status}")`);
}

async function confirm(value, day) {
  if (!rules.OUTCOMES.includes(value)) throw new Error(`confirm must be one of: ${rules.OUTCOMES.join(', ')}`);
  const { s, status, d } = await answer('out', value, day);
  const body = value === 'excused' ? `${FAKE_NAME} اعتذر هالمرة 🙏`
    : value === 'postponed' ? `${FAKE_NAME}: أجّلنا التمرين.`
      : status === 'together' ? 'انحسبت 🤝 تمرّنتوا سوا.'
        : `${FAKE_NAME} أكّد إنكم تمرّنتوا سوا. أكّد إنت كمان 🤝`;
  await notify(s.uid, '🤝 رفيق الالتزام', body);
  console.log(`✅ ${FAKE_NAME} on ${d}: ${value} (the session is now "${status}")`);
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
  const progress = p.week === week ? { ...(p.progress || {}) } : { [s.uid]: 0 };
  progress[FAKE_UID] = (progress[FAKE_UID] || 0) + 1;
  await ref.update({
    week,
    progress,
    [`lastDone.${FAKE_UID}`]: ammanDay(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await notify(s.uid, '💪 رفيقك تمرّن اليوم', `${FAKE_NAME} أنجز تمرينه اليوم 💪`);
  console.log(`🏋️ ${FAKE_NAME} trained today (shows «تمرّن اليوم»)`);
}

async function cheer(key) {
  const k = key || 'push';
  if (!rules.QUICK[k]) throw new Error(`Message must be one of: ${Object.keys(rules.QUICK).join(', ')}`);
  const { s, ref } = await activePair();
  await ref.update({
    lastCheer: { from: FAKE_UID, key: k, at: FieldValue.serverTimestamp() },
    updatedAt: FieldValue.serverTimestamp(),
  });
  await notify(s.uid, FAKE_NAME, rules.QUICK[k]);
  console.log(`📣 ${FAKE_NAME}: ${rules.QUICK[k]}`);
}

async function history() {
  const { ref } = await activePair();
  await ref.update({ [`shareHistory.${FAKE_UID}`]: true, updatedAt: FieldValue.serverTimestamp() });
  console.log(`📊 ${FAKE_NAME} agreed to show the history — it shows once you agree too.`);
}

async function share() {
  const { ref } = await activePair();
  await ref.update({
    [`shareWorkout.${FAKE_UID}`]: true,
    [`shared.${FAKE_UID}`]: { day: ammanDay(), title: 'صدر وترايسبس', exercises: ['بنش برس', 'تفتيح دمبل', 'ترايسبس كيبل'] },
    updatedAt: FieldValue.serverTimestamp(),
  });
  console.log(`🏋️ ${FAKE_NAME} shared today's workout (exercise names only).`);
}

async function checkin(yes) {
  const { s, ref, p } = await activePair();
  const ci = p.checkIn || {};
  if (ci.open !== true) {
    await ref.update({
      checkIn: { open: true, reason: 'period', at: FieldValue.serverTimestamp(), votes: yes ? { [FAKE_UID]: 'yes' } : {} },
      updatedAt: FieldValue.serverTimestamp(),
    });
    await notify(s.uid, '💬 سؤال خاص', `حاب تكمّل مع ${FAKE_NAME} كرفقاء التزام؟ جوابك ما حدا بيشوفه.`);
    console.log(`💬 The private question is open${yes ? ` — ${FAKE_NAME} already said yes` : ''}. Answer it in the app.`);
  } else if (yes) {
    await ref.update({ [`checkIn.votes.${FAKE_UID}`]: 'yes', updatedAt: FieldValue.serverTimestamp() });
    console.log(`💬 ${FAKE_NAME} said yes. Tap «أكيد، نكمّل» in the app to carry on, or «لا» to see it end quietly.`);
  } else {
    console.log('💬 The question is already open. Add "yes" to have رامي answer yes.');
  }
}

async function badge(yes) {
  const { ref, p } = await activePair();
  const f = { togetherTotal: Math.max(p.togetherTotal || 0, rules.BADGE_AT), updatedAt: FieldValue.serverTimestamp() };
  if (yes) f[`badge.votes.${FAKE_UID}`] = true;
  await ref.update(f);
  console.log(`🏅 ${f.togetherTotal} sessions together — the badge is offered in the app${yes ? `; ${FAKE_NAME} said yes` : ''}.`);
  console.log('   (Showing it needs the deployed buddyBadge function: it writes both public profiles.)');
}

async function remove() {
  const s = (await STATE.get()).data() || {};
  let n = 0;
  if (s.pairId) {
    await db.recursiveDelete(db.collection('chats').doc(s.pairId)); // chat + messages
    await db.recursiveDelete(db.collection('buddies').doc(s.pairId)); // pair + avail/
  }
  if (s.uid) {
    const notes = db.collection('users').doc(s.uid).collection('notifications');
    for (const id of s.notificationIds || []) {
      await notes.doc(id).delete();
      n++;
    }
    await db.collection('publicProfiles').doc(s.uid).set({ buddyBadge: false }, { merge: true }).catch(() => {});
  }
  await db.recursiveDelete(db.collection('users').doc(FAKE_UID));
  await db.collection('publicProfiles').doc(FAKE_UID).delete().catch(() => {});
  await STATE.delete();
  console.log(`🧹 Removed the pair, its chat, ${n} notification(s) and ${FAKE_NAME}.`);
}

const args = process.argv.slice(2);
const [cmd, arg, arg2] = args;
const run = {
  create: () => create(arg, args.includes('--active'), args.includes('--once')),
  avail: () => avail(arg),
  propose: () => propose(arg, arg2),
  accept,
  remind,
  rsvp: () => rsvp(arg || 'coming'),
  confirm: () => confirm(arg || 'together', arg2),
  say: () => say(arg),
  done,
  cheer: () => cheer(arg),
  history,
  share,
  checkin: () => checkin(arg === 'yes'),
  badge: () => badge(arg === 'yes'),
  remove,
}[cmd];
if (!run) {
  console.log('Usage: node buddy_demo.js create <email|uid> [--active] [--once] | avail <slots> | propose <days|date|today> [time]');
  console.log('       | accept | remind | rsvp <answer> | confirm <outcome> [day] | say "<text>" | cheer <key> | done');
  console.log('       | history | share | checkin [yes] | badge [yes] | remove');
  process.exit(1);
}
run().then(() => process.exit(0)).catch((e) => { console.error('❌', e.message); process.exit(1); });
