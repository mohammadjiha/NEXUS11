// Cloud Functions: automatic attendance by location. Loaded by index.js.
//
// The phone never writes attendance. It reports location fixes and accuracy
// through reportPresence. Coordinates calculate distance, then are discarded;
// this file runs them through presence_engine.js and is the only writer of:
//
//   gyms/{gymId}/presenceState/{uid}        the member's current phase
//   gyms/{gymId}/attendanceSessions/{id}    one confirmed presence period
//   gyms/{gymId}/attendanceDays/{uid_date}  a coach's day against the schedule
//   gyms/{gymId}/attendanceCorrections/{id} the admin's audited corrections
//   gyms/{gymId}/checkins/{id}              a player's day (the existing
//                                           check-in, written once a day)
//
// presenceSweep settles timers every 5 minutes for members whose phone has
// gone quiet: confirming exits whose grace ran out, flagging lost location.
// Coach settings and shifts: gyms/{gymId}.attendanceSettings and
// gyms/{gymId}/coachShifts/{coachUid}, set by the club's owner/admin.

const functions = require("firebase-functions");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
require("./shared");
const E = require("./presence_engine");

const TRACKED_ROLES = new Set(["coach", "player"]);
const MANAGER_ROLES = ["owner", "admin", "gym_admin"];
const ACTIVE_PHASES = [E.PHASES.ENTRY_PENDING, E.PHASES.INSIDE, E.PHASES.EXIT_PENDING, E.PHASES.UNVERIFIED];
const MAX_SAMPLES = 200;
const MAX_AGE_MS = 72 * 3600000;
const DELAYED_MS = 3 * 60000;

function _err(code, msg) {
  return new functions.https.HttpsError(code, msg);
}

/// Validates and normalises the phone's samples against the server clock.
/// Times from the future are pulled back to now; samples older than a few
/// minutes are marked `delayed` (sent late from the phone's offline queue),
/// which the session records so the admin knows those times are the phone's.
function normalizeSamples(raw, now, geo) {
  if (!Array.isArray(raw)) return [];
  const out = [];
  for (const r of raw.slice(0, MAX_SAMPLES)) {
    if (!r || typeof r !== "object") continue;
    let t = r.t;
    if (!Number.isFinite(t)) continue;
    if (t > now) t = now;
    if (now - t > MAX_AGE_MS) continue;
    const kind = r.kind === "unavailable" ? "unavailable" : "fix";
    const acc = r.acc;
    let d = null;
    if (kind === "fix") {
      if (![r.lat, r.lng, acc, geo?.lat, geo?.lng].every(Number.isFinite) ||
          Math.abs(r.lat) > 90 || Math.abs(r.lng) > 180 || acc < 0) continue;
      const rad = Math.PI / 180;
      const a = Math.sin((r.lat - geo.lat) * rad / 2) ** 2 +
        Math.cos(geo.lat * rad) * Math.cos(r.lat * rad) *
        Math.sin((r.lng - geo.lng) * rad / 2) ** 2;
      d = 6371000 * 2 * Math.asin(Math.sqrt(Math.min(1, a)));
    }
    out.push({
      id: typeof r.id === "string" ? r.id.slice(0, 80) : `${t}`,
      t,
      kind,
      distance: Number.isFinite(d) ? d : null,
      accuracy: Number.isFinite(acc) ? acc : null,
      mock: r.mock === true,
      delayed: now - t > DELAYED_MS,
    });
  }
  return out.sort((a, b) => a.t - b.t);
}

function _name(u) {
  return `${u.firstName || ""} ${u.lastName || ""}`.trim() || u.email || "";
}

function _verification(sess) {
  if (sess.status === "unverified" || (sess.unverified || []).length) return "unverified";
  if (sess.exitEstimated || (sess.breaks || []).some((b) => b.estimated)) return "estimated";
  if (sess.delayed) return "device_time";
  return "verified";
}

/// The Firestore fields of a session (engine times are epoch ms).
function sessionDoc(sess, { uid, gymId, name, tz, shiftIds }) {
  return {
    userId: uid,
    gymId,
    role: sess.role,
    name,
    dateKey: E.localDateKey(sess.entryDetectedAt, tz),
    shiftIds: shiftIds || [],
    entryDetectedAt: sess.entryDetectedAt,
    entryConfirmedAt: sess.entryConfirmedAt,
    exitDetectedAt: sess.exitDetectedAt,
    exitConfirmedAt: sess.exitConfirmedAt,
    lastSeenInsideAt: sess.lastSeenInsideAt,
    exitEstimated: !!sess.exitEstimated,
    breaks: sess.breaks || [],
    unverified: sess.unverified || [],
    accuracyAtEntry: sess.accuracyAtEntry ?? null,
    accuracyAtExit: sess.accuracyAtExit ?? null,
    status: sess.status,
    verification: _verification(sess),
    source: sess.delayed ? "geofence_delayed" : "geofence",
    updatedAt: FieldValue.serverTimestamp(),
  };
}

/// "9:05 ص" in the gym's time zone.
function clockAr(ms, tz) {
  const off = E.tzOffsetMin(ms, tz);
  const d = new Date(ms + off * 60000);
  const h = d.getUTCHours();
  const m = String(d.getUTCMinutes()).padStart(2, "0");
  return `${h % 12 === 0 ? 12 : h % 12}:${m} ${h < 12 ? "ص" : "م"}`;
}

/// What the owner is told when a coach's period opens or closes.
function managerMessage(ev, name, tz) {
  const s = ev.session;
  if (ev.type === "session_opened") {
    return {
      kind: "in",
      title: `🟢 ${name} وصل النادي`,
      body: `دخل ${clockAr(s.entryDetectedAt, tz)} · تأكّد ${clockAr(s.entryConfirmedAt, tz)}`,
    };
  }
  if (ev.type === "session_closed") {
    if (s.status === "unverified") {
      return {
        kind: "out",
        title: `⚠️ ${name}: تعذّر التحقق من الموقع`,
        body: `آخر مرة بالنادي ${clockAr(s.lastSeenInsideAt, tz)} — ما في وقت خروج مؤكد.`,
      };
    }
    return {
      kind: "out",
      title: `🔴 ${name} غادر النادي`,
      body: `خرج ${clockAr(s.exitDetectedAt, tz)}${s.exitEstimated ? " (تقديري)" : ""}` +
        ` · تأكّد ${clockAr(s.exitConfirmedAt, tz)}`,
    };
  }
  return null;
}

async function _gymContext(db, gymId) {
  const gym = (await db.collection("gyms").doc(gymId).get()).data() || {};
  const geo = gym.spotGeo || null;
  const settings = E.sanitizeSettings({ timezone: gym.timezone, ...(gym.attendanceSettings || {}) });
  return { gym, geo, settings };
}

/// Runs samples (or just the clock) for one member inside a transaction and
/// writes the state and the sessions it touched. Returns what happened.
async function advance(db, { gymId, uid, user, ctx, samples, now }) {
  const gymRef = db.collection("gyms").doc(gymId);
  const stateRef = gymRef.collection("presenceState").doc(uid);
  const role = String(user.role || "player").toLowerCase();
  const name = _name(user);
  const tz = ctx.settings.timezone;
  const radius = Number(ctx.geo?.radius) || 150;

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(stateRef);
    const prevDoc = snap.exists ? snap.data() : null;
    const prev = prevDoc?.engine || E.initialState(role);
    prev.role = role;
    const seen = new Set(prevDoc?.recentIds || []);
    const fresh = (samples || []).filter((s) => !seen.has(s.id));
    const r = E.run(prev, fresh, now, radius, ctx.settings);

    const touched = new Map();
    for (const ev of r.events) if (ev.session) touched.set(ev.session.id, ev.session);
    if (r.state.session) touched.set(r.state.session.id, r.state.session);
    for (const sess of touched.values()) {
      const ref = gymRef.collection("attendanceSessions").doc(`${uid}_${sess.id}`);
      const data = sessionDoc(sess, { uid, gymId, name, tz });
      const opened = r.events.some((e) => e.type === "session_opened" && e.session.id === sess.id);
      if (opened) data.createdAt = FieldValue.serverTimestamp();
      tx.set(ref, data, { merge: true });
    }

    const recentIds = [...(prevDoc?.recentIds || []), ...fresh.map((s) => s.id)].slice(-150);
    const mock = (samples || []).some((s) => s.mock);
    tx.set(stateRef, {
      uid,
      gymId,
      role,
      name,
      phase: r.state.phase,
      engine: r.state,
      recentIds,
      lastSampleAt: r.state.lastSampleAt,
      openSessionId: r.state.session ? `${uid}_${r.state.session.id}` : null,
      ...(mock ? { mockSeenAt: now } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });

    return { state: r.state, events: r.events, touched: [...touched.values()], accepted: r.accepted, role, name };
  });
}

/// Recomputes a coach's day documents for the given dates.
async function recomputeDays(db, { gymId, uid, name, ctx, dateKeys, now }) {
  const gymRef = db.collection("gyms").doc(gymId);
  const tz = ctx.settings.timezone;
  const shiftDoc = (await gymRef.collection("coachShifts").doc(uid).get()).data() || null;
  for (const dk of new Set(dateKeys)) {
    const prevKey = E.addDays(dk, -1);
    const nextKey = E.addDays(dk, 1);
    const q = await gymRef.collection("attendanceSessions")
      .where("userId", "==", uid)
      .where("dateKey", "in", [prevKey, dk, nextKey])
      .get();
    const sessions = q.docs.map((d) => ({ ...d.data(), id: d.id }));
    const dayRef = gymRef.collection("attendanceDays").doc(`${uid}_${dk}`);
    const existing = (await dayRef.get()).data() || {};
    const summary = E.summarizeDay({
      dateKey: dk,
      shifts: E.shiftsOn(shiftDoc, dk, tz),
      prevShifts: E.shiftsOn(shiftDoc, prevKey, tz),
      sessions,
      settings: ctx.settings,
      now,
      approvedOvertimeMin: Number(existing.approvedOvertimeMin) || 0,
    });
    if (!summary.periods.length && !summary.shifts.length && !existing.dateKey) continue;
    await dayRef.set({
      ...summary,
      userId: uid,
      gymId,
      role: "coach",
      name,
      settings: {
        lateGraceMin: ctx.settings.lateGraceMin,
        breakPolicy: ctx.settings.breakPolicy,
        overtimePolicy: ctx.settings.overtimePolicy,
        timezone: tz,
      },
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  }
}

async function _notifyManagers(db, gymId, uid, msgs) {
  if (!msgs.length) return;
  const managers = await db.collection("users")
    .where("gymId", "==", gymId)
    .where("role", "in", MANAGER_ROLES)
    .get();
  const supers = await db.collection("users").where("role", "in", ["super_admin", "SuperAdmin"]).get();
  const recipients = new Map([...managers.docs, ...supers.docs].map(d => [d.id, d]));
  if (!recipients.size) return;
  const batch = db.batch();
  for (const m of recipients.values()) {
    for (const msg of msgs) {
      batch.set(m.ref.collection("notifications").doc(`coach_att_${msg.kind}_${msg.key}`), {
        title: msg.title,
        body: msg.body,
        type: "coach_attendance",
        route: ["super_admin", "SuperAdmin"].includes(m.data().role) ? "/super_admin" : "/admin",
        gymId,
        read: false,
        senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
  }
  await batch.commit();
}

/// A player's confirmed stay is their check-in for the day — the same
/// document reception and the older automatic attendance write, once a day.
async function _playerCheckin(db, gymId, uid, name, sess, tz) {
  const dateKey = E.localDateKey(sess.entryDetectedAt, tz);
  const checkins = db.collection("gyms").doc(gymId).collection("checkins");
  const existing = await checkins.where("playerUid", "==", uid)
    .where("dateKey", "==", dateKey).limit(1).get();
  if (!existing.empty) return;
  await checkins.doc(`auto_${uid}_${dateKey}`).set({
    playerUid: uid,
    playerName: name,
    timestamp: FieldValue.serverTimestamp(),
    checkedInAt: new Date(sess.entryDetectedAt).toISOString(),
    confirmedAt: new Date(sess.entryConfirmedAt).toISOString(),
    dateKey,
    addedBy: "auto_location",
    auto: true,
    source: "presence",
  });
}

/// Everything after the transaction: day summaries, notifications, check-ins.
async function afterAdvance(db, { gymId, uid, ctx, result, now }) {
  const tz = ctx.settings.timezone;
  if (result.role === "coach") {
    const keys = result.touched.map((s) => E.localDateKey(s.entryDetectedAt, tz));
    if (result.events.length || result.state.session) keys.push(E.localDateKey(now, tz));
    if (keys.length) {
      await recomputeDays(db, { gymId, uid, name: result.name, ctx, dateKeys: keys, now });
    }
    const msgs = [];
    for (const ev of result.events) {
      const m = managerMessage(ev, result.name || "مدرب", tz);
      if (m) msgs.push({ ...m, key: `${uid}_${ev.session.id}` });
    }
    await _notifyManagers(db, gymId, uid, msgs);
  } else {
    for (const ev of result.events) {
      if (ev.type === "session_opened") {
        await _playerCheckin(db, gymId, uid, result.name, ev.session, tz);
      }
    }
  }
}

// ─── reportPresence ───────────────────────────────────────────────────────
// The phone's samples. Only the caller's own, only for their own gym.
exports.reportPresence = functions
  .runWith({ timeoutSeconds: 60, memory: "256MB" })
  .https.onCall(async (data, context) => {
    const uid = context.auth?.uid;
    if (!uid) throw _err("unauthenticated", "sign-in");
    if (data?.subjectUid !== uid) throw _err("failed-precondition", "Update the app and sign in again.");
    const gymId = String(data?.gymId || "");
    if (!gymId) throw _err("invalid-argument", "gymId");
    const db = getFirestore();
    const user = (await db.collection("users").doc(uid).get()).data() || {};
    if (user.gymId !== gymId) throw _err("permission-denied", "not-your-gym");
    const role = String(user.role || "").toLowerCase();
    if (!TRACKED_ROLES.has(role)) return { ok: true, skipped: "role" };

    const ctx = await _gymContext(db, gymId);
    if (!ctx.geo) return { ok: true, skipped: "no_gym_location" };
    const now = Date.now();
    const samples = normalizeSamples(data?.samples, now, ctx.geo);
    const result = await advance(db, { gymId, uid, user, ctx, samples, now });
    await afterAdvance(db, { gymId, uid, ctx, result, now });
    return {
      ok: true,
      accepted: result.accepted,
      phase: result.state.phase,
      entryAt: result.state.entryAt,
      sessionOpen: !!result.state.session,
    };
  });

// ─── presenceSweep ────────────────────────────────────────────────────────
// Moves the clock for everyone mid-visit, so a coach who left and whose
// phone went quiet is still checked out when the grace runs out.
exports.presenceSweep = functions
  .runWith({ timeoutSeconds: 300, memory: "256MB" })
  .pubsub.schedule("every 5 minutes")
  .timeZone("Asia/Amman")
  .onRun(async () => {
    const db = getFirestore();
    const now = Date.now();
    const snap = await db.collectionGroup("presenceState")
      .where("phase", "in", ACTIVE_PHASES).get();
    const ctxCache = new Map();
    for (const doc of snap.docs) {
      const st = doc.data() || {};
      const gymId = doc.ref.parent.parent.id;
      const uid = doc.id;
      try {
        if (!ctxCache.has(gymId)) ctxCache.set(gymId, await _gymContext(db, gymId));
        const ctx = ctxCache.get(gymId);
        const user = { role: st.role, firstName: st.name || "" };
        const result = await advance(db, { gymId, uid, user, ctx, samples: [], now });
        if (result.events.length || result.state.session) {
          await afterAdvance(db, { gymId, uid, ctx, result, now });
        }
      } catch (e) {
        console.error(`[presenceSweep] ${gymId}/${uid}`, e);
      }
    }
    return null;
  });

// ─── correctAttendance ────────────────────────────────────────────────────
// An exceptional correction by the club's owner/admin (or the super admin).
// The original record is never overwritten: the correction is its own
// document (who, when, why, before, after) and the session/day carries it in
// `corrections`, which the summaries apply on top of the original times.
const SESSION_FIELDS = new Set(["entryDetectedAt", "exitDetectedAt", "void"]);

exports.correctAttendance = functions.https.onCall(async (data, context) => {
  const uid = context.auth?.uid;
  if (!uid) throw _err("unauthenticated", "sign-in");
  const db = getFirestore();
  const me = (await db.collection("users").doc(uid).get()).data() || {};
  const myRole = String(me.role || "");
  const gymId = String(data?.gymId || "");
  const superAdmin = myRole === "SuperAdmin" || myRole === "super_admin";
  const manager = MANAGER_ROLES.includes(myRole.toLowerCase()) && me.gymId === gymId;
  if (!gymId || !(superAdmin || manager)) throw _err("permission-denied", "not-allowed");

  const reason = String(data?.reason || "").trim();
  if (reason.length < 3 || reason.length > 300) throw _err("invalid-argument", "reason");
  const field = String(data?.field || "");
  const gymRef = db.collection("gyms").doc(gymId);
  const ctx = await _gymContext(db, gymId);
  const now = Date.now();
  let targetRef;
  let targetType;
  let before;
  let after;
  let coachUid;
  let dateKey;

  if (SESSION_FIELDS.has(field)) {
    targetType = "session";
    targetRef = gymRef.collection("attendanceSessions").doc(String(data?.sessionId || "x"));
    const s = (await targetRef.get()).data();
    if (!s) throw _err("not-found", "session");
    coachUid = s.userId;
    dateKey = s.dateKey;
    if (field === "void") {
      after = data?.value === true;
      before = s.corrections?.void?.value === true;
    } else {
      after = Number(data?.value);
      if (!Number.isFinite(after) || after > now + 60000 || now - after > 400 * 86400000) {
        throw _err("invalid-argument", "value");
      }
      before = s.corrections?.[field]?.value ?? s[field] ?? null;
      const entry = field === "entryDetectedAt" ? after : (s.corrections?.entryDetectedAt?.value ?? s.entryDetectedAt);
      const exit = field === "exitDetectedAt" ? after : (s.corrections?.exitDetectedAt?.value ?? s.exitDetectedAt);
      if (exit != null && entry != null && exit <= entry) throw _err("invalid-argument", "order");
    }
  } else if (field === "approvedOvertimeMin") {
    targetType = "day";
    coachUid = String(data?.userId || "");
    dateKey = String(data?.dateKey || "");
    if (!coachUid || !/^\d{4}-\d{2}-\d{2}$/.test(dateKey)) throw _err("invalid-argument", "day");
    targetRef = gymRef.collection("attendanceDays").doc(`${coachUid}_${dateKey}`);
    const d = (await targetRef.get()).data() || {};
    before = Number(d.approvedOvertimeMin) || 0;
    after = Math.max(0, Math.min(24 * 60, Math.round(Number(data?.value) || 0)));
  } else {
    throw _err("invalid-argument", "field");
  }

  const corrRef = gymRef.collection("attendanceCorrections").doc();
  const batch = db.batch();
  batch.set(corrRef, {
    gymId, targetType, targetId: targetRef.id, userId: coachUid, dateKey, field,
    before, after, reason, by: uid, byName: _name(me), byRole: myRole,
    at: FieldValue.serverTimestamp(),
  });
  if (targetType === "session") {
    batch.set(targetRef, {
      corrections: { [field]: { value: after, correctionId: corrRef.id, by: uid, at: now } },
      corrected: true,
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  } else {
    batch.set(targetRef, {
      approvedOvertimeMin: after,
      corrections: { approvedOvertimeMin: { value: after, correctionId: corrRef.id, by: uid, at: now } },
      corrected: true,
      userId: coachUid,
      gymId,
      dateKey,
    }, { merge: true });
  }
  await batch.commit();

  const coach = (await db.collection("users").doc(coachUid).get()).data() || {};
  if (String(coach.role || "").toLowerCase() === "coach") {
    await recomputeDays(db, { gymId, uid: coachUid, name: _name(coach), ctx, dateKeys: [dateKey], now });
  }
  return { ok: true, correctionId: corrRef.id };
});

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: { normalizeSamples, sessionDoc, managerMessage, clockAr, _verification },
});
