// Cloud Functions: buddy. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const buddyRules = require("./buddy_rules");
const {
  _ammanNow,
  _isPlayerAccount,
  _sessionDate,
  _trophyDay,
  _tsToMs,
} = require("./shared");


const BUDDY_CHEERS = buddyRules.QUICK;
const BUDDY_CHEERS_PER_DAY = 6;
const BUDDY_NOTES_PER_DAY = 2;

const _pairId = (a, b) => [a, b].sort().join("_");
const _firstName = (u) => String((u && u.firstName) || "").trim() || "رفيقك";
const _kindOf = (p) => (p && p.kind === "once" ? "once" : "ongoing");

/// "18:00" → "6:00 مساءً", for notices.
function _buddyTime(t) {
  const m = buddyRules.minutesOf(t);
  if (m == null) return String(t || "");
  const h = Math.floor(m / 60);
  const mm = String(m % 60).padStart(2, "0");
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}:${mm} ${h < 12 ? "صباحاً" : "مساءً"}`;
}

const _BUDDY_DAY_AR = {
  sat: "السبت", sun: "الأحد", mon: "الاثنين", tue: "الثلاثاء",
  wed: "الأربعاء", thu: "الخميس", fri: "الجمعة",
};

function _buddyPlanText(p) {
  const plan = p.plan || {};
  const time = _buddyTime(plan.time);
  if (_kindOf(p) === "once") return `${_BUDDY_DAY_AR[buddyRules.dayNameOf(plan.date)] || plan.date} ${time}`;
  return `كل ${(plan.days || []).map((d) => _BUDDY_DAY_AR[d]).join(" و")} ${time}`;
}

function _buddyErr(code, msg) {
  return new functions.https.HttpsError(code, msg);
}

/// The pair of [uid], refreshed to this week: a new week starts the counts
/// from zero.
function _buddyThisWeek(p, now) {
  const { week } = _trophyDay(now);
  if (p.week === week) return { ...p };
  const progress = {};
  for (const m of p.members || []) progress[m] = 0;
  return { ...p, week, progress };
}

async function _buddyNotice(db, to, title, body) {
  await db.collection("users").doc(to).collection("notifications").add({
    title, body,
    type: "buddy",
    route: "/buddy",
    read: false,
    createdAt: FieldValue.serverTimestamp(),
  });
}

/// One buddy notice to [to], unless they muted it or it is over today's cap.
/// Returns the counter fields to write on the pair.
async function _buddyNotify(db, pair, to, { title, body }, day) {
  if ((pair.muted || {})[to] === true) return {};
  const c = (pair.notes || {})[to] || {};
  const n = c.day === day ? (c.n || 0) : 0;
  if (n >= BUDDY_NOTES_PER_DAY) return {};
  await _buddyNotice(db, to, title, body);
  return { [`notes.${to}`]: { day, n: n + 1 } };
}

/// About the plan or a session — the part they agreed to hear. Muted
/// reminders silence it; a pause silences it for both.
async function _buddyTellPlan(db, pair, to, title, body, today) {
  if (!to) return;
  if ((pair.muteReminders || {})[to] === true) return;
  if (pair.pausedUntil && pair.pausedUntil >= today) return;
  await _buddyNotice(db, to, title, body);
}

/// The caller's open pairs (pending or active).
async function _myOpenPairs(db, uid) {
  const q = await db.collection("buddies")
    .where("members", "array-contains", uid)
    .where("status", "in", ["pending", "active"])
    .get();
  return q.docs;
}

/// One standing buddy at a time, and one shared one-off on top of it.
async function _myOpenPairOfKind(db, uid, kind) {
  return (await _myOpenPairs(db, uid)).find((d) => _kindOf(d.data()) === kind) || null;
}

async function _buddyCaller(db, context) {
  if (!context.auth) throw _buddyErr("unauthenticated", "Sign in required.");
  const snap = await db.collection("users").doc(context.auth.uid).get();
  const u = snap.data() || {};
  if (!_isPlayerAccount(u) || !u.gymId) throw _buddyErr("permission-denied", "PLAYERS_ONLY");
  return { uid: context.auth.uid, u };
}

/// A member of [pairId] calling: the pair as stored.
async function _buddyPairFor(db, pairId, uid) {
  const ref = db.collection("buddies").doc(String(pairId || "_"));
  const snap = await ref.get();
  const p = snap.data();
  if (!p || !(p.members || []).includes(uid)) throw _buddyErr("not-found", "NO_PAIR");
  return { ref, p };
}

async function _buddyActivePairFor(db, pairId, uid) {
  const r = await _buddyPairFor(db, pairId, uid);
  if (r.p.status !== "active") throw _buddyErr("failed-precondition", "NOT_ACTIVE");
  return r;
}

const _otherOf = (p, uid) => (p.members || []).find((m) => m !== uid);
const _nameOf = (p, uid) => (p.names || {})[uid] || "رفيقك";

/// The badge on both public profiles, on or off.
async function _buddyBadgeOnProfiles(db, p, on) {
  for (const m of p.members || []) {
    await db.collection("publicProfiles").doc(m)
      .set({ buddyBadge: on }, { merge: true })
      .catch(() => {});
  }
}

// ─── buddyInvite ─────────────────────────────────────────────────────────────
exports.buddyInvite = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid, u } = await _buddyCaller(db, context);
  const to = String((data && data.toUid) || "").trim();
  const kind = (data && data.kind) === "once" ? "once" : "ongoing";
  const target = Math.max(1, Math.min(7, parseInt((data && data.target) || 2, 10) || 2));
  if (!to || to === uid) throw _buddyErr("invalid-argument", "BAD_TARGET");
  const other = (await db.collection("users").doc(to).get()).data();
  if (!other || !_isPlayerAccount(other) || other.isDeleted === true || other.gymId !== u.gymId) {
    throw _buddyErr("failed-precondition", "NOT_IN_GYM");
  }
  const id = _pairId(uid, to);
  const ref = db.collection("buddies").doc(id);
  const old = (await ref.get()).data();
  if (old && old.status === "blocked") throw _buddyErr("failed-precondition", "BLOCKED");
  // A no is a no for a week: no asking the same person again and again.
  const since = Date.now() - _tsToMs(old && old.updatedAt);
  if (old && old.status === "declined" && old.invitedBy === uid && since < 7 * 86400000) {
    throw _buddyErr("failed-precondition", "RECENTLY_DECLINED");
  }
  if (old && (old.status === "pending" || old.status === "active")) {
    throw _buddyErr("already-exists", "ALREADY");
  }
  if (await _myOpenPairOfKind(db, uid, kind)) throw _buddyErr("failed-precondition", "YOU_HAVE_ONE");
  if (await _myOpenPairOfKind(db, to, kind)) throw _buddyErr("failed-precondition", "THEY_HAVE_ONE");
  const now = new Date();
  // A fresh document: nothing of an old, ended pair carries over.
  await ref.set({
    members: [uid, to].sort(),
    gymId: u.gymId,
    names: { [uid]: _firstName(u), [to]: _firstName(other) },
    status: "pending",
    invitedBy: uid,
    kind,
    target: kind === "once" ? 1 : target,
    week: _trophyDay(now).week,
    progress: { [uid]: 0, [to]: 0 },
    together: { week: _trophyDay(now).week, n: 0 },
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
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await _buddyNotice(db, to,
    kind === "once" ? "🤝 دعوة لتمرين مشترك" : "🤝 دعوة رفيق التزام",
    kind === "once"
      ? `${_firstName(u)} بدّه تتمرّنوا سوا مرة وحدة. اقبل وبعدين اتفقوا على يوم.`
      : `${_firstName(u)} بدّه يكون رفيق التزامك: تتمرّنوا سوا ${target === 1 ? "مرة" : target === 2 ? "مرتين" : `${target} مرات`} بالأسبوع. اقبل أو ارفض.`);
  return { pairId: id };
});

// ─── buddyRespond ────────────────────────────────────────────────────────────
exports.buddyRespond = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid, u } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyPairFor(db, data && data.pairId, uid);
  if (p.status !== "pending" || p.invitedBy === uid) throw _buddyErr("failed-precondition", "NOT_PENDING");
  const accept = data && data.accept === true;
  const mine = accept ? await _myOpenPairOfKind(db, uid, _kindOf(p)) : null;
  if (mine && mine.id !== ref.id) throw _buddyErr("failed-precondition", "YOU_HAVE_ONE");
  const now = new Date();
  await ref.update({
    status: accept ? "active" : "declined",
    week: _trophyDay(now).week,
    progress: Object.fromEntries((p.members || []).map((m) => [m, 0])),
    startedAt: accept ? FieldValue.serverTimestamp() : FieldValue.delete(),
    lastCheckInAt: accept ? FieldValue.serverTimestamp() : FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  await _buddyNotice(db, p.invitedBy,
    accept ? "🤝 قبل الدعوة" : "🤝 دعوة رفيق الالتزام",
    accept
      ? `${_firstName(u)} قبل. حدّدوا أوقاتكم المتاحة والتطبيق بيقترح وقت يناسبكم.`
      : `${_firstName(u)} ما قدر هالفترة. بتقدر تدعي حدا تاني وقت ما بدك.`);
  return { status: accept ? "active" : "declined" };
});

// ─── buddyAvailability: when I am free (only the overlap is shared) ──────────
exports.buddyAvailability = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const slots = buddyRules.cleanSlots(data && data.slots);
  const other = _otherOf(p, uid);
  await ref.collection("avail").doc(uid).set({ slots, updatedAt: FieldValue.serverTimestamp() });
  const theirs = ((await ref.collection("avail").doc(other).get()).data() || {}).slots || [];
  const overlap = buddyRules.overlap(slots, theirs);
  const first = (p.availSet || {})[uid] !== true;
  await ref.update({
    overlap,
    [`availSet.${uid}`]: slots.length > 0,
    updatedAt: FieldValue.serverTimestamp(),
  });
  // Once: when I set mine first, a gentle word to the other to set theirs.
  if (first && slots.length > 0 && (p.availSet || {})[other] !== true) {
    const { day } = _trophyDay(new Date());
    const counters = await _buddyNotify(db, p, other, {
      title: "🗓️ متى بتقدر تتمرّن؟",
      body: `${_nameOf(p, uid)} حدّد أوقاته. حدّد أوقاتك والتطبيق بيقترح وقت يناسبكم انتو التنين.`,
    }, day);
    if (Object.keys(counters).length) await ref.update(counters);
  }
  return { overlap };
});

// ─── buddyPlan: propose a time, accept it, or train without one ──────────────
exports.buddyPlan = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const action = String((data && data.action) || "");
  const { day: today } = _trophyDay(new Date());
  const other = _otherOf(p, uid);
  const kind = _kindOf(p);
  if (action === "propose") {
    const plan = buddyRules.cleanPlan(data, kind, today);
    if (!plan) throw _buddyErr("invalid-argument", "BAD_PLAN");
    const next = { ...plan, by: uid, agreed: false, at: FieldValue.serverTimestamp() };
    await ref.update({ plan: next, updatedAt: FieldValue.serverTimestamp() });
    await _buddyTellPlan(db, p, other, "🗓️ موعد مقترح",
      `${_nameOf(p, uid)} اقترح: ${_buddyPlanText({ ...p, plan })}. وافق أو اقترح غيره.`, today);
    return { ok: true };
  }
  if (action === "accept") {
    const plan = p.plan || {};
    if (!plan.time || plan.agreed === true || plan.by === uid) throw _buddyErr("failed-precondition", "NO_PROPOSAL");
    await ref.update({ "plan.agreed": true, "plan.agreedOn": today, updatedAt: FieldValue.serverTimestamp() });
    await _buddyTellPlan(db, p, plan.by, "✅ اتفقتوا على موعد",
      `${_nameOf(p, uid)} وافق: ${_buddyPlanText(p)}. بنذكّركم قبلها بساعتين.`, today);
    return { ok: true };
  }
  if (action === "clear") {
    await ref.update({ plan: FieldValue.delete(), updatedAt: FieldValue.serverTimestamp() });
    return { ok: true };
  }
  throw _buddyErr("invalid-argument", "BAD_ACTION");
});

/// A session day the caller may answer for: today or later for an RSVP,
/// today or the last three days for «تمرّنا سوا».
function _buddySessionDay(data, today, { past }) {
  const day = String((data && data.day) || today);
  if (!buddyRules.isDayKey(day)) throw _buddyErr("invalid-argument", "BAD_DAY");
  const ahead = buddyRules.daysBetween(today, day);
  if (past ? (ahead > 0 || ahead < -3) : (ahead < 0 || ahead > 14)) {
    throw _buddyErr("failed-precondition", "BAD_DAY");
  }
  return day;
}

/// [s] settled: the together count moves once, when both said so; a one-off
/// done together asks, privately, whether to keep going.
function _buddySettle(p, day, s, fields) {
  const status = buddyRules.sessionStatus(s, p.members);
  fields[`sessions.${day}.status`] = status;
  if (status === "together" && s.counted !== true) {
    const { week } = _trophyDay(new Date(`${day}T12:00:00Z`));
    const t = p.together || {};
    fields[`sessions.${day}.counted`] = true;
    fields.together = { week, n: (t.week === week ? (t.n || 0) : 0) + 1 };
    fields.togetherTotal = (p.togetherTotal || 0) + 1;
    if (_kindOf(p) === "once") {
      fields.checkIn = { open: true, reason: "once", at: FieldValue.serverTimestamp(), votes: {} };
    }
  }
  // A one-off put off goes back to choosing a day.
  if (status === "postponed" && _kindOf(p) === "once") fields["plan.agreed"] = false;
  return status;
}

// ─── buddyRsvp: «جاي» / «تأجيل» / «اعتذار» before a session ────────────────
exports.buddyRsvp = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const answer = String((data && data.answer) || "");
  if (!buddyRules.RSVPS.includes(answer)) throw _buddyErr("invalid-argument", "BAD_ANSWER");
  const { day: today } = _trophyDay(new Date());
  const day = _buddySessionDay(data, today, { past: false });
  if (!buddyRules.isSessionDay(p.plan, _kindOf(p), day)) throw _buddyErr("failed-precondition", "NO_SESSION");
  const s0 = (p.sessions || {})[day] || {};
  const s = { ...s0, rsvp: { ...(s0.rsvp || {}), [uid]: answer } };
  const fields = { [`sessions.${day}.rsvp.${uid}`]: answer, updatedAt: FieldValue.serverTimestamp() };
  _buddySettle(p, day, s, fields);
  await ref.update(fields);
  const other = _otherOf(p, uid);
  const name = _nameOf(p, uid);
  const when = day === today ? "اليوم" : (_BUDDY_DAY_AR[buddyRules.dayNameOf(day)] || day);
  const body = {
    coming: `${name} جاي ${when} 👍`,
    postpone: `${name} بدّه يأجّل تمرين ${when}. اتفقوا على وقت تاني.`,
    excuse: `${name} اعتذر عن تمرين ${when} 🙏`,
  }[answer];
  await _buddyTellPlan(db, p, other, "🤝 رفيق الالتزام", body, today);
  return { ok: true };
});

// ─── buddyConfirm: after it — «تمرّنا سوا» / «أجّلنا» / «ما قدرت أجي» ──────
exports.buddyConfirm = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const outcome = String((data && data.outcome) || "");
  if (!buddyRules.OUTCOMES.includes(outcome)) throw _buddyErr("invalid-argument", "BAD_ANSWER");
  const { day: today } = _trophyDay(new Date());
  // Any recent day — training together without a set time counts too.
  const day = _buddySessionDay(data, today, { past: true });
  const s0 = (p.sessions || {})[day] || {};
  if (s0.counted === true) throw _buddyErr("failed-precondition", "ALREADY");
  const s = { ...s0, out: { ...(s0.out || {}), [uid]: outcome } };
  const fields = { [`sessions.${day}.out.${uid}`]: outcome, updatedAt: FieldValue.serverTimestamp() };
  const status = _buddySettle(p, day, s, fields);
  await ref.update(fields);
  const other = _otherOf(p, uid);
  const name = _nameOf(p, uid);
  let body = null;
  if (outcome === "excused") body = `${name} اعتذر هالمرة 🙏`;
  else if (outcome === "postponed") body = `${name}: أجّلنا التمرين. اتفقوا على وقت تاني.`;
  else if (status === "together") body = `انحسبت 🤝 تمرّنتوا سوا ${(p.togetherTotal || 0) + 1} مرة لحد هلّق.`;
  else if ((s.out || {})[other] == null) body = `${name} أكّد إنكم تمرّنتوا سوا. أكّد إنت كمان 🤝`;
  if (body) await _buddyTellPlan(db, p, other, "🤝 رفيق الالتزام", body, today);
  return { status };
});

/// One more workout of [uid]'s own in [pairRef]: counted once a day, and
/// the buddy hears of it (unless hidden or muted, and within the daily cap).
/// [session] — the logged workout, for «شارك ملخص تمريني».
async function _buddyCountWorkout(db, pairRef, uid, now, session) {
  const { day } = _trophyDay(now);
  let notice = null;
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(pairRef);
    const p0 = snap.data();
    if (!p0 || p0.status !== "active") return;
    const p = _buddyThisWeek(p0, now);
    const fields = {};
    if (session && (p.shareWorkout || {})[uid] === true) {
      const names = (Array.isArray(session.exercisesLog) ? session.exercisesLog : [])
        .map((e) => String((e && e.name) || "").trim())
        .filter(Boolean);
      fields[`shared.${uid}`] = {
        day,
        title: String(session.dayName || session.routineName || "").slice(0, 60),
        exercises: [...new Set(names)].slice(0, 10).map((n) => n.slice(0, 60)),
      };
    }
    if ((p.lastDone || {})[uid] !== day) {
      const n = ((p.progress || {})[uid] || 0) + 1;
      Object.assign(fields, {
        week: p.week,
        progress: { ...(p.progress || {}), [uid]: n },
        [`lastDone.${uid}`]: day,
      });
      // Hidden: the buddy is not told. Otherwise one quiet line a day.
      if ((p.hideProgress || {})[uid] !== true) {
        notice = {
          to: _otherOf(p, uid),
          pair: p,
          title: "💪 رفيقك تمرّن اليوم",
          body: `${_nameOf(p, uid)} أنجز تمرينه اليوم 💪`,
        };
      }
    }
    if (Object.keys(fields).length === 0) return;
    fields.updatedAt = FieldValue.serverTimestamp();
    tx.update(pairRef, fields);
  });
  if (notice && notice.to) {
    const counters = await _buddyNotify(db, notice.pair, notice.to, notice, day);
    if (Object.keys(counters).length) await pairRef.update(counters);
  }
  return !!notice;
}

// ─── buddyDone: a workout not logged in the app (older app builds) ───────────
exports.buddyDone = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const counted = await _buddyCountWorkout(db, ref, uid, new Date(), null);
  return { counted };
});

// A session logged in the app counts by itself, in every pair the player is in.
exports.onBuddyWorkout = functions.firestore
  .document("users/{uid}/workoutHistory/{sessionId}")
  .onCreate(async (snap, context) => {
    const { uid } = context.params;
    const db = getFirestore();
    const q = await db.collection("buddies")
      .where("members", "array-contains", uid)
      .where("status", "==", "active")
      .limit(3)
      .get();
    const session = snap.data() || {};
    for (const d of q.docs) {
      await _buddyCountWorkout(db, d.ref, uid, _sessionDate(session), session);
    }
    return null;
  });

// ─── buddyCheer: a ready-made message ────────────────────────────────────────
exports.buddyCheer = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const key = String((data && data.key) || "");
  const text = BUDDY_CHEERS[key];
  if (!text) throw _buddyErr("invalid-argument", "BAD_CHEER");
  const { day } = _trophyDay(new Date());
  const c = (p.cheers || {})[uid] || {};
  const n = c.day === day ? (c.n || 0) : 0;
  if (n >= BUDDY_CHEERS_PER_DAY) throw _buddyErr("resource-exhausted", "CHEER_LIMIT");
  const to = _otherOf(p, uid);
  await ref.update({
    [`cheers.${uid}`]: { day, n: n + 1 },
    lastCheer: { from: uid, key, at: FieldValue.serverTimestamp() },
    updatedAt: FieldValue.serverTimestamp(),
  });
  if (to && (p.muted || {})[to] !== true) {
    await _buddyNotice(db, to, `${_nameOf(p, uid)}`, text);
  }
  return { left: BUDDY_CHEERS_PER_DAY - n - 1 };
});

// ─── buddySettings: privacy, the goal, a pause ───────────────────────────────
exports.buddySettings = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyPairFor(db, data && data.pairId, uid);
  const f = { updatedAt: FieldValue.serverTimestamp() };
  for (const k of ["muted", "muteReminders", "hideProgress", "shareHistory", "shareWorkout"]) {
    if (typeof (data && data[k]) === "boolean") f[`${k}.${uid}`] = data[k];
  }
  if (data && data.shareWorkout === false) f[`shared.${uid}`] = FieldValue.delete();
  if (data && data.target != null && p.status === "active") {
    f.target = Math.max(1, Math.min(7, parseInt(data.target, 10) || p.target || 2));
  }
  // A pause for both: no reminders, no plan, nobody is told who asked.
  if (data && data.pauseDays != null && p.status === "active") {
    const n = parseInt(data.pauseDays, 10) || 0;
    if (n <= 0) f.pausedUntil = FieldValue.delete();
    else f.pausedUntil = buddyRules.addDays(_trophyDay(new Date()).day, Math.min(n, 28));
  }
  await ref.update(f);
  return { ok: true };
});

// ─── buddyCheckIn: «حاب تكملوا كرفقاء التزام؟» — private, both must say yes ─
exports.buddyCheckIn = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  const ci = p.checkIn || {};
  if (ci.open !== true) throw _buddyErr("failed-precondition", "NO_QUESTION");
  const vote = (data && data.vote) === "yes" ? "yes" : "no";
  if (vote === "no") {
    // Ends quietly. Neither learns who said no: both see «انتهت الفترة».
    await ref.update({
      status: "ended",
      endedBy: "checkin",
      endedAt: FieldValue.serverTimestamp(),
      checkIn: FieldValue.delete(),
      "badge.on": false,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if ((p.badge || {}).on === true) await _buddyBadgeOnProfiles(db, p, false);
    return { status: "ended" };
  }
  const votes = { ...(ci.votes || {}), [uid]: "yes" };
  const both = (p.members || []).every((m) => votes[m] === "yes");
  if (!both) {
    await ref.update({ [`checkIn.votes.${uid}`]: "yes", updatedAt: FieldValue.serverTimestamp() });
    return { status: "waiting" };
  }
  const f = {
    checkIn: FieldValue.delete(),
    lastCheckInAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  };
  // A one-off both want more of becomes a standing buddy — only if neither
  // already has one.
  if (ci.reason === "once") {
    for (const m of p.members || []) {
      const other = await _myOpenPairOfKind(db, m, "ongoing");
      if (other && other.id !== ref.id) {
        await ref.update({ [`checkIn.votes.${uid}`]: "yes", updatedAt: FieldValue.serverTimestamp() });
        throw _buddyErr("failed-precondition", m === uid ? "YOU_HAVE_ONE" : "THEY_HAVE_ONE");
      }
    }
    Object.assign(f, { kind: "ongoing", target: 2, plan: FieldValue.delete() });
  }
  await ref.update(f);
  const { day } = _trophyDay(new Date());
  for (const m of p.members || []) {
    await _buddyTellPlan(db, p, m, "🤝 مكمّلين سوا",
      ci.reason === "once"
        ? "صرتوا رفقاء التزام دائمين. اتفقوا على أيامكم."
        : "انتو التنين بدكم تكمّلوا. يلا!", day);
  }
  return { status: "continued" };
});

// ─── buddyBadge: «رفيق تمرين نشط», shown only if both want it ────────────────
exports.buddyBadge = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyActivePairFor(db, data && data.pairId, uid);
  if ((p.togetherTotal || 0) < buddyRules.BADGE_AT) throw _buddyErr("failed-precondition", "NOT_YET");
  const show = data && data.show === true;
  const votes = { ...((p.badge || {}).votes || {}), [uid]: show };
  const on = (p.members || []).every((m) => votes[m] === true);
  await ref.update({
    [`badge.votes.${uid}`]: show,
    "badge.on": on,
    updatedAt: FieldValue.serverTimestamp(),
  });
  if (on !== ((p.badge || {}).on === true)) await _buddyBadgeOnProfiles(db, p, on);
  return { on };
});

// ─── buddyEnd: end it, or block (no new invite either way) ───────────────────
exports.buddyEnd = functions.https.onCall(async (data, context) => {
  const db = getFirestore();
  const { uid } = await _buddyCaller(db, context);
  const { ref, p } = await _buddyPairFor(db, data && data.pairId, uid);
  const block = data && data.block === true;
  // Quietly: the other side sees «الربط انتهى» on the buddy screen — no
  // notification, nobody is embarrassed.
  await ref.update({
    status: block ? "blocked" : "ended",
    ...(block ? { blockedBy: uid } : {}),
    endedBy: uid,
    endedAt: FieldValue.serverTimestamp(),
    "badge.on": false,
    updatedAt: FieldValue.serverTimestamp(),
  });
  if ((p.badge || {}).on === true) await _buddyBadgeOnProfiles(db, p, false);
  return { status: block ? "blocked" : "ended", was: p.status };
});

// ─── buddyTick: the shared reminder, «كيف كان؟», and the periodic question ───
// Every 15 minutes. Two hours before an agreed session both are reminded
// (unless they muted reminders, answered already, or paused); an hour and a
// half after it, whoever has not said how it went is asked. Once a day (the
// 09:00 tick) the private «حاب تكملوا؟» opens for pairs 4 weeks on, an
// unanswered one-off question lapses, and old sessions are dropped.
exports.buddyTick = functions
  .runWith({ timeoutSeconds: 300, memory: "256MB" })
  .pubsub.schedule("every 15 minutes")
  .timeZone("Asia/Amman")
  .onRun(async () => {
    const db = getFirestore();
    const now = new Date();
    const amman = _ammanNow(now);
    const today = amman.dateKey;
    const daily = amman.minutes >= 9 * 60 && amman.minutes < 9 * 60 + 15;
    const snap = await db.collection("buddies").where("status", "==", "active").get();
    for (const doc of snap.docs) {
      const p = doc.data();
      const f = {};
      try {
        const paused = p.pausedUntil && p.pausedUntil >= today;
        const plan = p.plan || {};
        const start = buddyRules.minutesOf(plan.time);
        if (!paused && start != null && buddyRules.isSessionDay(plan, _kindOf(p), today)) {
          const s = (p.sessions || {})[today] || {};
          const status = buddyRules.sessionStatus(s, p.members);
          const due = buddyRules.dueNotices(start, amman.minutes);
          if (due.remind && s.remind !== true && status === "open") {
            f[`sessions.${today}.remind`] = true;
            for (const m of p.members || []) {
              if ((s.rsvp || {})[m]) continue;
              await _buddyTellPlan(db, p, m, `🤝 تمرينك مع ${_nameOf(p, _otherOf(p, m))} الساعة ${_buddyTime(plan.time)}`,
                "جاي اليوم؟ افتح وردّ: جاي، تأجيل، أو اعتذار.", today);
            }
          }
          if (due.ask && s.ask !== true && status === "open") {
            f[`sessions.${today}.ask`] = true;
            for (const m of p.members || []) {
              if ((s.out || {})[m]) continue;
              await _buddyTellPlan(db, p, m, "🤝 كيف كان تمرينكم؟",
                `أكّد: تمرّنا سوا، أو أجّلنا. ${_nameOf(p, _otherOf(p, m))} بيشوف بس جوابك.`, today);
            }
          }
        }
        if (daily) {
          const ci = p.checkIn || {};
          const since = (Date.now() - _tsToMs(ci.at || p.lastCheckInAt || p.startedAt)) / 86400000;
          if (ci.open !== true && _kindOf(p) === "ongoing" && since >= buddyRules.CHECKIN_EVERY_DAYS) {
            f.checkIn = { open: true, reason: "period", at: FieldValue.serverTimestamp(), votes: {} };
            for (const m of p.members || []) {
              await _buddyNotice(db, m, "💬 سؤال خاص",
                `حاب تكمّل مع ${_nameOf(p, _otherOf(p, m))} كرفقاء التزام؟ جوابك ما حدا بيشوفه.`);
            }
          } else if (ci.open === true && ci.reason === "once" && since >= 7) {
            // A one-off nobody wanted to extend: it simply ends.
            Object.assign(f, { status: "ended", endedBy: "checkin", endedAt: FieldValue.serverTimestamp(), checkIn: FieldValue.delete() });
          } else if (ci.open === true && ci.reason === "period" && since >= 14) {
            // Silence is not a no: the question closes and they carry on.
            Object.assign(f, { checkIn: FieldValue.delete(), lastCheckInAt: FieldValue.serverTimestamp() });
          }
          // Not in the same write as a sessions.{day} field — Firestore
          // refuses a map and a path inside it together; the next day prunes.
          const kept = buddyRules.prunedSessions(p.sessions, today);
          const touching = Object.keys(f).some((k) => k.startsWith("sessions."));
          if (!touching && Object.keys(kept).length !== Object.keys(p.sessions || {}).length) f.sessions = kept;
          if (p.pausedUntil && p.pausedUntil < today) f.pausedUntil = FieldValue.delete();
        }
        if (Object.keys(f).length) await doc.ref.update(f);
      } catch (e) {
        console.warn(`[buddyTick] ${doc.id}: ${e.message}`);
      }
    }
    return null;
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    BUDDY_CHEERS,
    BUDDY_CHEERS_PER_DAY,
    BUDDY_NOTES_PER_DAY,
    _pairId,
    _firstName,
    _kindOf,
    _buddyTime,
    _BUDDY_DAY_AR,
    _buddyPlanText,
    _buddyErr,
    _buddyThisWeek,
    _buddyNotice,
    _buddyNotify,
    _buddyTellPlan,
    _myOpenPairs,
    _myOpenPairOfKind,
    _buddyCaller,
    _buddyPairFor,
    _buddyActivePairFor,
    _otherOf,
    _nameOf,
    _buddyBadgeOnProfiles,
    _buddySessionDay,
    _buddySettle,
    _buddyCountWorkout,
  },
});
