// Cloud Functions: adaptive coaching. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  _logCoachAction,
} = require("./shared");


// ─── Adaptive coaching: plan suggestions ──────────────────────────────────────
//
// After each workout the player rates it (easy … too hard) and may flag pain.
// That write lands on the session doc as `feedback`, and this trigger reads
// the player's last few sessions to suggest ONE concrete change per exercise
// when the numbers clearly call for it. It never changes a plan by itself:
// every suggestion waits for the coach — or, for a player without a coach,
// the player — to approve, edit or reject it.
//
// THE RULES (per exercise, over its last appearances)
//  • up    — the last 2 times: every set done at the TOP of the rep range, and
//            not rated hard. → +5% weight (at least +2.5 kg), rounded to 2.5;
//            bodyweight → one more set (max 5).
//  • down  — the last 2 times: sets missed, reps under the range, or rated
//            "too hard". → −10% weight; bodyweight → rep range lowered by 2.
//  • stall — the last 3 times: same weight, reps not improving, neither easy
//            nor failing. → a lighter week (−10%) to break the plateau.
//  • pain  — the player flagged it. → NO load change; the coach is told.
// One pending suggestion per exercise (a newer one replaces it), nothing new
// for 10 days after a decision on it, and at most 3 per workout.

function _parseRepRange(reps) {
  const m = String(reps || "").match(/(\d+)\s*[-–]\s*(\d+)/);
  if (m) return [Number(m[1]), Number(m[2])];
  const n = parseInt(reps, 10);
  return Number.isFinite(n) && n > 0 ? [n, n] : null;
}

function _round25(x) {
  return Math.max(0, Math.round(x / 2.5) * 2.5);
}

function _exerciseSlug(name) {
  return String(name || "")
    .toLowerCase()
    .replace(/[^a-z0-9؀-ۿ]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .slice(0, 80) || "exercise";
}

/// [trustRir] false during the player's first weeks: "how many reps were
/// left" is a skill people learn, and early answers are mostly guesses, so
/// the suggestions lean on reps, sets and the session rating alone until then.
///
/// [atMs] is when the session happened (ms since epoch, 0 when unknown); the
/// stall rule needs the appearances to span enough calendar time.
function _appearance(exLog, feedback, trustRir = true, atMs = 0) {
  const sets = Array.isArray(exLog.sets) ? exLog.sets : [];
  const range = _parseRepRange(exLog.targetReps);
  const done = sets.filter((x) => x && !x.skipped);
  const reps = done.map((x) => parseInt(x.reps, 10)).filter(Number.isFinite);
  const kgs = done.map((x) => parseFloat(x.kg)).filter(Number.isFinite);
  const rirs = !trustRir ? [] : done
    .map((x) => (typeof x.rir === "number" ? x.rir : null))
    .filter((v) => v !== null);
  const rating = feedback && typeof feedback.rating === "number" ? feedback.rating : null;
  const avgRir = rirs.length ? rirs.reduce((a, b) => a + b, 0) / rirs.length : null;
  const allDone = sets.length > 0 && done.length === sets.length;
  const topReps = !!range && reps.length > 0 && reps.length === done.length &&
    reps.every((r) => r >= range[1]);
  const underReps = !!range && reps.some((r) => r < range[0]);
  // A set the player marked as painful or as form breaking down is not
  // evidence of being ready for more — mirrors the app's ProgressionEngine.
  // "Still a little pain" (or worse) when asked before the first set counts
  // the same way.
  const flagged = done.some((x) => x.pain === true || x.formBreak === true) ||
    exLog.painCheck === "mild" || exLog.painCheck === "worse";
  // The hardest set, not the average: 4 / 2 / 0 averages 2 with the last
  // set ground out to failure (the app's Why.hardestSet).
  const minRir = rirs.length ? Math.min(...rirs) : null;
  const targetRir = Number.isFinite(Number(exLog.targetRir)) && exLog.targetRir !== null &&
    exLog.targetRir !== undefined ? Number(exLog.targetRir) : 2;
  const hardestSet = minRir !== null && targetRir >= 2 && minRir <= targetRir - 2;
  return {
    at: Number.isFinite(atMs) ? atMs : 0,
    flagged,
    range,
    allDone,
    topReps,
    underReps,
    anySkipped: done.length < sets.length,
    avgRir,
    minRir,
    rating,
    maxKg: kgs.length ? Math.max(...kgs) : 0,
    maxReps: reps.length ? Math.max(...reps) : 0,
    targetSets: Number(exLog.targetSets) || sets.length || 0,
    targetReps: String(exLog.targetReps || ""),
    targetWeight: Number(exLog.targetWeight) || 0,
    easy: allDone && topReps && !flagged && !hardestSet &&
      !(rating !== null && rating >= 3) &&
      !(avgRir !== null && avgRir < 1),
    hard: done.length < sets.length || underReps || rating === 4 ||
      (avgRir !== null && avgRir === 0 && rating !== null && rating >= 3),
  };
}

function _fmtKg(x) {
  return Number.isInteger(x) ? String(x) : x.toFixed(1);
}

const STEP = 2.5;
const STEP_MAX_JUMP = 0.125;
const LONG_GAP_DAYS = 28;

function _ceil25(x) {
  return Math.ceil(x / STEP - 1e-9) * STEP;
}
const STALL_SESSIONS = 4;
const STALL_DAYS = 21;

/// One suggestion for an exercise from its appearances (newest first), or null.
function _suggestFor(name, apps) {
  const a = apps[0];
  if (!a) return null;
  const w = a.targetWeight > 0 ? a.targetWeight : a.maxKg;
  const cur = { sets: a.targetSets, reps: a.targetReps, weight: w };

  if (apps.length >= 2 && apps[0].easy && apps[1].easy) {
    const hi = a.range ? a.range[1] : null;
    const rirNote = a.avgRir !== null && a.avgRir >= 2
      ? { ar: ` وضل معك تقريباً ${Math.round(a.avgRir)} تكرارات`, en: ` with about ${Math.round(a.avgRir)} reps left` }
      : { ar: "", en: "" };
    // Back after a month or more: the app recalibrates from the first sets;
    // no plan change on the strength of the first session back.
    if (apps[0].at > 0 && apps[1].at > 0 &&
        apps[0].at - apps[1].at >= LONG_GAP_DAYS * 86400000) {
      return null;
    }
    if (w > 0) {
      // The smallest plate step, not a percentage: and when that step is too
      // big a jump for a light weight (> 12.5%), suggest nothing — the app
      // adds reps first in the session instead.
      const nw = _round25(w + 2.5);
      if ((nw - w) / w > STEP_MAX_JUMP) return null;
      return {
        kind: "weight_up",
        current: cur,
        proposed: { ...cur, weight: nw },
        reasonAr: `آخر جلستين خلّصت كل الجولات بأعلى التكرار${hi ? ` (${hi})` : ""}${rirNote.ar}. وقت ترفع الوزن من ${_fmtKg(w)} لـ ${_fmtKg(nw)} كغ.`,
        reasonEn: `Last two sessions: every set done at the top of the range${hi ? ` (${hi})` : ""}${rirNote.en}. Time to go from ${_fmtKg(w)} to ${_fmtKg(nw)} kg.`,
      };
    }
    if (cur.sets > 0 && cur.sets < 5) {
      return {
        kind: "volume_up",
        current: cur,
        proposed: { ...cur, sets: cur.sets + 1 },
        reasonAr: `آخر جلستين خلّصت كل الجولات بأعلى التكرار${rirNote.ar}. جولة زيادة (${cur.sets + 1} بدل ${cur.sets}).`,
        reasonEn: `Last two sessions: every set at the top of the range${rirNote.en}. One more set (${cur.sets + 1} instead of ${cur.sets}).`,
      };
    }
    return null;
  }

  if (apps.length >= 2 && apps[0].hard && apps[1].hard) {
    const why = a.rating === 4
      ? { ar: "قيّمت الجلسة صعب كثير", en: "you rated the session too hard" }
      : a.anySkipped
        ? { ar: "ما قدرت تكمّل كل الجولات", en: "sets were left unfinished" }
        : { ar: "التكرارات كانت أقل من المطلوب", en: "reps fell short of the range" };
    // About 5 % lighter on 2.5 kg steps, at least one step — the app's
    // repeated-miss cut. When even one step is more than 12.5 % (a light
    // weight), lower the reps instead.
    if (w > 0 && STEP / w <= STEP_MAX_JUMP) {
      const nw = Math.min(w - STEP, _ceil25(w * 0.95));
      if (nw > 0 && nw < w) {
        return {
          kind: "weight_down",
          current: cur,
          proposed: { ...cur, weight: nw },
          reasonAr: `آخر جلستين ${why.ar}. تخفيف الوزن من ${_fmtKg(w)} لـ ${_fmtKg(nw)} كغ بيخلّيك تكمّل الجولات بأداء صح.`,
          reasonEn: `Last two sessions: ${why.en}. Dropping from ${_fmtKg(w)} to ${_fmtKg(nw)} kg lets you finish every set with good form.`,
        };
      }
    }
    if (a.range && a.range[0] > 3) {
      const lo = Math.max(1, a.range[0] - 2);
      const hi = Math.max(lo, a.range[1] - 2);
      const nr = lo === hi ? String(lo) : `${lo}-${hi}`;
      return {
        kind: "reps_down",
        current: cur,
        proposed: { ...cur, reps: nr },
        reasonAr: `آخر جلستين ${why.ar}. نزّل التكرار لـ ${nr} لحد ما تقوى عليه.`,
        reasonEn: `Last two sessions: ${why.en}. Lower the reps to ${nr} until it gets easier.`,
      };
    }
    return null;
  }

  // A plateau needs more than three sessions: 4 appearances over at least
  // 21 days (same as the app's ProgressionEngine.detectPlateau), all at one
  // weight with no rep gain. Fewer is ordinary day-to-day noise.
  if (apps.length >= STALL_SESSIONS && w > 0) {
    const n = apps[0];
    const o = apps[STALL_SESSIONS - 1];
    const window = apps.slice(0, STALL_SESSIONS);
    const sameW = n.maxKg > 0 && window.every((x) => x.maxKg === n.maxKg);
    const noGain = n.maxReps <= o.maxReps;
    const spanOk = n.at > 0 && o.at > 0 && n.at - o.at >= STALL_DAYS * 86400000;
    if (sameW && noGain && spanOk && !n.easy && !n.hard && !n.flagged) {
      const nw = _round25(w * 0.9);
      if (nw > 0 && nw < w) {
        return {
          kind: "deload",
          current: cur,
          proposed: { ...cur, weight: nw },
          reasonAr: `${STALL_SESSIONS} جلسات على نفس الوزن (${_fmtKg(n.maxKg)} كغ) بدون تحسّن بالتكرار. أسبوع أخف (${_fmtKg(nw)} كغ) بيساعدك تكسر الثبات وترجع أقوى.`,
          reasonEn: `${STALL_SESSIONS} sessions at the same weight (${_fmtKg(n.maxKg)} kg) with no rep gains. A lighter week (${_fmtKg(nw)} kg) helps break the plateau.`,
        };
      }
    }
  }
  return null;
}

exports.onWorkoutFeedback = functions.firestore
  .document("users/{uid}/workoutHistory/{sessionId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    // Only the moment the rating is first attached.
    if (before.feedback || !after.feedback) return null;

    const { uid, sessionId } = context.params;
    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);
    const user = (await userRef.get()).data() || {};
    const name = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";

    // Who decides: the coach for a coach-plan session, the player otherwise.
    const coachUid = user.assignedCoachUid || null;
    const target = after.source === "coach" && coachUid ? "coach" : "self";
    const routineId = after.routineId || null;
    const routineName = after.routineName || "";

    const pain = Array.isArray(after.feedback.painExercises)
      ? after.feedback.painExercises.filter((x) => typeof x === "string")
      : [];

    // The player's recent sessions, newest first (this one included).
    const recent = await userRef.collection("workoutHistory")
      .orderBy("timestampIso", "desc").limit(10).get();
    const sessions = recent.docs.map((d) => d.data());

    const sugCol = userRef.collection("planSuggestions");
    const cooldownMs = 10 * 86400000;
    const writes = [];

    // Reps-in-reserve calibration: ignored for the first two weeks of
    // logging (one week for someone training 3+ years — their sense of it is
    // already reliable). See _appearance.
    let trustRir = true;
    let tired = false;
    try {
      const [firstSnap, setupSnap, reviewSnap] = await Promise.all([
        userRef.collection("workoutHistory").orderBy("timestampIso", "asc").limit(1).get(),
        userRef.collection("appData").doc("split_setup").get(),
        userRef.collection("weeklyReviews").orderBy("createdAt", "desc").limit(1).get(),
      ]);
      const firstIso = firstSnap.empty ? "" : String(firstSnap.docs[0].data().timestampIso || "");
      const firstMs = Date.parse(firstIso);
      const years = Number(((setupSnap.data() || {}).setupData || {}).yearsTraining);
      const calibrationMs = (years >= 3 ? 7 : 14) * 86400000;
      trustRir = Number.isFinite(firstMs) && Date.now() - firstMs >= calibrationMs;
      // A hard week in the weekly review (poor sleep, low energy or heavy
      // soreness in two areas) holds every "do more" suggestion until the
      // player reports a better one. Only a review from the last 8 days counts.
      if (!reviewSnap.empty) {
        const r = reviewSnap.docs[0].data();
        const at = r.createdAt && r.createdAt.toMillis ? r.createdAt.toMillis() : 0;
        tired = r.fatigue === true && Date.now() - at < 8 * 86400000;
      }
    } catch (e) {
      console.warn("[onWorkoutFeedback] calibration/review read failed:", e.message);
    }

    // ── Pain: tell, don't adjust ──────────────────────────────────────────
    for (const ex of pain) {
      writes.push({
        id: `pain_${_exerciseSlug(ex)}`,
        data: {
          kind: "pain",
          exercise: ex,
          routineId,
          routineName,
          target,
          current: null,
          proposed: null,
          reasonAr: `اللاعب حسّ بألم بتمرين ${ex}. ما في اقتراح تلقائي لهاد التمرين — راجع معه قبل الجلسة الجاية.`,
          reasonEn: `The player felt pain in ${ex}. No automatic suggestion for it — check in before the next session.`,
        },
      });
    }

    // ── Load suggestions ─────────────────────────────────────────────────
    const log = Array.isArray(after.exercisesLog) ? after.exercisesLog : [];
    let made = 0;
    for (const exLog of log) {
      if (made >= 3) break;
      const exName = exLog && exLog.name;
      if (!exName || pain.includes(exName)) continue;
      // Old sessions logged before targets existed cannot be judged.
      if (exLog.targetReps === undefined) continue;

      const apps = [];
      for (const s of sessions) {
        const e = (s.exercisesLog || []).find((x) => x && x.name === exName);
        if (e && e.targetReps !== undefined) {
          apps.push(_appearance(e, s.feedback, trustRir, Date.parse(String(s.timestampIso || "")) || 0));
        }
        if (apps.length >= STALL_SESSIONS) break;
      }
      const sug = _suggestFor(exName, apps);
      if (!sug) continue;
      if (tired && (sug.kind === "weight_up" || sug.kind === "volume_up")) continue;
      writes.push({
        id: _exerciseSlug(exName),
        data: { ...sug, exercise: exName, routineId, routineName, target },
      });
      made++;
    }

    let written = 0;
    for (const w of writes) {
      const ref = sugCol.doc(w.id);
      const prev = (await ref.get()).data();
      // Respect a recent decision on the same exercise.
      const decidedAt = prev?.decidedAt?.toDate?.()?.getTime?.() || 0;
      if (prev && prev.status !== "pending" && Date.now() - decidedAt < cooldownMs) continue;
      await ref.set({
        ...w.data,
        status: "pending",
        sessionId,
        createdAt: FieldValue.serverTimestamp(),
        decidedAt: null,
        decidedBy: null,
      });
      written++;
    }
    if (written === 0) return null;

    // Counters the coach's lists read from the player doc.
    const pendingCount = (await sugCol.where("status", "==", "pending").count().get()).data().count;
    await userRef.update({
      pendingPlanSuggestions: pendingCount,
      ...(pain.length ? { lastPainFlagAt: FieldValue.serverTimestamp() } : {}),
    });

    // Tell whoever decides.
    const loadCount = writes.filter((w) => w.data.kind !== "pain").length;
    if (target === "coach") {
      const title = pain.length ? "⚠️ لاعب حسّ بألم" : "💡 اقتراح لتعديل خطة";
      const body = pain.length
        ? `${name} حسّ بألم بـ ${pain.join("، ")}. شوف التفاصيل وراجع معه.`
        : `${name}: ${loadCount} اقتراح لتعديل خطته حسب أدائه. راجعها ووافق أو عدّل.`;
      await db.collection("users").doc(coachUid).collection("notifications").add({
        title, body, type: "plan_suggestion", route: "/coach_dashboard",
        playerId: uid, read: false, senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      // Pain on the player's OWN plan: the app has already acted (the
      // exercise left the plan, the area rests two weeks) and doesn't
      // diagnose — but their coach should know and check in. Before, only
      // lastPainFlagAt was set, which the coach saw only by opening a list.
      if (pain.length && coachUid) {
        await db.collection("users").doc(coachUid).collection("notifications").add({
          title: "🩹 لاعبك حسّ بألم",
          body: `${name} حسّ بألم بـ ${pain.join("، ")} بخطته التلقائية. التطبيق شال التمرين وريّح المنطقة أسبوعين. راجع معه، وإذا ضل الوجع وجّهه لمختص.`,
          type: "plan_suggestion", route: "/coach_dashboard",
          playerId: uid, read: false, senderId: uid,
          createdAt: FieldValue.serverTimestamp(),
        });
      }
    }
    if (target !== "coach" && loadCount > 0) {
      await userRef.collection("notifications").add({
        title: "💡 خطتك جاهزة تتطوّر",
        body: `عندك ${loadCount} اقتراح لتعديل تمارينك حسب أدائك. راجعها بصفحة التمرين.`,
        type: "plan_suggestion", route: "/dashboard", read: false,
        senderId: uid, createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

/// When a suggestion is decided: refresh the pending counter, and tell a
/// coach-plan player what their coach changed.
exports.onPlanSuggestionDecided = functions.firestore
  .document("users/{uid}/planSuggestions/{sid}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (before.status !== "pending" || after.status === "pending") return null;

    const { uid } = context.params;
    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);
    const pendingCount = (await userRef.collection("planSuggestions")
      .where("status", "==", "pending").count().get()).data().count;
    await userRef.update({ pendingPlanSuggestions: pendingCount });

    if (after.target === "coach" && after.decidedBy && after.decidedBy !== uid) {
      await _logCoachAction(after.decidedBy, "decisions");
    }

    const applied = after.status === "approved" || after.status === "edited";
    if (applied && after.target === "coach" && after.kind !== "pain") {
      const p = after.applied || after.proposed || {};
      const detail = after.kind === "weight_up" || after.kind === "weight_down" || after.kind === "deload"
        ? `${after.exercise}: ${_fmtKg(Number(after.current?.weight) || 0)} ← ${_fmtKg(Number(p.weight) || 0)} كغ`
        : after.kind === "volume_up"
          ? `${after.exercise}: ${p.sets} جولات`
          : after.kind === "reps_down"
            ? `${after.exercise}: ${p.reps} تكرار`
            : after.kind === "muscle_lighten"
              ? `${MUSCLE_AR[after.muscle] || after.exercise}: أسبوع أخف`
              : after.kind === "muscle_volume_up"
                ? `${MUSCLE_AR[after.muscle] || after.exercise}: جولة زيادة`
                : after.kind === "muscle_swap"
                  ? `${MUSCLE_AR[after.muscle] || after.exercise}: تبديل تمرين مساعد`
                  : after.exercise;
      await userRef.collection("notifications").add({
        title: "🏋️ مدربك عدّل خطتك",
        body: `حسب أدائك بآخر الجلسات — ${detail}`,
        type: "plan_update", route: "/dashboard", read: false,
        senderId: after.decidedBy || uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── Adaptive coaching: muscle-level rules (weekly review) ───────────────────
//
// The per-exercise suggestions above look at one lift at a time. This looks
// at each MUSCLE across the player's weekly reviews, where the app has
// written, per muscle, the week's working sets and whether its lifts went
// up, held or slipped (weekly_review_provider.dart: weekFromLog).
//
// THE RULES (latest review = this week, previous = the one before, ≤ 3 weeks)
//  • strain  — performance down AND a hard week (fatigue, or that area very
//              sore). → a lighter week for that muscle: about a third fewer
//              sets on its exercises for 7 days, then back to normal.
//  • plateau — performance flat in BOTH reviews, and both weeks well kept
//              (≥ 80% of planned sessions, 6 h+ sleep, not a hard week).
//              → below the top of the level's useful weekly range: +1 set on
//              the muscle's first exercise each day it is trained; at the top
//              already: swap one of its assistance exercises.
//  • watch   — one bad week (down, or tired / very sore): no change, just
//              marked so the coach sees it.
// Like the rest of the adaptive coaching, nothing changes by itself: each
// suggestion waits for the coach (coach plan) or the player (own plan).
// One suggestion per muscle; 14 days after a decision before a new one; at
// most 2 per review.

const MUSCLE_AREA = {
  Chest: "chest", Back: "back", Traps: "back", Shoulders: "shoulders",
  Legs: "legs", Biceps: "arms", Triceps: "arms", Forearms: "arms",
};
const MUSCLE_AR = {
  Chest: "الصدر", Back: "الظهر", Traps: "الترابيس", Shoulders: "الأكتاف",
  Legs: "الأرجل", Biceps: "البايسبس", Triceps: "الترايسبس", Forearms: "الساعد", Abs: "البطن",
};

function _weeklySetRange(level) {
  const l = String(level || "").toLowerCase();
  if (l.includes("adv") || l.includes("متقدم")) return { low: 12, high: 22 };
  if (l.includes("inter") || l.includes("متوسط")) return { low: 10, high: 20 };
  return { low: 6, high: 12 };
}

function _reviewKeptWell(r) {
  const planned = Number(r.sessionsPlanned) || 0;
  const done = Number(r.sessionsDone) || 0;
  const adherent = planned > 0 ? done / planned >= 0.8 : done >= 2;
  return adherent && Number(r.sleepBucket) >= 1 && r.fatigue !== true;
}

/// Each muscle's status from the latest review [r0] and the one before [r1]
/// (or null). Pure, so it can be checked on its own.
function _muscleStatuses(r0, r1, level) {
  const range = _weeklySetRange(level);
  const out = {};
  const muscles = (r0 && typeof r0.muscles === "object" && r0.muscles) || {};
  for (const [m, v] of Object.entries(muscles)) {
    if (!v || typeof v !== "object") continue;
    const sets = Number(v.sets) || 0;
    if (sets <= 0) continue;
    const t0 = String(v.trend || "unknown");
    const prev = r1 && r1.muscles && r1.muscles[m];
    const t1 = prev ? String(prev.trend || "unknown") : "unknown";
    const area = MUSCLE_AREA[m];
    const sore = area && r0.soreness ? Number(r0.soreness[area]) || 0 : 0;
    const strained = r0.fatigue === true || sore >= 2;
    let status;
    let action = null;
    if (t0 === "down" && strained) {
      status = "strain";
      action = "muscle_lighten";
    } else if (t0 === "flat" && t1 === "flat" && r1 &&
        _reviewKeptWell(r0) && _reviewKeptWell(r1)) {
      status = "plateau";
      action = sets < range.high ? "muscle_volume_up" : "muscle_swap";
    } else if (t0 === "down" || strained) {
      status = "watch";
    } else if (t0 === "up") {
      status = "progress";
    } else {
      status = "steady";
    }
    out[m] = {
      status, action, trend: t0, prevTrend: t1, sets,
      stalled: Array.isArray(v.stalled) ? v.stalled.filter((x) => typeof x === "string").slice(0, 4) : [],
    };
  }
  return out;
}

function _muscleSuggestion(m, st) {
  const ar = MUSCLE_AR[m] || m;
  if (st.action === "muscle_lighten") {
    return {
      kind: "muscle_lighten",
      proposed: { muscle: m, factor: 0.67, days: 7 },
      reasonAr: `أداء ${ar} نزل هالأسبوع مع تعب عالي. أسبوع أخف لهالعضلة (جولات أقل بالثلث تقريباً لمدة 7 أيام) بيخلّيها تتعافى، وبعدها بترجع الخطة متل ما هي.`,
      reasonEn: `${m} performance dropped this week along with high fatigue. A lighter week for it (about a third fewer sets for 7 days) lets it recover; then the plan goes back to normal.`,
    };
  }
  if (st.action === "muscle_volume_up") {
    return {
      kind: "muscle_volume_up",
      proposed: { muscle: m, addSets: 1 },
      reasonAr: `${ar} ثابت بآخر مراجعتين مع إنك ملتزم ونومك منيح (${st.sets} جولة بالأسبوع). زيادة صغيرة: جولة زيادة على أول تمرين لـ${ar} بكل يوم بتتمرّنها فيه.`,
      reasonEn: `${m} has held flat for two reviews while you trained consistently and slept well (${st.sets} sets a week). A small step up: one more set on its first exercise each day it is trained.`,
    };
  }
  return {
    kind: "muscle_swap",
    proposed: { muscle: m, stalled: st.stalled },
    reasonAr: `${ar} ثابت بآخر مراجعتين، وحجمه الأسبوعي (${st.sets} جولة) واصل لأعلى النطاق المفيد لمستواك. بدل ما نزيد جولات: نبدّل تمرين مساعد بتمرين قريب منه، والتمرين الأساسي بيضل متل ما هو.`,
    reasonEn: `${m} has held flat for two reviews and its weekly volume (${st.sets} sets) is already at the top of the useful range for your level. Instead of more sets: swap an assistance exercise for a close alternative; the main lift stays.`,
  };
}

exports.onWeeklyReviewWritten = functions.firestore
  .document("users/{uid}/weeklyReviews/{weekId}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const { uid } = context.params;
    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);

    const [userSnap, prefsSnap, setupSnap, reviewsSnap] = await Promise.all([
      userRef.get(),
      userRef.collection("appData").doc("plan_prefs").get(),
      userRef.collection("appData").doc("split_setup").get(),
      userRef.collection("weeklyReviews").orderBy("weekStart", "desc").limit(2).get(),
    ]);
    const user = userSnap.data() || {};
    if (reviewsSnap.empty) return null;
    const r0 = reviewsSnap.docs[0].data();
    let r1 = reviewsSnap.docs[1] ? reviewsSnap.docs[1].data() : null;
    // The one before only counts if it is within three weeks.
    if (r1) {
      const gap = Date.parse(r0.weekStart) - Date.parse(r1.weekStart);
      if (!(gap > 0 && gap <= 21 * 86400000)) r1 = null;
    }
    const level = ((setupSnap.data() || {}).setupData || {}).experienceLevel || "";
    const statuses = _muscleStatuses(r0, r1, level);

    // What the coach (and the player) can see: every muscle's status.
    await userRef.collection("trainingSignals").doc("latest").set({
      weekStart: r0.weekStart || context.params.weekId,
      muscles: statuses,
      updatedAt: FieldValue.serverTimestamp(),
    });

    // «كيف إصابتك؟» answered "worse" (a new answer, not a re-save of the
    // same) → the coach (or the gym's staff), and the player is reminded to
    // see a doctor. The plan keeps training around the injury either way.
    const wasWorse = change.before.exists && (change.before.data() || {}).injuryStatus === "worse";
    if (change.after.id === reviewsSnap.docs[0].id && r0.injuryStatus === "worse" && !wasWorse) {
      const hs = user.healthScreen || {};
      const ids = (hs.answers || {}).injury === true && Array.isArray(hs.injuryAreas) ? hs.injuryAreas : [];
      const pname = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";
      const what = ids.length ? ` (${_injuryText(ids)})` : "";
      await _tellHealthReviewers(db, user, uid, {
        title: "⚠️ إصابة لاعب صارت أسوأ",
        body: `${pname} قال بمراجعته الأسبوعية إن إصابته${what} صارت أسوأ. نصحه التطبيق يراجع دكتور — تواصل معه وراجع خطته.`,
      });
      await userRef.collection("notifications").add({
        title: "🩹 إصابتك صارت أسوأ",
        body: "راجع دكتور أو أخصائي علاج طبيعي لو سمحت. مدربك وصله تنبيه، وخطتك بتضل ماشية حوالين الإصابة.",
        type: "health_review", route: "/dashboard", read: false,
        senderId: uid, createdAt: FieldValue.serverTimestamp(),
      });
    }

    const coachUid = user.assignedCoachUid || null;
    const prefs = prefsSnap.data() || {};
    const target = prefs.source === "coach" && coachUid ? "coach" : "self";

    // Strain first (it protects), then plateaus with the most sets.
    const candidates = Object.entries(statuses)
      .filter(([, st]) => st.action)
      .sort((a, b) => {
        const pa = a[1].action === "muscle_lighten" ? 0 : 1;
        const pb = b[1].action === "muscle_lighten" ? 0 : 1;
        return pa - pb || b[1].sets - a[1].sets;
      });
    if (candidates.length === 0) return null;

    const sugCol = userRef.collection("planSuggestions");
    const cooldownMs = 14 * 86400000;
    let written = 0;
    for (const [m, st] of candidates) {
      if (written >= 2) break;
      const ref = sugCol.doc(`muscle_${_exerciseSlug(m)}`);
      const prev = (await ref.get()).data();
      const decidedAt = prev?.decidedAt?.toDate?.()?.getTime?.() || 0;
      if (prev && prev.status !== "pending" && Date.now() - decidedAt < cooldownMs) continue;
      const sug = _muscleSuggestion(m, st);
      await ref.set({
        ...sug,
        exercise: m,
        muscle: m,
        current: null,
        routineId: null,
        routineName: "",
        target,
        status: "pending",
        reviewWeek: r0.weekStart || context.params.weekId,
        createdAt: FieldValue.serverTimestamp(),
        decidedAt: null,
        decidedBy: null,
      });
      written++;
    }
    if (written === 0) return null;

    const pendingCount = (await sugCol.where("status", "==", "pending").count().get()).data().count;
    await userRef.update({ pendingPlanSuggestions: pendingCount });

    const name = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";
    if (target === "coach") {
      await db.collection("users").doc(coachUid).collection("notifications").add({
        title: "💡 اقتراح من المراجعة الأسبوعية",
        body: `${name}: ${written} اقتراح على مستوى العضلة حسب مراجعته الأسبوعية. راجعها ووافق أو ارفض.`,
        type: "plan_suggestion", route: "/coach_dashboard",
        playerId: uid, read: false, senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    } else {
      await userRef.collection("notifications").add({
        title: "💡 من مراجعتك الأسبوعية",
        body: `عندك ${written} اقتراح لتعديل خطتك حسب أسبوعك. راجعها بصفحة التمرين.`,
        type: "plan_suggestion", route: "/dashboard", read: false,
        senderId: uid, createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── onHealthScreenChanged ───────────────────────────────────────────────────
//
// The health check before an automatic plan (health_screen_provider.dart): a
// "yes" stops the player's automatic plan until gym staff look at it. The
// coach used to find out only by opening the player — the player waited on
// someone who had not been told. Now:
//
//   • a NEW "yes" (one that wasn't a yes before — the form re-saves on every
//     tap once all five are answered, so only the change counts) → a
//     notification to the player's coach, or to the gym's owner/admins when
//     no coach is assigned. It lands in their notifications list and, through
//     onNotificationCreated → sendFcmToUser, rings on the phone with the app
//     closed (the high-importance channel).
//   • the coach clears it (healthClearance written) → the player is told their
//     automatic plan runs again.
// Injury ids (lib/.../models/injury_catalog.dart), plus the pain areas the
// first version of the question saved.
const _INJURY_AREA_AR = {
  shoulder_tendon: "التهاب أو ألم أوتار الكتف",
  shoulder_instability: "خلع أو رخاوة بالكتف",
  chest_strain: "شد بعضلة الصدر",
  neck_strain: "شد بالرقبة",
  elbow_tendon: "التهاب وتر الكوع",
  wrist: "التواء أو ألم بالرسغ",
  disc: "ديسك (انزلاق غضروفي)",
  lower_back_strain: "شد بأسفل الظهر",
  hip_groin: "شد بالورك أو الفخذ الداخلي",
  hamstring: "شد بالعضلة الخلفية للفخذ",
  knee_pain: "ألم الركبة أو وتر الرضفة",
  knee_ligament: "رباط صليبي أو غضروف الركبة",
  ankle: "التواء الكاحل",
  shoulder: "الكتف",
  elbow: "الكوع",
  lower_back: "أسفل الظهر",
  hip: "الورك",
  knee: "الركبة",
  other: "إصابة مش موجودة بالقائمة",
};

// injury_catalog.dart → kPainMovements, in the coach's words.
const _PAIN_MOVE_AR = {
  overhead: "رفع اليدين فوق الراس", press: "الدفع من الصدر", pull: "السحب",
  squat: "ثني الركبة", hinge: "الانحناء للأمام", trunk: "ثني الجذع",
  twist: "لفّ الجذع", grip: "القبض وثني الرسغ",
};
const _injuryText = (ids) => (ids || []).map((a) => _INJURY_AREA_AR[a] || a).join("، ");

// Who hears about a player's health: their coach, or the gym's owner and
// admins when no coach is assigned.
async function _healthReviewers(db, user) {
  const coachUid = user.assignedCoachUid || null;
  if (coachUid) return [{ uid: coachUid, route: "/coach_dashboard" }];
  if (!user.gymId) return [];
  const staff = await db.collection("users")
    .where("gymId", "==", user.gymId)
    .where("role", "in", ["owner", "admin"])
    .get();
  return staff.docs.map((d) => ({ uid: d.id, route: "/admin" }));
}

async function _tellHealthReviewers(db, user, playerUid, { title, body }) {
  const recipients = await _healthReviewers(db, user);
  if (!recipients.length) return 0;
  const batch = db.batch();
  for (const r of recipients) {
    batch.set(db.collection("users").doc(r.uid).collection("notifications").doc(), {
      title, body,
      type: "health_review",
      route: r.route,
      playerId: playerUid,
      read: false,
      senderId: playerUid,
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
  return recipients.length;
}

const _HEALTH_Q_AR = {
  heart: "القلب أو الضغط",
  symptoms: "ألم بالصدر أو دوخة",
  injury: "إصابة أو عملية",
  meds: "دوا دائم (قلب/ضغط/سكري)",
  other: "حالة صحية ثانية",
};

exports.onHealthScreenChanged = functions.firestore
  .document("users/{uid}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    const { uid } = context.params;
    const ms = (t) => (t && typeof t.toMillis === "function" ? t.toMillis() : 0);
    const yesSet = (hs) => {
      const a = (hs && hs.answers) || {};
      return Object.keys(a).filter((k) => a[k] === true);
    };
    const db = getFirestore();
    const name = [after.firstName, after.lastName].filter(Boolean).join(" ").trim() || "لاعب";

    // 1) Waiting for a review that wasn't before (a first "yes", or answers
    //    saved again after a clearance — which re-opens the hold, see
    //    HealthScreen.needsReview), or a new "yes" on top → whoever reviews.
    //    Re-saving the same answers while already waiting tells no one again.
    const needsReview = (d) => {
      const hs = d.healthScreen || {};
      if (hs.flagged !== true) return false;
      const cleared = ms((d.healthClearance || {}).at);
      return cleared === 0 || cleared < ms(hs.at);
    };
    const yesBefore = new Set(yesSet(before.healthScreen));
    const yesAfter = yesSet(after.healthScreen);
    const fresh = yesAfter.filter((k) => !yesBefore.has(k));
    // An injury in a known area does not stop the plan (the app trains
    // around it — HealthScreen.holds): the coach is told about a new injury
    // or a new area, without the "on hold" wording.
    const areasOf = (d) => {
      const hs = d.healthScreen || {};
      const a = hs.answers || {};
      return a.injury === true && Array.isArray(hs.injuryAreas) ? hs.injuryAreas : [];
    };
    const areasBefore = new Set(areasOf(before));
    const areasAfter = areasOf(after);
    const newAreas = areasAfter.filter((a) => !areasBefore.has(a));
    // 1c) «إصابة ثانية» with the movement that hurts: the plan runs without
    //     that movement (HealthScreen.lookWanted) and the coach is asked to
    //     review it at the same time — not "on hold".
    const needsLook = (d) => {
      const hs = d.healthScreen || {};
      if (hs.reviewWanted !== true) return false;
      const cleared = ms((d.healthClearance || {}).at);
      return cleared === 0 || cleared < ms(hs.at);
    };
    const holdNews = needsReview(after) && (!needsReview(before) || fresh.length > 0);
    const lookNews = !holdNews && needsLook(after) && !needsLook(before);
    const injuryNews = !holdNews && !lookNews && newAreas.length > 0 && !needsReview(after);
    if (holdNews || injuryNews || lookNews) {
      const labels = yesAfter.map((k) => _HEALTH_Q_AR[k] || k).join("، ");
      const areaText = _injuryText(areasAfter);
      const moves = ((after.healthScreen || {}).painMovements || [])
        .map((m) => _PAIN_MOVE_AR[m] || m).join("، ");
      const told = await _tellHealthReviewers(db, after, uid, {
        title: holdNews
          ? "🩺 فحص صحي بحاجة لمراجعتك"
          : lookNews ? "🩹 إصابة بحاجة لمراجعتك" : "🩹 لاعب عنده إصابة",
        body: holdNews
          ? `${name} جاوب «نعم» بالفحص الصحي: ${labels}${areaText ? ` (${areaText})` : ""}. خطته مسودة لحد ما تراجع أجوبته وتعتمدها.`
          : lookNews
            ? [
              ((after.healthScreen || {}).answers || {}).meds === true
                ? `${name} بياخد دوا دائم (قلب أو ضغط أو سكري). خطته التلقائية شغّالة — اسأله عنه وعدّل إذا لزم.`
                : null,
              moves
                ? `${name} عنده إصابة مش من القائمة، وحكى إنه بتوجعه: ${moves}. خطته التلقائية كمّلت بدون هالحركات. راجع معه وتأكد إنها مناسبة.`
                : null,
            ].filter(Boolean).join(" ")
            : `${name} عنده إصابة: ${areaText}. خطته التلقائية صارت تمشي حواليها: شالت التمارين اللي بتضغط عليها، وخفّفت العضلات اللي حواليها، وزادت تمرين تأهيل. إذا على خطتك، عدّل تمارينه وراجع معه.`,
      });
      if (told) {
        console.log(`[health] uid=${uid} ${holdNews ? "hold" : lookNews ? "look" : "injury"} (${yesAfter.join(",")}${areasAfter.length ? ` @ ${areasAfter.join(",")}` : ""}) → ${told} reviewer(s)`);
      } else {
        console.warn(`[health] uid=${uid} flagged but no coach or gym staff to tell`);
      }
    }

    // 1b) The player said an injury has healed (healthScreen.healed, see
    //     HealthScreenRepository.saveAnswers) → the coach, so they know its
    //     movements are back — at 70 % for two weeks.
    const healedOf = (d) => ((d.healthScreen || {}).healed) || {};
    const healedAt = ms(healedOf(after).at);
    if (healedAt > 0 && healedAt !== ms(healedOf(before).at)) {
      const ids = Array.isArray(healedOf(after).injuries) ? healedOf(after).injuries : [];
      if (ids.length) {
        await _tellHealthReviewers(db, after, uid, {
          title: "✅ لاعب طابت إصابته",
          body: `${name} حكى إنه طاب من: ${_injuryText(ids)}. التمارين رجعت لخطته التلقائية بالتدريج (70% من آخر وزن لأسبوعين).`,
        });
      }
    }

    // 2) Cleared by the coach → the player.
    const clearedAt = ms((after.healthClearance || {}).at);
    if (clearedAt > 0 && clearedAt !== ms((before.healthClearance || {}).at)) {
      const by = (after.healthClearance || {}).byName || "مدربك";
      await db.collection("users").doc(uid).collection("notifications").add({
        title: "✅ تمت مراجعة فحصك الصحي",
        body: `${by} راجع أجوبتك — خطتك التلقائية رجعت تشتغل. تمرين موفّق!`,
        type: "health_cleared",
        route: "/dashboard",
        read: false,
        senderId: (after.healthClearance || {}).byUid || "",
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    return null;
  });

// ─── onTrainingSetupChanged ──────────────────────────────────────────────────
//
// The player's own plan over the months (training_conditions.dart): their
// coach hears when the level changes (up after a level-up offer, down for a
// while after a long break or a plan that was too much, back up again) and
// when they mark themselves sick. Only the assigned coach — the gym's
// owner/admins are not told about every player's level.
const _LEVEL_AR = { beginner: "مبتدئ", intermediate: "متوسط", advanced: "متقدم" };

exports.onTrainingSetupChanged = functions.firestore
  .document("users/{uid}/appData/split_setup")
  .onUpdate(async (change, context) => {
    const b = (change.before.data() || {}).setupData || {};
    const a = (change.after.data() || {}).setupData || {};
    const levelFrom = String(b.experienceLevel || "").toLowerCase();
    const levelTo = String(a.experienceLevel || "").toLowerCase();
    const levelChanged = levelFrom && levelTo && levelFrom !== levelTo;
    const sickBefore = typeof b.sickUntil === "string" ? b.sickUntil : "";
    const sickAfter = typeof a.sickUntil === "string" ? a.sickUntil : "";
    const sickNew = sickAfter && sickAfter !== sickBefore &&
      Date.parse(sickAfter) + 86400000 > Date.now() &&
      (!sickBefore || Date.parse(sickAfter) > Date.parse(sickBefore));
    if (!levelChanged && !sickNew) return null;

    const { uid } = context.params;
    const db = getFirestore();
    const user = (await db.collection("users").doc(uid).get()).data() || {};
    const coachUid = user.assignedCoachUid || null;
    if (!coachUid) return null;
    const name = [user.firstName, user.lastName].filter(Boolean).join(" ").trim() || "لاعب";
    const notes = [];
    if (levelChanged) {
      const order = ["beginner", "intermediate", "advanced"];
      const up = order.indexOf(levelTo) > order.indexOf(levelFrom);
      const temp = !up && typeof a.levelBefore === "string" && a.levelBefore;
      notes.push({
        title: up ? "📈 لاعب طلع مستوى" : "📉 لاعب نزل مستوى",
        body: up
          ? `${name} صار ${_LEVEL_AR[levelTo] || levelTo} بخطته التلقائية (كان ${_LEVEL_AR[levelFrom] || levelFrom}). بلّشت دورة جديدة.`
          : `${name} نزل لمستوى ${_LEVEL_AR[levelTo] || levelTo}${temp ? " مؤقتاً لدورة" : ""} (كان ${_LEVEL_AR[levelFrom] || levelFrom})${temp ? " — بعد غياب طويل أو خطة تقيلة عليه" : ""}. احكي معه إذا لزم.`,
      });
    }
    if (sickNew) {
      const d = new Date(Date.parse(sickAfter));
      notes.push({
        title: "🤒 لاعب مريض",
        body: `${name} علّم حاله مريض لحد ${d.getUTCDate()}/${d.getUTCMonth() + 1}. خطته التلقائية موقّفة، وبعدها بترجع أخف أسبوع.`,
      });
    }
    const batch = db.batch();
    for (const n of notes) {
      batch.set(db.collection("users").doc(coachUid).collection("notifications").doc(), {
        ...n,
        type: "training_update",
        route: "/coach_dashboard",
        playerId: uid,
        read: false,
        senderId: uid,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    return null;
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _parseRepRange,
    _round25,
    _exerciseSlug,
    _appearance,
    _fmtKg,
    _suggestFor,
    MUSCLE_AREA,
    MUSCLE_AR,
    _weeklySetRange,
    _reviewKeptWell,
    _muscleStatuses,
    _muscleSuggestion,
    _INJURY_AREA_AR,
    _PAIN_MOVE_AR,
    _injuryText,
    _healthReviewers,
    _tellHealthReviewers,
    _HEALTH_Q_AR,
    _LEVEL_AR,
  },
});
