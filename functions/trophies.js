// Cloud Functions: trophies. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  _ammanNow,
  _dayKeyDaysAgo,
  _isSuperAdminRole,
  _sessionDate,
  _trophyDay,
  sendFcmToUser,
} = require("./shared");


// ─── Trophies (الكؤوس) ─────────────────────────────────────────────────────────
//
// Every trophy is awarded HERE, on the server. They used to be written by the
// phone (TrophyService.awardTrophiesOnce), and that made them worth nothing:
//
//   • a finished workout paid up to 35 with no daily limit — tick a few sets,
//     tap Finish, repeat every 30 seconds;
//   • the FIRST time any exercise was logged counted as a personal record
//     (+25 each), so one opening session of 8 exercises paid +200, and a
//     typed "500 kg" counted too;
//   • 7/14/30 days in a row paid 50/100/200 — rewarding training with no rest
//     day — and "a day" was a UTC day, not a day in Jordan;
//   • "Finish day" in nutrition paid 10 with nothing eaten, once per plan.
//
// The rules now (TROPHY below), for a committed player ≈ 80–110 a week:
// bronze in one–two weeks, silver in about a month, gold in two, diamond in
// four to five. superAdminRecomputeTrophies replays every player's history
// with exactly these rules, through the same functions.
const TROPHY = {
  workoutBase: 10,          // one counted workout a day…
  workoutFullBonus: 5,      // …+5 when ≥ 90 % of its planned sets were done
  workoutFullShare: 0.9,
  workoutMinMinutes: 15,    // shorter than this, or fewer sets, isn't a workout
  workoutMinSets: 6,
  prPoints: 5,              // beating an EXISTING record…
  prMaxPerSession: 2,       // …at most two per workout
  prMaxJump: 0.25,          // more than +25 % in one go is a typo, not a record
  prMaxKg: 400,             // above any real gym lift
  weekWorkouts: 3,          // the 3rd counted workout of a week (Sat → Fri)…
  weekBonus: 10,            // …pays a one-off +10
  nutritionPoints: 5,       // a finished nutrition day…
  nutritionMinShare: 0.5,   // …where at least half the plan's calories were eaten
};

function getTrophyLevel(trophies) {
  if (trophies >= 1500) return 'diamond';
  if (trophies >= 700)  return 'gold';
  if (trophies >= 300)  return 'silver';
  if (trophies >= 100)  return 'bronze';
  return 'none';
}

const _levelNames = {
  bronze:  'البرونز 🥉',
  silver:  'الفضة 🥈',
  gold:    'الذهب 🥇',
  diamond: 'الألماس 💎',
};

/// Scores ONE workout session against the player's running state.
///
/// [state] = { records, trophyDay, trophyWeek, trophyWeekWorkouts } — what is
/// stored on the user doc (live) or carried through a replay (recompute).
/// Returns the points, the PRs that paid, and the next state. Pure: the live
/// trigger and the recompute call this same function, so they can't disagree.
function _scoreWorkout(session, state, when) {
  const { day, week } = _trophyDay(when);
  const records = { ...(state.records || {}) };
  const done = Number(session.completedSets) || 0;
  const total = Number(session.totalSets) || 0;
  const minutes = Number(session.durationMinutes) || 0;

  // Records are kept for every session, counted or not — they are the
  // player's history, not a reward. Only the PAYING part is limited.
  const prs = [];
  for (const ex of (session.exercisesLog || [])) {
    if (!ex || !ex.name) continue;
    let maxKg = 0;
    for (const s of (ex.sets || [])) {
      if (s && !s.skipped) {
        const kg = parseFloat(s.kg) || 0;
        if (kg > maxKg && kg <= TROPHY.prMaxKg) maxKg = kg;
      }
    }
    if (maxKg <= 0) continue;
    const prev = Number(records[ex.name]) || 0;
    if (maxKg <= prev) continue;
    records[ex.name] = maxKg;
    // The first weight ever logged is a starting point, not a record; and a
    // jump of more than a quarter is not a real one-session improvement.
    if (prev > 0 && maxKg <= prev * (1 + TROPHY.prMaxJump)) {
      prs.push({ name: ex.name, kg: maxKg, prev });
    }
  }

  const next = {
    records,
    trophyDay: state.trophyDay || null,
    trophyWeek: state.trophyWeek || null,
    trophyWeekWorkouts: Number(state.trophyWeekWorkouts) || 0,
  };

  const qualifies = minutes >= TROPHY.workoutMinMinutes &&
    done >= TROPHY.workoutMinSets;
  const firstToday = next.trophyDay !== day;
  if (!qualifies || !firstToday) {
    return { points: 0, base: 0, prs: [], paidPrs: [], weekBonus: 0, day, next };
  }

  let base = TROPHY.workoutBase;
  if (total > 0 && done / total >= TROPHY.workoutFullShare) {
    base += TROPHY.workoutFullBonus;
  }
  const paidPrs = prs
    .sort((a, b) => (b.kg - b.prev) - (a.kg - a.prev))
    .slice(0, TROPHY.prMaxPerSession);
  const prPoints = paidPrs.length * TROPHY.prPoints;

  if (next.trophyWeek !== week) {
    next.trophyWeek = week;
    next.trophyWeekWorkouts = 0;
  }
  next.trophyWeekWorkouts += 1;
  const weekBonus =
    next.trophyWeekWorkouts === TROPHY.weekWorkouts ? TROPHY.weekBonus : 0;
  next.trophyDay = day;

  return {
    points: base + prPoints + weekBonus,
    base, prs, paidPrs, weekBonus, day, next,
  };
}

/// Calories eaten that day: the stored figure, else from the macros.
function _nutritionPoints(doc) {
  const target = Number(doc.totalCaloriesTarget) || 0;
  if (target <= 0) return 0;
  let eaten = Number(doc.caloriesCurrent);
  if (!Number.isFinite(eaten) || eaten <= 0) {
    eaten = 4 * (Number(doc.proteinCurrent) || 0) +
      4 * (Number(doc.carbsCurrent) || 0) +
      9 * (Number(doc.fatCurrent) || 0);
  }
  return eaten >= target * TROPHY.nutritionMinShare ? TROPHY.nutritionPoints : 0;
}

/// Adds [amount] to a player's trophies in a transaction, once per [awardId]
/// (the award doc is the receipt — the app watches it to play the animation).
/// [extra] goes onto the user doc in the same write.
async function _grantTrophies(uid, awardId, amount, details, extra = {}) {
  const db = getFirestore();
  const userRef = db.collection("users").doc(uid);
  const awardRef = userRef.collection("trophyAwards").doc(awardId);
  return db.runTransaction(async (tx) => {
    const [u, a] = await Promise.all([tx.get(userRef), tx.get(awardRef)]);
    if (!u.exists || a.exists) return null;
    const before = Number(u.data().trophies) || 0;
    const after = before + amount;
    tx.set(awardRef, {
      id: awardId,
      amount,
      ...details,
      createdAt: FieldValue.serverTimestamp(),
    });
    const fields = { ...extra, trophyLevel: getTrophyLevel(after) };
    if (amount > 0) {
      fields.trophies = FieldValue.increment(amount);
      fields.cups = FieldValue.increment(amount);
    }
    tx.update(userRef, fields);
    return { before, after };
  });
}

async function _notifyLevelUp(uid, before, after) {
  const oldLevel = getTrophyLevel(before);
  const newLevel = getTrophyLevel(after);
  if (newLevel === oldLevel || newLevel === 'none') return;
  const levelName = _levelNames[newLevel] || newLevel;
  // Pushed by onNotificationCreated when this doc is written.
  await getFirestore().collection("users").doc(uid).collection("notifications").add({
    type:      "level_up",
    title:     `🏆 ترقية في الرانك!`,
    body:      `وصلت لمستوى ${levelName} — تحقق من الرانك في صفحة المجتمع!`,
    route:     "/community",
    read:      false,
    senderId:  uid,
    createdAt: FieldValue.serverTimestamp(),
  });
}

// ─── onWorkoutSessionCreated ──────────────────────────────────────────────────
// Fires when the app saves a finished session to
// users/{uid}/workoutHistory/{sessionId}: personal records, the (display-only)
// daily streak, the session count, and the session's trophies — see TROPHY.
exports.onWorkoutSessionCreated = functions.firestore
  .document("users/{uid}/workoutHistory/{sessionId}")
  .onCreate(async (snap, context) => {
    const { uid, sessionId } = context.params;
    const session = snap.data();

    // Player just pressed Finish without doing anything.
    if ((Number(session.completedSets) || 0) === 0) return null;

    const db = getFirestore();
    const userRef = db.collection("users").doc(uid);
    const userSnap = await userRef.get();
    if (!userSnap.exists) return null;
    const userData = userSnap.data();

    const when = _sessionDate(session);
    const result = _scoreWorkout(session, {
      records: userData.personalRecords || {},
      trophyDay: userData.trophyDay,
      trophyWeek: userData.trophyWeek,
      trophyWeekWorkouts: userData.trophyWeekWorkouts,
    }, when);

    // ── Streak — shown on the profile, no longer paid. Days in Jordan time.
    const today = result.day;
    const lastWorkoutDate = userData.lastWorkoutDate || null;
    let currentStreak = Number(userData.currentStreak) || 0;
    let longestStreak = Number(userData.longestStreak) || 0;
    const prevStreak = currentStreak;
    if (lastWorkoutDate === null) {
      currentStreak = 1;
    } else if (lastWorkoutDate !== today) {
      currentStreak = _dayKeyDaysAgo(today, 1) === lastWorkoutDate
        ? currentStreak + 1
        : 1;
    }
    if (currentStreak > longestStreak) longestStreak = currentStreak;

    const updates = {
      personalRecords: result.next.records,
      currentStreak,
      longestStreak,
      lastWorkoutDate: today,
      totalSessionsCompleted: FieldValue.increment(1),
    };
    if (result.paidPrs.length > 0) {
      updates.strengthPoints =
        FieldValue.increment(result.paidPrs.length * TROPHY.prPoints);
    }

    // Did an inactivity nudge bring them back? A session within 7 days of
    // the nudge counts as a return; later than that, the nudge simply lapses.
    // Either way the pending marker is cleared, so one nudge is scored once.
    const pendingNudge = userData.pendingInactivityNudgeId || null;
    if (pendingNudge) {
      const sentAt = userData.lastInactivityNudgeAt?.toDate?.() || null;
      const withinWindow =
        sentAt && Date.now() - sentAt.getTime() <= 7 * 24 * 60 * 60 * 1000;
      if (withinWindow) {
        await db.collection("inactivityNudges").doc(pendingNudge).set({
          returnedAt: FieldValue.serverTimestamp(),
          daysToReturn: Math.max(
            0,
            Math.round((Date.now() - sentAt.getTime()) / 86400000),
          ),
        }, { merge: true }).catch(() => {});
      }
      updates.pendingInactivityNudgeId = FieldValue.delete();
    }
    await userRef.update(updates);

    // The trophies, once per session, with the day/week state they move.
    // Always written (0 included): the award doc is how the app knows the
    // server has decided, and what to show.
    const granted = await _grantTrophies(uid, `w_${sessionId}`, result.points, {
      kind: "workout",
      base: result.base,
      prs: result.paidPrs.map((p) => p.name),
      weekBonus: result.weekBonus,
      day: result.day,
    }, {
      trophyDay: result.next.trophyDay,
      trophyWeek: result.next.trophyWeek,
      trophyWeekWorkouts: result.next.trophyWeekWorkouts,
    });

    // ── PR push — only for records that counted.
    if (result.paidPrs.length > 0) {
      const pr = result.paidPrs[0];
      await sendFcmToUser(uid, "🏋️ رقم شخصي جديد!",
        `${pr.name}: ${pr.kg} كيلو — أنت تقوى كل يوم 💪`,
        { type: "pr_achievement", route: "/dashboard" });
    }

    // ── Streak milestone push (motivation only).
    const streakMilestones = { 7: "🔥 أسبوع كامل!", 14: "🔥🔥 أسبوعان!", 30: "🔥🔥🔥 شهر كامل!" };
    if (streakMilestones[currentStreak] && currentStreak !== prevStreak) {
      await sendFcmToUser(uid,
        streakMilestones[currentStreak],
        `${currentStreak} يوم متتالي بدون انقطاع — استمر أنت على الطريق الصح!`,
        { type: "streak_milestone", route: "/dashboard" }
      );
    }

    if (granted && result.points > 0) {
      await _notifyLevelUp(uid, granted.before, granted.after);
    }
    return null;
  });

// ─── onNutritionDayFinished ───────────────────────────────────────────────────
// "Finish day" in the meal plan stamps finishedAt on
// users/{uid}/daily_nutrition/{date}. +5 trophies, once per date, when at
// least half the plan's calories were eaten — and only for today or
// yesterday, so a back-dated day can't be minted for points.
exports.onNutritionDayFinished = functions.firestore
  .document("users/{uid}/daily_nutrition/{date}")
  .onWrite(async (change, context) => {
    const { uid, date } = context.params;
    const after = change.after.exists ? change.after.data() : null;
    if (!after || !after.finishedAt) return null;
    const before = change.before.exists ? change.before.data() : {};
    if (before.finishedAt) return null; // already handled

    const today = _ammanNow().dateKey;
    if (date !== today && date !== _dayKeyDaysAgo(today, 1)) return null;

    const points = _nutritionPoints(after);
    const granted = await _grantTrophies(uid, `n_${date}`, points, {
      kind: "nutrition",
      day: date,
    });
    if (granted && points > 0) {
      await _notifyLevelUp(uid, granted.before, granted.after);
    }
    return null;
  });

// ─── superAdminRecomputeTrophies ──────────────────────────────────────────────
// Rebuilds every player's trophies from their own history with TODAY's rules
// (the same _scoreWorkout/_nutritionPoints the live triggers use), replacing
// the balances the old phone-side rules inflated.
//
//   data.dryRun (default true) — compute and report, write nothing.
//   data.gymId  (optional)     — one gym only.
//
// Personal records on the profile are left as they are; only trophies, cups,
// level, strength points and the day/week counters are rewritten.
exports.superAdminRecomputeTrophies = functions
  .runWith({ timeoutSeconds: 540, memory: "1GB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerIsSa = _isSuperAdminRole(callerSnap.exists ? callerSnap.data().role : "") ||
      (context.auth.token && context.auth.token.superAdmin === true);
    if (!callerIsSa) {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const dryRun = !(data && data.dryRun === false);
    const gymId = String((data && data.gymId) || "").trim();

    let q = db.collection("users").where("role", "==", "player");
    if (gymId) q = q.where("gymId", "==", gymId);
    const players = await q.get();

    let beforeSum = 0;
    let afterSum = 0;
    const changes = [];
    let writer = dryRun ? null : db.batch();
    let pending = 0;

    for (const p of players.docs) {
      const u = p.data();
      const [hist, nut] = await Promise.all([
        p.ref.collection("workoutHistory").get(),
        p.ref.collection("daily_nutrition").get(),
      ]);

      const sessions = hist.docs
        .map((d) => d.data())
        .filter((s) => (Number(s.completedSets) || 0) > 0)
        .map((s) => ({ s, when: _sessionDate(s) }))
        .sort((a, b) => a.when - b.when);

      let state = { records: {}, trophyDay: null, trophyWeek: null, trophyWeekWorkouts: 0 };
      let workoutPoints = 0;
      let strength = 0;
      for (const { s, when } of sessions) {
        const r = _scoreWorkout(s, state, when);
        workoutPoints += r.points;
        strength += r.paidPrs.length * TROPHY.prPoints;
        state = r.next;
      }
      // Older days have no finishedAt (it is new); what was eaten decides.
      let nutritionPoints = 0;
      for (const d of nut.docs) nutritionPoints += _nutritionPoints(d.data());

      const total = workoutPoints + nutritionPoints;
      const before = Number(u.trophies ?? u.cups ?? 0) || 0;
      beforeSum += before;
      afterSum += total;
      if (before !== total) {
        changes.push({
          uid: p.id,
          name: [u.firstName, u.lastName].filter(Boolean).join(" ").trim() || u.email || p.id,
          before,
          after: total,
        });
      }

      if (writer) {
        writer.update(p.ref, {
          trophies: total,
          cups: total,
          trophyLevel: getTrophyLevel(total),
          strengthPoints: strength,
          trophyDay: state.trophyDay,
          trophyWeek: state.trophyWeek,
          trophyWeekWorkouts: state.trophyWeekWorkouts,
          trophiesRecomputedAt: FieldValue.serverTimestamp(),
        });
        pending++;
        if (pending >= 400) {
          await writer.commit();
          writer = db.batch();
          pending = 0;
        }
      }
    }
    if (writer && pending > 0) await writer.commit();

    changes.sort((a, b) => Math.abs(b.before - b.after) - Math.abs(a.before - a.after));
    return {
      dryRun,
      players: players.size,
      changed: changes.length,
      beforeTotal: beforeSum,
      afterTotal: afterSum,
      top: changes.slice(0, 15),
    };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    TROPHY,
    getTrophyLevel,
    _levelNames,
    _scoreWorkout,
    _nutritionPoints,
    _grantTrophies,
    _notifyLevelUp,
  },
});
