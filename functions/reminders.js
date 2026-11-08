// Cloud Functions: reminders. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const admin = require("firebase-admin");
const {
  _dayKey,
  _daysBetweenKeys,
  _isSuperAdminRole,
} = require("./shared");


// ─── sendSubscriptionReminders ────────────────────────────────────────────────
// Scheduled daily at 08:00 Asia/Amman. Sends expiry warnings at 3d / 2d / 1d /
// 0d before subscriptionEnd, plus a payment-due reminder when a balance is
// outstanding. Also ported over from the orphaned functions/src/index.ts —
// this scheduled job was never actually running in production before now.
function _buildExpiryMessage(daysLeft, name) {
  switch (daysLeft) {
    case 3:
      return {
        title: "⚠️ اشتراكك ينتهي بعد 3 أيام",
        body: `${name}، اشتراكك ينتهي بعد 3 أيام. تواصل مع المدرب لتجديده قبل فوات الأوان.`,
      };
    case 2:
      return {
        title: "⚠️ اشتراكك ينتهي بعد يومين",
        body: `${name}، تبقّى يومان فقط على انتهاء اشتراكك. جدّد الآن!`,
      };
    case 1:
      return {
        title: "🔔 اشتراكك ينتهي غداً!",
        body: `${name}، اشتراكك ينتهي غداً. تواصل مع المدرب فوراً لتجديده.`,
      };
    case 0:
      return {
        title: "❌ انتهى اشتراكك اليوم",
        body: `${name}، انتهى اشتراكك اليوم. تواصل مع المدرب لتجديده والاستمرار في تدريبك.`,
      };
    default:
      return { title: "تذكير الاشتراك", body: "" };
  }
}

/// The Saturday that starts this week, as a 'yyyy-MM-dd' key.
///
/// Mirrors weekStartSaturday() in week_pool_engine.dart. JS getDay() is
/// 0=Sun..6=Sat, so Saturday is 6 and the step back is (getDay() + 1) % 7:
/// Sat->0, Sun->1, Mon->2 ... Fri->6.
function _weekStartKey(d) {
  const start = new Date(d);
  start.setDate(start.getDate() - ((d.getDay() + 1) % 7));
  return _dayKey(start);
}

// ─── sendDailyNudges ──────────────────────────────────────────────────────────
//
// Evening check-in: did the player train on a day they were meant to, and did
// they finish the meals they logged against?
//
// WHY 20:00 AND NOT THE 08:00 SLOT THE SUBSCRIPTION REMINDER USES
// ───────────────────────────────────────────────────────────────
// "You haven't trained today" at 8am is not a reminder, it is a statement about
// a day that has not happened. 20:00 is late enough for the absence to be real
// and early enough that the player can still do something about it.
//
// WHAT IT WILL NOT DO
// ───────────────────
//  • It never nudges once the week's workouts are all done, and never on a
//    day the player has already trained. There is no such thing as a "rest
//    day" to skip any more: the plan is a POOL of workouts for the week and
//    the player picks when to do them, so the only thing worth saying is how
//    many are left and how long is left to do them in.
//  • It never nudges a player who turned reminders off (`nudgesEnabled`).
//  • It writes at most one of each kind per player per day: the notification id
//    is derived from the date, so a retry or a double schedule overwrites
//    rather than duplicates.
exports.sendDailyNudges = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("0 20 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const todayKey = _dayKey(now);

    const snap = await db.collection("users").where("role", "==", "player").get();

    let batch = db.batch();
    let ops = 0;
    let trained = 0;
    let meals = 0;

    const flush = async () => {
      if (ops > 0) {
        await batch.commit();
        batch = db.batch();
        ops = 0;
      }
    };
    const enqueue = async (ref, data) => {
      batch.set(ref, data);
      ops++;
      if (ops >= 400) await flush();
    };

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true) continue;
      if (data.isActive === false) continue;
      // Default ON — absent means the player never touched the switch.
      if (data.nudgesEnabled === false) continue;

      const uid = doc.id;
      const name = [data.firstName, data.lastName].filter(Boolean).join(" ") || "";
      const notifCol = db.collection("users").doc(uid).collection("notifications");

      const appData = db.collection("users").doc(uid).collection("appData");
      const [setupSnap, sourceSnap, coachSnap] = await Promise.all([
        appData.doc("split_setup").get(),
        // 'plan_prefs', not 'plan_source' — the provider is named
        // planSourceProvider but the document it reads is plan_prefs. Getting
        // this wrong is silent: the read succeeds, returns nothing, and every
        // player looks like a self-plan follower.
        appData.doc("plan_prefs").get(),
        appData.doc("coach_plan").get(),
      ]);

      // ── How big is the week's pool? ──────────────────────────────────────
      const followsCoach = (sourceSnap.data()?.source || "self") === "coach";
      let poolSize;
      if (followsCoach) {
        poolSize = Object.keys(coachSnap.data()?.days || {}).length;
      } else {
        // daysPerWeek is what the player chose in setup; trainingDays is the
        // same count expressed as weekday names. Either gives the size, and
        // the names no longer mean anything.
        const setup = setupSnap.data() || {};
        poolSize =
          Number(setup.daysPerWeek) ||
          (setup.trainingDays || []).length ||
          0;
      }

      // ── Workout nudge ────────────────────────────────────────────────────
      // Not on a day the player already had the inactivity nudge (18:00):
      // two "go train" messages two hours apart is nagging, not help.
      const inactivityToday = data.lastInactivityNudgeDay === todayKey;
      if (poolSize > 0 && !inactivityToday) {
        // This week's sessions, Saturday onwards. Capped at 7 because one
        // workout a day means a week cannot hold more, so a long history
        // still costs at most seven reads.
        const weekStart = _weekStartKey(now);
        const weekSessions = await db
          .collection("users")
          .doc(uid)
          .collection("workoutHistory")
          .where("timestampIso", ">=", weekStart)
          .orderBy("timestampIso", "desc")
          .limit(7)
          .get();

        const doneDays = new Set();
        let trainedToday = false;
        for (const d of weekSessions.docs) {
          const iso = d.data()?.timestampIso || "";
          if (!iso) continue;
          const key = iso.slice(0, 10);
          doneDays.add(key);
          if (key === todayKey) trainedToday = true;
        }

        const left = Math.max(0, poolSize - doneDays.size);

        // Days remaining to use, today included. Friday is index 6, so on a
        // Wednesday (index 4) there are three left: Wed, Thu, Fri.
        const daysLeft = 7 - ((now.getDay() + 1) % 7);

        // Nothing to say when the week is finished, or when today already
        // has its session. Silence is the correct message in both cases.
        if (left > 0 && !trainedToday) {
          trained++;
          const urgent = left >= daysLeft;
          await enqueue(notifCol.doc(`nudge_workout_${todayKey}`), {
            title: urgent ? "⏳ باقي وقت قليل" : "💪 تمرينك لسّا مستنّيك",
            body: urgent
              ? `باقي عندك ${left} تمارين و${daysLeft} أيام. لو ما بلّشت اليوم رح يفوتك.`
              : name
                ? `${name}، باقي عندك ${left} تمارين هالأسبوع و${daysLeft} أيام. اختار واحد وابدأ.`
                : `باقي عندك ${left} تمارين هالأسبوع و${daysLeft} أيام. اختار واحد وابدأ.`,
            type: "workout_nudge",
            route: "/dashboard",
            read: false,
            createdAt: FieldValue.serverTimestamp(),
          });
        }
      }

      // ── Meals nudge ──────────────────────────────────────────────────────
      //
      // Only for a player who HAS a plan for today. An empty tracking doc means
      // no meals were ever assigned, not that the player skipped them — and
      // "you didn't finish your 0 meals" is not a message worth sending.
      const trackingSnap = await db
        .collection("users")
        .doc(uid)
        .collection("daily_nutrition")
        .doc(todayKey)
        .get();

      const tracking = trackingSnap.data()?.coachMealTracking;
      if (Array.isArray(tracking) && tracking.length > 0) {
        const done = tracking.filter((m) => m && m.completed === true).length;
        const total = tracking.length;

        if (done < total) {
          meals++;
          const left = total - done;
          await enqueue(notifCol.doc(`nudge_meals_${todayKey}`), {
            title: "🍽️ باقي عندك وجبات",
            body:
              done === 0
                ? `ما سجّلت ولا وجبة اليوم من أصل ${total}. كمّل قبل ما ينتهي اليوم.`
                : `خلّصت ${done} من ${total}. باقي ${left} — كمّلهم.`,
            type: "meals_nudge",
            route: "/dashboard",
            read: false,
            createdAt: FieldValue.serverTimestamp(),
          });
        }
      }
    }

    await flush();
    console.log(
      `[sendDailyNudges] ${snap.size} players · workout=${trained} · meals=${meals} · day=${todayKey}`,
    );
  });

// ─── sendInactivityNudges ─────────────────────────────────────────────────────
//
// One personal message to a player who has stopped training, before the gap
// turns into a cancelled membership.
//
// WHO GETS IT
//  • a player, active, not frozen, not deleted, reminders not switched off;
//  • whose subscription has not already run out (renewal is its own flow);
//  • who has not trained for INACTIVITY_DAYS or more — counted from their last
//    logged session, or from the day they joined if they never trained;
//  • and who has not had one of these in the last 7 days.
//
// HOW IT IS MEASURED
// Every nudge is recorded in inactivityNudges/{id} (no gymId field on
// purpose: the gym-wide catch-all rule keys on gymId, so without it only the
// server and super admins can read these). onWorkoutSessionCreated stamps
// `returnedAt` if a session follows within 7 days, which is the one number
// this feature exists to move: did they come back?
const INACTIVITY_DAYS = 4;

function _inactivityMessage(days, firstName) {
  const hi = firstName ? `${firstName}، ` : "";
  if (days >= 14) {
    return {
      title: "👋 الرجعة أسهل مما بتتخيّل",
      body: `${hi}صار لك ${days} يوم بعيد. خطتك جاهزة — افتح وابدأ بتمرين خفيف اليوم.`,
    };
  }
  if (days >= 7) {
    return {
      title: "🔥 اشتقنالك بالنادي",
      body: `${hi}صار لك ${days} أيام بدون تمرين. 30 دقيقة اليوم بترجّعك عالخط.`,
    };
  }
  return {
    title: "💪 لا تخلّي الاستراحة تطوّل",
    body: `${hi}صار لك ${days} أيام بدون تمرين. تمرين واحد اليوم بيحافظ على تقدّمك.`,
  };
}

exports.sendInactivityNudges = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("0 18 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const todayKey = _dayKey(now);
    const weekMs = 7 * 24 * 60 * 60 * 1000;

    const snap = await db.collection("users").where("role", "==", "player").get();
    let sent = 0;

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true || data.isActive === false) continue;
      if (data.isFrozen === true) continue;
      if (data.nudgesEnabled === false) continue;

      const subEnd = data.subscriptionEnd?.toDate?.() || null;
      if (subEnd && subEnd < now) continue;

      const lastNudge = data.lastInactivityNudgeAt?.toDate?.() || null;
      if (lastNudge && now - lastNudge < weekMs) continue;

      // Last activity: the last logged session, or joining day if none.
      let fromKey = typeof data.lastWorkoutDate === "string" &&
        /^\d{4}-\d{2}-\d{2}$/.test(data.lastWorkoutDate)
        ? data.lastWorkoutDate
        : null;
      if (!fromKey) {
        const created = data.createdAt?.toDate?.() || null;
        if (!created) continue;
        fromKey = _dayKey(created);
      }
      const days = _daysBetweenKeys(fromKey, todayKey);
      if (days < INACTIVITY_DAYS) continue;

      const uid = doc.id;
      const msg = _inactivityMessage(days, (data.firstName || "").trim());
      const nudgeRef = db.collection("inactivityNudges").doc(`${uid}_${todayKey}`);

      const batch = db.batch();
      // The in-app notification — onNotificationCreated turns it into a push.
      batch.set(
        db.collection("users").doc(uid).collection("notifications")
          .doc(`inactivity_${todayKey}`),
        {
          title: msg.title,
          body: msg.body,
          type: "inactivity_nudge",
          route: "/dashboard",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        },
      );
      batch.set(nudgeRef, {
        uid,
        gymKey: data.gymId || null,
        coachUid: data.assignedCoachUid || null,
        daysInactive: days,
        sentAt: FieldValue.serverTimestamp(),
        returnedAt: null,
      });
      batch.update(doc.ref, {
        lastInactivityNudgeAt: FieldValue.serverTimestamp(),
        lastInactivityNudgeDay: todayKey,
        pendingInactivityNudgeId: nudgeRef.id,
      });
      await batch.commit();
      sent++;
    }

    console.log(`[sendInactivityNudges] ${snap.size} players · sent=${sent} · day=${todayKey}`);
  });

/// How many inactivity nudges went out in the last [days] days for a gym, and
/// how many of those players logged a session within 7 days of theirs.
///
/// For the gym's admin/owner/coach and super admins. Read on the server
/// because inactivityNudges is not readable by clients (see above).
exports.inactivityNudgeStats = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const db = getFirestore();
  const gymId = String((data && data.gymId) || "").trim();
  const days = Math.min(90, Math.max(7, Number(data && data.days) || 30));
  if (!gymId) {
    throw new functions.https.HttpsError("invalid-argument", "gymId required.");
  }

  const caller = (await db.collection("users").doc(context.auth.uid).get()).data() || {};
  const role = (caller.role || "").toLowerCase();
  const allowed = _isSuperAdminRole(caller.role) ||
    (["owner", "admin", "gym_admin", "coach"].includes(role) && caller.gymId === gymId);
  if (!allowed) {
    throw new functions.https.HttpsError("permission-denied", "Not your gym.");
  }

  const since = Date.now() - days * 86400000;
  // Only the 7-day window can be judged: a nudge sent yesterday has not had
  // its week yet, so it is counted as "waiting", not as a failure.
  const judgeBefore = Date.now() - 7 * 86400000;
  const snap = await db.collection("inactivityNudges").where("gymKey", "==", gymId).get();

  let sent = 0, returned = 0, judged = 0, returnedJudged = 0, waiting = 0;
  for (const d of snap.docs) {
    const n = d.data();
    const at = n.sentAt?.toDate?.()?.getTime?.() || 0;
    if (at < since) continue;
    sent++;
    const came = !!n.returnedAt;
    if (came) returned++;
    if (at <= judgeBefore) {
      judged++;
      if (came) returnedJudged++;
    } else if (!came) {
      waiting++;
    }
  }
  return {
    days,
    sent,
    returned,
    waiting,
    // The rate over nudges that have had their full week.
    returnRate: judged > 0 ? returnedJudged / judged : null,
  };
});

exports.sendSubscriptionReminders = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .pubsub.schedule("0 8 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = new Date();
    const today = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));

    const snap = await db.collection("users").where("role", "==", "player").get();

    const REMINDER_DAYS = [3, 2, 1, 0];
    // Days AFTER expiry on which an unpaid balance is chased again.
    const OVERDUE_DAYS = [1, 3, 7, 14, 30];
    // And BEFORE expiry, an unpaid balance is raised weekly — but only
    // inside the last four weeks. A debt with three months left on the
    // subscription is not yet a collection problem, and treating it as one
    // is how an app gets muted before it has anything urgent to say.
    const DUE_WEEKLY_MAX_DAYS = 28;
    const MS_PER_DAY = 24 * 60 * 60 * 1000;

    const BATCH_LIMIT = 400;
    let batch = db.batch();
    let opCount = 0;

    const flush = async () => {
      if (opCount > 0) {
        await batch.commit();
        batch = db.batch();
        opCount = 0;
      }
    };

    const enqueue = async (ref, data) => {
      batch.set(ref, data);
      opCount++;
      if (opCount >= BATCH_LIMIT) await flush();
    };

    for (const doc of snap.docs) {
      const data = doc.data();
      if (data.isDeleted === true) continue;
      // A trial's end is not a club subscription to renew or pay for:
      // trialMaintenance sends its own reminder.
      if (data.accountType === "trial") continue;

      const subEndTs = data.subscriptionEnd;
      if (!subEndTs || typeof subEndTs.toDate !== "function") continue;

      const subEnd = subEndTs.toDate();
      const subEndDay = new Date(Date.UTC(subEnd.getUTCFullYear(), subEnd.getUTCMonth(), subEnd.getUTCDate()));
      const daysLeft = Math.round((subEndDay.getTime() - today.getTime()) / MS_PER_DAY);

      // OVERDUE_DAYS is why this is not a single `continue` any more.
      //
      // daysLeft goes negative the day after a subscription ends, matched
      // nothing in REMINDER_DAYS, and hit `continue` — so a member went
      // completely silent at the exact moment collection starts. The four
      // reminders all landed BEFORE the money was late and none after.
      //
      // Now: the expiry notice still fires only on 3/2/1/0, but an unpaid
      // balance keeps nudging afterwards on a decreasing cadence — day 1, 3,
      // 7, 14, 30 past expiry. Not daily. A daily demand for money is how an
      // app gets muted, and a muted app collects nothing.
      const overdue = -daysLeft;
      const amountRemaining = Number(data.amountRemaining || 0);
      const owes = amountRemaining > 0;

      const isReminderDay = REMINDER_DAYS.includes(daysLeft);
      // `owes` is part of the condition, not just of what gets written.
      // Without it the guard admitted a fully-paid member on every overdue
      // day, walked the whole body, and enqueued nothing — five pointless
      // passes per member per cycle, and a guard whose name no longer
      // described what it let through.
      const isOverdueDay =
        owes && overdue > 0 && OVERDUE_DAYS.includes(overdue);
      // The weekly pre-expiry nudge. Without this arm the outer guard still
      // blocked every unpaid member who was not inside the four-day
      // countdown — which was the whole point of decoupling the two, and a
      // simulation caught that the first attempt had not actually done it.
      const isWeeklyDueDay =
        owes &&
        daysLeft > 3 &&
        daysLeft <= DUE_WEEKLY_MAX_DAYS &&
        daysLeft % 7 === 0;

      if (!isReminderDay && !isOverdueDay && !isWeeklyDueDay) continue;

      const uid = doc.id;
      const endDateStr = subEnd.toISOString().split("T")[0];
      const notifCol = db.collection("users").doc(uid).collection("notifications");

      const firstName = data.firstName || "";
      const lastName = data.lastName || "";
      const name = [firstName, lastName].filter(Boolean).join(" ") || "عزيزي اللاعب";

      // The expiry notice belongs to the countdown only. Sending "your
      // subscription ends in 3 days" to someone 14 days past the end would
      // be worse than silence.
      if (isReminderDay) {
        const { title: exTitle, body: exBody } = _buildExpiryMessage(daysLeft, name);

        await enqueue(notifCol.doc(`expiry_${daysLeft}d_${endDateStr}`), {
          title: exTitle,
          body: exBody,
          type: "subscription_reminder",
          route: "/dashboard",
          createdAt: FieldValue.serverTimestamp(),
        });
      }

      // The payment reminder used to be nested inside the expiry window, so a
      // member owing 150 JD with a month left on their subscription was told
      // nothing at all — the reminder only existed on four days of the month.
      // A debt does not wait for a renewal date, so neither does this.
      if (owes) {
        // Keyed on the day offset so each nudge is its own document. The ID
        // is deterministic, and onNotificationCreated fires on CREATE only —
        // so a second run on the same day overwrites and pushes nothing.
        const slot = isOverdueDay ? `over${overdue}d` : `${daysLeft}d`;
        // `slot` is unique per day-offset either way, so the weekly arm and
        // the countdown arm can never collide on the same document.
        const late = overdue > 0;
        await enqueue(notifCol.doc(`payment_reminder_${slot}_${endDateStr}`), {
          title: late ? "⏰ مبلغ متأخّر" : "💰 تذكير بالمدفوعات",
          body: late
            ? `${name}، مضى ${overdue} يوم على انتهاء اشتراكك وباقي عليك ${amountRemaining} JD. تواصل مع المدرب لتجديد اشتراكك.`
            : `${name}، لديك مبلغ ${amountRemaining} JD غير مدفوع. يرجى التواصل مع المدرب لإتمام الدفع.`,
          type: "payment_reminder",
          route: "/dashboard",
          createdAt: FieldValue.serverTimestamp(),
        });
      }
    }

    await flush();
    console.log(`[sendSubscriptionReminders] processed ${snap.size} players, today=${today.toISOString()}`);
  });

// ─── subscriptionMaintenance ──────────────────────────────────────────────────
// Daily, just after midnight Asia/Amman. Two clean-ups that the app and the
// security rules already allow for, made permanent in the data:
//
//  1. A freeze whose frozenAt + freezeDays has passed is lifted — isFrozen
//     false and the freeze fields cleared, on the user AND the gym's member
//     mirror — and the player is told their subscription is running again.
//     (The app and the rules already stop treating it as frozen at that
//     moment; this clears the flag so every list shows the truth too.)
//
//  2. A subscriptionEnd stored as a date STRING ("2026-09-21") — which the
//     rules cannot compare to a time, so it never expired — becomes a
//     Timestamp at the last second of that day in Amman, the same way the
//     app now saves every end date.
function _endOfAmmanDay(value) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(String(value || "").trim());
  if (!m) return null;
  // Jordan is on UTC+3 all year round.
  const d = new Date(`${m[1]}-${m[2]}-${m[3]}T23:59:59+03:00`);
  return isNaN(d.getTime()) ? null : admin.firestore.Timestamp.fromDate(d);
}

exports.subscriptionMaintenance = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .pubsub.schedule("5 0 * * *")
  .timeZone("Asia/Amman")
  .onRun(async (_context) => {
    const db = getFirestore();
    const now = Date.now();
    const snap = await db.collection("users").where("role", "==", "player").get();

    let batch = db.batch();
    let ops = 0;
    const flush = async () => {
      if (ops > 0) { await batch.commit(); batch = db.batch(); ops = 0; }
    };
    let unfrozen = 0;
    let fixedDates = 0;

    for (const doc of snap.docs) {
      const d = doc.data();
      if (d.isDeleted === true) continue;
      const updates = {};

      // 1. A freeze that has run its days.
      const frozenAtMs = d.frozenAt && typeof d.frozenAt.toMillis === "function"
        ? d.frozenAt.toMillis() : null;
      const days = Number(d.freezeDays) || 0;
      if (d.isFrozen === true && frozenAtMs != null && days > 0 &&
          now >= frozenAtMs + days * 86400000) {
        updates.isFrozen = false;
        updates.frozenAt = FieldValue.delete();
        updates.freezeDays = FieldValue.delete();
        updates.freezeReason = FieldValue.delete();
      }

      // 2. An end date stored as text.
      if (typeof d.subscriptionEnd === "string") {
        const ts = _endOfAmmanDay(d.subscriptionEnd);
        if (ts) updates.subscriptionEnd = ts;
      }

      if (Object.keys(updates).length === 0) continue;
      updates.updatedAt = FieldValue.serverTimestamp();
      batch.update(doc.ref, updates);
      ops++;

      // The member mirror, only when there is one — never create a stray row.
      if (typeof d.gymId === "string" && d.gymId) {
        const mirrorRef = db.collection("gyms").doc(d.gymId)
          .collection("members").doc(doc.id);
        const mirror = await mirrorRef.get();
        if (mirror.exists) {
          batch.set(mirrorRef, updates, { merge: true });
          ops++;
        }
      }

      if (updates.isFrozen === false) {
        unfrozen++;
        batch.set(doc.ref.collection("notifications").doc(), {
          title: "▶️ رجع اشتراكك",
          body: "خلص التجميد، وصار فيك ترجع تتمرّن وتستعمل التطبيق عادي.",
          type: "subscription_unfrozen",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
        ops++;
      }
      if (updates.subscriptionEnd) fixedDates++;
      if (ops >= 450) await flush();
    }
    await flush();
    console.log(`subscriptionMaintenance: unfrozen=${unfrozen} fixedDates=${fixedDates}`);
    return null;
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _buildExpiryMessage,
    _weekStartKey,
    INACTIVITY_DAYS,
    _inactivityMessage,
    _endOfAmmanDay,
  },
});
