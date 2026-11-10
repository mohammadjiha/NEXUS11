// Cloud Functions: club360. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  _dayKey,
  _daysBetweenKeys,
  _isSuperAdminRole,
  _logCoachAction,
} = require("./shared");


// ─── Member journey (Member Success Engine) ──────────────────────────────────
//
// Where every player is in their membership, recomputed once a day, with the
// reasons in data and one suggested next step for the coach.
//
// STAGES
//  new       joined in the last NEW_DAYS days
//  regular   trained in the last 7 days and at least REGULAR_MIN_28 times in 28
//  attention something needs a look: 7–13 idle days, training less than once a
//            week, pain reported this week, or the subscription ending soon
//  frozen    membership paused on purpose
//  lapsed    14+ idle days, never trained after the first weeks, or the
//            subscription ran out more than LAPSED_EXPIRED_DAYS ago
//
// WHERE IT IS WRITTEN (server only — no client can write any of these)
//  users/{uid}/journey/current      the player's own stage (player, coach, admin)
//  gyms/{gymId}/journey/latest      today's snapshot of every member of the gym
//  gyms/{gymId}/journeyDaily/{day}  counts per stage and the moves since the
//                                   previous run — the history that makes the
//                                   feature measurable ("how many came back")
const JOURNEY_NEW_DAYS = 21;
const JOURNEY_REGULAR_MIN_28 = 4;
const JOURNEY_LAPSED_EXPIRED_DAYS = 14;

/// Pure: the stage, reasons and next step for one player. [sessions28] is the
/// number of sessions logged in the last 28 days.
function _journeyFor(data, todayKey, sessions28, now) {
  const reasons = [];
  const r = (code, n) => reasons.push(n == null ? { code } : { code, n });

  const created = data.createdAt?.toDate?.() || null;
  const joinedDays = created ? _daysBetweenKeys(_dayKey(created), todayKey) : null;
  const lw = typeof data.lastWorkoutDate === "string" &&
    /^\d{4}-\d{2}-\d{2}$/.test(data.lastWorkoutDate) ? data.lastWorkoutDate : null;
  const idle = lw ? _daysBetweenKeys(lw, todayKey) : null;
  const total = Number(data.totalSessionsCompleted) || 0;

  const subEnd = data.subscriptionEnd?.toDate?.() || null;
  const subLeft = subEnd ? _daysBetweenKeys(todayKey, _dayKey(subEnd)) : null;
  const pain = data.lastPainFlagAt?.toDate?.() || null;
  const painRecent = !!pain && (now - pain) < 7 * 86400000;
  const pending = Number(data.pendingPlanSuggestions) || 0;
  const owes = Number(data.amountRemaining) || 0;

  // Frozen first: a paused member is not chased for anything.
  if (data.isFrozen === true) {
    r("frozen");
    return { stage: "frozen", reasons, next: "none" };
  }

  // Subscription over for a while: the membership itself has lapsed.
  if (subLeft != null && subLeft < -JOURNEY_LAPSED_EXPIRED_DAYS) {
    r("sub_expired", -subLeft);
    return { stage: "lapsed", reasons, next: "win_back" };
  }

  // New: the first weeks, whatever they did — the job is to get them going.
  if (joinedDays != null && joinedDays <= JOURNEY_NEW_DAYS) {
    if (total === 0 && idle == null) r("new_not_started", joinedDays);
    else r("new_started", total);
    if (painRecent) r("pain");
    return {
      stage: "new",
      reasons,
      next: painRecent ? "review_plan_pain"
        : (total === 0 && idle == null) ? (joinedDays >= 2 ? "welcome" : "none")
        : "first_weeks_checkin",
    };
  }

  // Lapsed: long gap, or never trained after the first weeks.
  if (idle == null || idle >= 14) {
    if (idle == null) r("never_trained");
    else r("idle", idle);
    if (subLeft != null && subLeft < 0) r("sub_expired", -subLeft);
    return { stage: "lapsed", reasons, next: "win_back" };
  }

  // Attention: collect every reason, pick the most useful single next step.
  let next = null;
  if (painRecent) { r("pain"); next = next || "review_plan_pain"; }
  if (idle >= 7) { r("idle", idle); next = next || "check_in"; }
  if (sessions28 < JOURNEY_REGULAR_MIN_28) {
    r("low_frequency", sessions28);
    next = next || "review_plan";
  }
  if (subLeft != null && subLeft < 0) { r("sub_expired", -subLeft); next = next || "renewal"; }
  else if (subLeft != null && subLeft <= 7) { r("sub_ending", subLeft); next = next || "renewal"; }
  if (next) {
    if (owes > 0) r("owes", Math.round(owes * 100) / 100);
    if (pending > 0) r("suggestions", pending);
    return { stage: "attention", reasons, next };
  }

  // Regular.
  r("steady", sessions28);
  const streak = Number(data.currentStreak) || 0;
  if (streak >= 3) r("streak", streak);
  if (pending > 0) r("suggestions", pending);
  return {
    stage: "regular",
    reasons,
    next: pending > 0 ? "review_suggestions" : "none",
  };
}

exports.computeMemberJourney = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("30 3 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const todayKey = _dayKey(now);
    const since28 = new Date(now.getTime() - 28 * 86400000).toISOString().slice(0, 19);

    const snap = await db.collection("users").where("role", "==", "player").get();

    // Yesterday's snapshot per gym: where each member was, and since when.
    const prevByGym = new Map();
    const prevFor = async (gymId) => {
      if (prevByGym.has(gymId)) return prevByGym.get(gymId);
      const d = await db.collection("gyms").doc(gymId).collection("journey").doc("latest").get();
      const members = (d.exists && d.data().members) || {};
      prevByGym.set(gymId, members);
      return members;
    };

    const byGym = new Map(); // gymId → { members, counts, transitions }
    let userWrites = db.batch();
    let ops = 0;
    const flush = async () => {
      if (ops > 0) { await userWrites.commit(); userWrites = db.batch(); ops = 0; }
    };

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true || data.isActive === false) continue;
      const uid = doc.id;

      // Sessions in the last 28 days — only asked for players who trained in
      // that window at all, which is most of the query cost saved.
      let sessions28 = 0;
      const lw = typeof data.lastWorkoutDate === "string" ? data.lastWorkoutDate : null;
      if (lw && /^\d{4}-\d{2}-\d{2}$/.test(lw) && _daysBetweenKeys(lw, todayKey) <= 28) {
        try {
          const c = await db.collection("users").doc(uid).collection("workoutHistory")
            .where("timestampIso", ">=", since28).count().get();
          sessions28 = c.data().count || 0;
        } catch (e) {
          console.warn(`[journey] count failed uid=${uid}: ${e.message}`);
        }
      }

      const j = _journeyFor(data, todayKey, sessions28, now);
      const gymId = typeof data.gymId === "string" && data.gymId ? data.gymId : null;

      let since = todayKey;
      let from = null;
      if (gymId) {
        const prev = (await prevFor(gymId))[uid];
        if (prev && prev.s === j.stage && prev.since) since = prev.since;
        if (prev && prev.s !== j.stage) from = prev.s;

        if (!byGym.has(gymId)) byGym.set(gymId, { members: {}, counts: {}, transitions: {} });
        const g = byGym.get(gymId);
        g.members[uid] = {
          s: j.stage, r: j.reasons, n: j.next, since,
          coach: data.assignedCoachUid || null,
        };
        g.counts[j.stage] = (g.counts[j.stage] || 0) + 1;
        if (from) g.transitions[`${from}>${j.stage}`] = (g.transitions[`${from}>${j.stage}`] || 0) + 1;
      }

      userWrites.set(
        db.collection("users").doc(uid).collection("journey").doc("current"),
        {
          stage: j.stage, reasons: j.reasons, next: j.next, since,
          previousStage: from, sessions28, day: todayKey,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true },
      );
      ops++;
      if (ops >= 400) await flush();
    }
    await flush();

    for (const [gymId, g] of byGym) {
      const gymRef = db.collection("gyms").doc(gymId);
      const batch = db.batch();
      batch.set(gymRef.collection("journey").doc("latest"), {
        day: todayKey, counts: g.counts, members: g.members,
        updatedAt: FieldValue.serverTimestamp(),
      });
      batch.set(gymRef.collection("journeyDaily").doc(todayKey), {
        day: todayKey, counts: g.counts, transitions: g.transitions,
        updatedAt: FieldValue.serverTimestamp(),
      });
      await batch.commit();
    }

    console.log(`[computeMemberJourney] ${snap.size} players · gyms=${byGym.size} · day=${todayKey}`);
  });

// A chat message sent by a coach.
exports.onCoachChatMessage = functions.firestore
  .document("chats/{chatId}/messages/{messageId}")
  .onCreate(async (snap) => {
    const m = snap.data() || {};
    await _logCoachAction(m.senderId, "messages");
    return null;
  });

// A coach edited a player's workout plan (one save = one edit).
exports.onCoachPlanWritten = functions.firestore
  .document("users/{uid}/appData/coach_plan")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    const a = change.after.data() || {};
    const b = change.before.exists ? change.before.data() || {} : {};
    const at = a.updatedAt?.toMillis?.() || 0;
    const bt = b.updatedAt?.toMillis?.() || 0;
    if (at === bt) return null;
    await _logCoachAction(a.coachId, "planEdits");
    return null;
  });

// A coach scheduled (or moved) a session with a player.
exports.onCoachSessionWritten = functions.firestore
  .document("users/{uid}/appData/coach_session")
  .onWrite(async (change) => {
    if (!change.after.exists) return null;
    const a = change.after.data() || {};
    const b = change.before.exists ? change.before.data() || {} : {};
    const at = a.sessionAt?.toMillis?.() || 0;
    const bt = b.sessionAt?.toMillis?.() || 0;
    if (!at || at === bt) return null;
    await _logCoachAction(a.setByCoachUid, "sessions");
    return null;
  });

function nutritionPlanChanged(before, after) {
  const {isDeepStrictEqual} = require("node:util");
  const fields = ["meals", "coachNote", "totalCalories", "protein", "carbs", "fat"];
  return fields.some(key => !isDeepStrictEqual(before[key], after[key]));
}

// A coach saved a player's nutrition plan.
exports.onCoachNutritionWritten = functions.firestore
  .document("users/{uid}/coachNutritionPlan/current")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const a = change.after.data() || {};
    const b = change.before.exists ? change.before.data() || {} : {};
    if (!nutritionPlanChanged(b, a)) return null;
    const id = require("node:crypto").createHash("sha256")
      .update(context.eventId).digest("hex");
    const ref = getFirestore().collection("users").doc(context.params.uid)
      .collection("notifications").doc(`nutrition_plan_${id}`);
    try {
      await ref.create({
        title: "🍽️ تم تحديث خطتك الغذائية",
        body: "الكوتش حدّث خطتك الغذائية. افتح التطبيق لمراجعة الوجبات.",
        type: "nutrition_plan_updated",
        route: "/dashboard?tab=nutrition",
        senderId: a.coachUid || "",
        read: false,
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if (error.code === 6 || error.code === "already-exists") return null;
      throw error;
    }
    await _logCoachAction(a.coachUid, "nutritionEdits");
    return null;
  });

// ─── onProgressNoteWritten ────────────────────────────────────────────────────
// The coach wrote (or rewrote) their note on a player's monthly progress
// report — tell the player, once per month's note: the notification id is
// derived from the month, so an edit refreshes it instead of stacking.
exports.onProgressNoteWritten = functions.firestore
  .document("users/{uid}/progressNotes/{monthId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const after = change.after.data() || {};
    const before = change.before.exists ? change.before.data() || {} : {};
    if ((before.note || "") === (after.note || "")) return null;

    const { uid, monthId } = context.params;
    await _logCoachAction(after.coachId, "notes");
    const coach = (after.coachName || "").trim();
    await getFirestore().collection("users").doc(uid)
      .collection("notifications").doc(`progress_note_${monthId}`)
      .set({
        title: "📋 ملاحظة جديدة على تقرير تقدّمك",
        body: coach
          ? `${coach} كتبلك ملاحظة على تقرير الشهر — افتحه وشوف.`
          : "مدربك كتبلك ملاحظة على تقرير الشهر — افتحه وشوف.",
        type: "progress_note",
        route: "/progress_report",
        read: false,
        senderId: after.coachId || null,
        createdAt: FieldValue.serverTimestamp(),
      });
    return null;
  });

// ─── club360Stats ─────────────────────────────────────────────────────────────
//
// Club 360: one call that answers "where is the club gaining or losing" for a
// period, next to the period before it of the same length.
//
//   data: { gymId, period: 'month' | '30' | '90' }
//
// For the gym's owner/admin and super admins (it shows money). Everything is
// read with the Admin SDK because some of it (kitchen and shop orders, other
// members' payments across the gym) is not readable by any client.
//
// HOW EACH NUMBER IS MADE
//  members      users of the gym with role 'player' (not deleted)
//  new          createdAt inside the window
//  training     players with ≥1 logged session in the window
//  renewed      distinct players with a renewal payment in the window (type
//               'renewal', or a 'subscription' payment from a member who
//               joined more than 3 days before it)
//  lapsed       subscription ended inside the window and still not renewed
//  collected    sum of payments dated inside the window
//  overdue      current amountRemaining > 0 (a snapshot, no history)
//  plans        users/{uid}/appData/plan_prefs.source, and whether a coach
//               nutrition plan exists
//  coaches      assigned players, how many trained, and the coachActivity
//               counters (tracked from the day those triggers were deployed)
//  sales        meal and shop orders placed by the gym's members (not
//               cancelled) — count and amount paid by members
const AMMAN_OFFSET_MS = 3 * 60 * 60 * 1000;

function _ammanMidnight(y, m, d) {
  // Amman is UTC+3 all year (no DST since 2022).
  return new Date(Date.UTC(y, m - 1, d) - AMMAN_OFFSET_MS);
}

/// The current and previous windows for a period, as Dates and local keys.
function _club360Windows(period, now) {
  const today = _dayKey(now); // yyyy-MM-dd, Amman
  const [y, m, d] = today.split("-").map(Number);
  const tomorrow = new Date(_ammanMidnight(y, m, d).getTime() + 86400000);
  let curStart, prevStart, prevEnd;
  if (period === "month") {
    curStart = _ammanMidnight(y, m, 1);
    // Same number of days at the start of the previous month.
    const py = m === 1 ? y - 1 : y;
    const pm = m === 1 ? 12 : m - 1;
    prevStart = _ammanMidnight(py, pm, 1);
    const daysInPrev = new Date(Date.UTC(py, pm, 0)).getUTCDate();
    prevEnd = _ammanMidnight(py, pm, Math.min(d, daysInPrev) + 0);
    prevEnd = new Date(prevEnd.getTime() + 86400000);
  } else {
    const n = period === "90" ? 90 : 30;
    curStart = new Date(tomorrow.getTime() - n * 86400000);
    prevStart = new Date(curStart.getTime() - n * 86400000);
    prevEnd = curStart;
  }
  const localIso = (dt) => new Date(dt.getTime() + AMMAN_OFFSET_MS).toISOString().slice(0, 19);
  return {
    curStart, curEnd: tomorrow, prevStart, prevEnd,
    keys: {
      curStart: _dayKey(curStart), curEnd: today,
      prevStart: _dayKey(prevStart), prevEnd: _dayKey(new Date(prevEnd.getTime() - 1)),
    },
    iso: {
      curStart: localIso(curStart), curEnd: localIso(tomorrow),
      prevStart: localIso(prevStart), prevEnd: localIso(prevEnd),
    },
  };
}

const _inWin = (t, a, b) => t != null && t >= a && t < b;

exports.club360Stats = functions
  .runWith({ timeoutSeconds: 120, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const gymId = String((data && data.gymId) || "").trim();
    const period = ["month", "30", "90"].includes(String(data && data.period))
      ? String(data.period) : "month";
    if (!gymId) throw new functions.https.HttpsError("invalid-argument", "gymId required.");

    const caller = (await db.collection("users").doc(context.auth.uid).get()).data() || {};
    const role = String(caller.role || "").toLowerCase();
    const allowed = _isSuperAdminRole(caller.role) ||
      (["owner", "admin", "gym_admin"].includes(role) && caller.gymId === gymId);
    if (!allowed) throw new functions.https.HttpsError("permission-denied", "Not your gym.");

    const now = new Date();
    const W = _club360Windows(period, now);
    const t = (ts) => ts?.toDate?.()?.getTime?.() ?? null;
    const cS = W.curStart.getTime(), cE = W.curEnd.getTime();
    const pS = W.prevStart.getTime(), pE = W.prevEnd.getTime();

    // ── Members ─────────────────────────────────────────────────────────
    const usersSnap = await db.collection("users").where("gymId", "==", gymId).get();
    const players = [];
    const coachesById = new Map();
    for (const doc of usersSnap.docs) {
      const u = doc.data();
      if (u.isDeleted === true) continue;
      const r = String(u.role || "").toLowerCase();
      if (r === "player" || r === "") players.push({ id: doc.id, ...u });
      else if (r === "coach") coachesById.set(doc.id, u);
    }
    const playerIds = new Set(players.map((p) => p.id));

    let active = 0, frozen = 0, newCur = 0, newPrev = 0;
    let lapsedCur = 0, endingSoon = 0;
    let overdueTotal = 0, overdueCount = 0, overdueExpiredTotal = 0, overdueExpiredCount = 0;
    const weekMs = 7 * 86400000;
    const weeks = new Array(12).fill(0);
    const trendStart = cE - 12 * weekMs;

    for (const p of players) {
      if (p.isActive !== false) active++;
      if (p.isFrozen === true) frozen++;
      const created = t(p.createdAt);
      if (_inWin(created, cS, cE)) newCur++;
      if (_inWin(created, pS, pE)) newPrev++;
      if (created != null && created >= trendStart && created < cE) {
        weeks[Math.min(11, Math.floor((created - trendStart) / weekMs))]++;
      }
      const end = t(p.subscriptionEnd);
      if (end != null && _inWin(end, cS, cE) && end < now.getTime()) lapsedCur++;
      if (end != null && end >= now.getTime() && end < now.getTime() + weekMs) endingSoon++;
      const owes = Number(p.amountRemaining) || 0;
      if (owes > 0) {
        overdueTotal += owes; overdueCount++;
        if (end != null && end < now.getTime()) { overdueExpiredTotal += owes; overdueExpiredCount++; }
      }
    }

    // ── Payments ────────────────────────────────────────────────────────
    let collectedCur = 0, collectedPrev = 0, paymentsCur = 0, paymentsPrev = 0;
    const renewedCur = new Set(), renewedPrev = new Set();
    const createdById = new Map(players.map((p) => [p.id, t(p.createdAt)]));
    try {
      const pay = await db.collectionGroup("payments")
        .where("gymId", "==", gymId).orderBy("createdAt", "desc").get();
      for (const d of pay.docs) {
        const x = d.data();
        const at = t(x.paymentDate) ?? t(x.createdAt);
        if (at == null || at < pS) continue;
        const amount = Number(x.amount) || 0;
        const uid = x.playerUid || d.ref.parent.parent?.id || "";
        const type = String(x.type || "subscription");
        const joined = createdById.get(uid);
        const isRenewal = type === "renewal" ||
          (type === "subscription" && joined != null && joined < at - 3 * 86400000);
        if (_inWin(at, cS, cE)) {
          collectedCur += amount; paymentsCur++;
          if (isRenewal && uid) renewedCur.add(uid);
        } else if (_inWin(at, pS, pE)) {
          collectedPrev += amount; paymentsPrev++;
          if (isRenewal && uid) renewedPrev.add(uid);
        }
      }
    } catch (e) {
      console.warn(`[club360] payments: ${e.message}`);
    }
    // A member who lapsed and then renewed inside the window is not lapsed.
    const renewalRate = (renewedCur.size + lapsedCur) === 0
      ? null : renewedCur.size / (renewedCur.size + lapsedCur);

    // ── Training and plans ──────────────────────────────────────────────
    const horizonKey = W.keys.prevStart;
    let trainingCur = 0, trainingPrev = 0, sessionsCur = 0, sessionsPrev = 0;
    const sessionsByPlayer = new Map();
    const chunks = (arr, n) => {
      const out = [];
      for (let i = 0; i < arr.length; i += n) out.push(arr.slice(i, i + n));
      return out;
    };
    const recent = players.filter((p) =>
      typeof p.lastWorkoutDate === "string" && p.lastWorkoutDate >= horizonKey);
    for (const group of chunks(recent, 25)) {
      await Promise.all(group.map(async (p) => {
        const col = db.collection("users").doc(p.id).collection("workoutHistory");
        try {
          const [c, q] = await Promise.all([
            col.where("timestampIso", ">=", W.iso.curStart)
              .where("timestampIso", "<", W.iso.curEnd).count().get(),
            col.where("timestampIso", ">=", W.iso.prevStart)
              .where("timestampIso", "<", W.iso.prevEnd).count().get(),
          ]);
          const cur = c.data().count || 0, prev = q.data().count || 0;
          sessionsByPlayer.set(p.id, cur);
          sessionsCur += cur; sessionsPrev += prev;
          if (cur > 0) trainingCur++;
          if (prev > 0) trainingPrev++;
        } catch (e) {
          console.warn(`[club360] sessions uid=${p.id}: ${e.message}`);
        }
      }));
    }

    const plans = { coach: 0, self: 0, none: 0, coachNutrition: 0 };
    for (const group of chunks(players, 100)) {
      const prefRefs = group.map((p) =>
        db.collection("users").doc(p.id).collection("appData").doc("plan_prefs"));
      const nutRefs = group.map((p) =>
        db.collection("users").doc(p.id).collection("coachNutritionPlan").doc("current"));
      const [prefs, nuts] = await Promise.all([db.getAll(...prefRefs), db.getAll(...nutRefs)]);
      for (const s of prefs) {
        const x = s.exists ? s.data() : null;
        if (!x || x.chosen !== true) plans.none++;
        else if (x.source === "coach") plans.coach++;
        else plans.self++;
      }
      for (const s of nuts) if (s.exists) plans.coachNutrition++;
    }

    // ── Coaches ─────────────────────────────────────────────────────────
    const actCur = {}, actPrev = {};
    let trackingSince = null;
    try {
      const acts = await db.collection("gyms").doc(gymId).collection("coachActivity")
        .where("day", ">=", W.keys.prevStart).get();
      const first = await db.collection("gyms").doc(gymId).collection("coachActivity")
        .orderBy("day").limit(1).get();
      trackingSince = first.empty ? null : first.docs[0].data().day || null;
      for (const d of acts.docs) {
        const x = d.data();
        const day = x.day || d.id;
        const bucket = day >= W.keys.curStart ? actCur
          : day <= W.keys.prevEnd ? actPrev : null;
        if (!bucket) continue;
        for (const [uid, counts] of Object.entries(x.coaches || {})) {
          bucket[uid] = bucket[uid] || {};
          for (const [k, v] of Object.entries(counts || {})) {
            bucket[uid][k] = (bucket[uid][k] || 0) + (Number(v) || 0);
          }
        }
      }
    } catch (e) {
      console.warn(`[club360] coachActivity: ${e.message}`);
    }
    for (const uid of [...Object.keys(actCur), ...Object.keys(actPrev)]) {
      if (!coachesById.has(uid)) {
        const u = (await db.collection("users").doc(uid).get()).data();
        if (u && u.gymId === gymId) coachesById.set(uid, u);
      }
    }
    const coaches = [...coachesById.entries()].map(([uid, u]) => {
      const mine = players.filter((p) => p.assignedCoachUid === uid);
      return {
        uid,
        name: `${u.firstName || ""} ${u.lastName || ""}`.trim() || u.email || "",
        players: mine.length,
        trainingPlayers: mine.filter((p) => (sessionsByPlayer.get(p.id) || 0) > 0).length,
        sessions: mine.reduce((s, p) => s + (sessionsByPlayer.get(p.id) || 0), 0),
        actions: actCur[uid] || {},
        actionsPrev: actPrev[uid] || {},
      };
    }).sort((a, b) => b.players - a.players);
    const unassigned = players.filter((p) => !p.assignedCoachUid).length;

    // ── Sales by the gym's members ──────────────────────────────────────
    const sales = {
      mealOrdersCur: 0, mealAmountCur: 0, mealOrdersPrev: 0, mealAmountPrev: 0,
      shopOrdersCur: 0, shopAmountCur: 0, shopOrdersPrev: 0, shopAmountPrev: 0,
    };
    try {
      const meals = await db.collection("mealOrders")
        .where("createdAt", ">=", W.prevStart).get();
      for (const d of meals.docs) {
        const x = d.data();
        if (!playerIds.has(x.uid) || x.status === "cancelled") continue;
        const at = t(x.createdAt);
        const amt = Number(x.totalAmount) || 0;
        if (_inWin(at, cS, cE)) { sales.mealOrdersCur++; sales.mealAmountCur += amt; }
        else if (_inWin(at, pS, pE)) { sales.mealOrdersPrev++; sales.mealAmountPrev += amt; }
      }
    } catch (e) {
      console.warn(`[club360] mealOrders: ${e.message}`);
    }
    try {
      const shop = await db.collection("shopOrders").where("gymId", "==", gymId).get();
      for (const d of shop.docs) {
        const x = d.data();
        if (!playerIds.has(x.uid) || x.status === "cancelled") continue;
        const at = t(x.createdAt);
        const amt = Number(x.totalAmount) || 0;
        if (_inWin(at, cS, cE)) { sales.shopOrdersCur++; sales.shopAmountCur += amt; }
        else if (_inWin(at, pS, pE)) { sales.shopOrdersPrev++; sales.shopAmountPrev += amt; }
      }
    } catch (e) {
      console.warn(`[club360] shopOrders: ${e.message}`);
    }

    const r2 = (v) => Math.round(v * 100) / 100;
    return {
      period,
      window: W.keys,
      members: {
        total: players.length, active, frozen, newCur, newPrev,
        trainingCur, trainingPrev, signupsWeekly: weeks,
      },
      renewals: {
        renewedCur: renewedCur.size, renewedPrev: renewedPrev.size,
        lapsedCur, renewalRate, endingSoon,
      },
      money: {
        collectedCur: r2(collectedCur), collectedPrev: r2(collectedPrev),
        paymentsCur, paymentsPrev,
        overdueTotal: r2(overdueTotal), overdueCount,
        overdueExpiredTotal: r2(overdueExpiredTotal), overdueExpiredCount,
      },
      plans: { ...plans, sessionsCur, sessionsPrev },
      coaches, unassigned, trackingSince,
      sales: Object.fromEntries(Object.entries(sales).map(([k, v]) => [k, r2(v)])),
    };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    nutritionPlanChanged,
    JOURNEY_NEW_DAYS,
    JOURNEY_REGULAR_MIN_28,
    JOURNEY_LAPSED_EXPIRED_DAYS,
    _journeyFor,
    AMMAN_OFFSET_MS,
    _ammanMidnight,
    _club360Windows,
    _inWin,
  },
});
