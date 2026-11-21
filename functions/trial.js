// Cloud Functions: trial. Loaded by index.js.

const functions = require("firebase-functions");
const phoneLookupLimit = require("./phone_lookup_limit");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const admin = require("firebase-admin");
const trialRules = require("./trial_requests");
const { Timestamp: TrialTs } = require("firebase-admin/firestore");
const {
  _isSuperAdminRole,
  _notifySuperAdmins,
  normalizePhone,
  phoneKeyOf,
} = require("./shared");


function _trialHttps(e) {
  if (e instanceof functions.https.HttpsError) return e;
  if (e instanceof trialRules.TrialError) return new functions.https.HttpsError(e.code, e.message);
  console.error("[trial] unexpected", e);
  return new functions.https.HttpsError("internal", "صار خطأ، جرّب كمان مرة.");
}

/// One history line on a request: what it became, who did it, when.
/// A plain Timestamp, not serverTimestamp() — arrays cannot hold the sentinel.
function _trialHistory(status, by, byRole, note) {
  return {
    status,
    by: by || "system",
    byRole,
    at: TrialTs.now(),
    ...(note ? { note: String(note).slice(0, 300) } : {}),
  };
}

/// A push to someone who has no users/{uid} document yet — a requester before
/// approval. sendFcmToUser reads the token off the user document, which does
/// not exist for them, so the request carries the token it was sent with.
async function _pushToToken(token, title, body, data = {}) {
  if (!token) return "no_token";
  try {
    await admin.messaging().send({
      token,
      notification: { title, body },
      data: { type: "trial", route: "/trial_status", ...data },
      android: {
        priority: "high",
        notification: { channelId: "nexus_push_channel", sound: "default" },
      },
      apns: {
        headers: { "apns-priority": "10", "apns-push-type": "alert" },
        payload: { aps: { sound: "default" } },
      },
    });
    return "sent";
  } catch (e) {
    console.warn(`[trial] push failed: ${e.code || e.message}`);
    return "failed";
  }
}

async function _trialCallerIsSuperAdmin(db, context) {
  if (context.auth && context.auth.token && context.auth.token.superAdmin === true) {
    return true;
  }
  const s = await db.collection("users").doc(context.auth.uid).get();
  return _isSuperAdminRole(s.exists ? s.data().role : "");
}

/// Does this number already belong to somebody with an account? Either an
/// Auth account that has a profile, or a profile that lists the number.
/// One person, one account: they sign in instead of asking for a trial.
async function _phoneHasAccount(db, phone, key, exceptUid) {
  try {
    const u = await admin.auth().getUserByPhoneNumber(phone);
    if (u.uid !== exceptUid) {
      const doc = await db.collection("users").doc(u.uid).get();
      if (doc.exists) return true;
    }
  } catch (e) {
    if (!e || e.code !== "auth/user-not-found") throw e;
  }
  const q = await db.collection("users").where("phoneKey", "==", key).limit(1).get();
  return !q.empty && q.docs[0].id !== exceptUid;
}

// ─── checkTrialPhone ─────────────────────────────────────────────────────────
// Asked BEFORE the SMS is sent, so a member's number is never signed in from
// the trial screen (their own home would open under it). Answers only:
// ok / account / limit / invalid — nothing about whose number it is.
exports.checkTrialPhone = functions
  .runWith({ timeoutSeconds: 15, memory: "256MB" })
  .https.onCall(async (data, context) => {
    phoneLookupLimit.requireAppCheckIfOn(context);
    const phone = normalizePhone(String((data && data.phone) || ""));
    const key = phoneKeyOf(phone);
    if (!/^\+\d{10,15}$/.test(phone) || !key) return { status: "invalid" };
    const db = getFirestore();
    // Over the limit: the same answer as a number past its trial allowance,
    // which says nothing about whether it has an account.
    if (!(await phoneLookupLimit.allowPhoneLookup(db, key))) return { status: "limit" };
    if (await _phoneHasAccount(db, phone, key, null)) return { status: "account" };
    const [counter, open] = await Promise.all([
      db.collection("trialPhones").doc(key).get(),
      db.collection("trialRequests").where("phoneKey", "==", key)
        .where("status", "in", trialRules.OPEN_STATUSES).limit(1).get(),
    ]);
    // A request already open is not a refusal: after the code they see it.
    if (!open.empty) return { status: "ok" };
    const a = trialRules.checkPhoneAllowance(counter.exists ? counter.data() : null, []);
    return { status: a.ok ? "ok" : "limit" };
  });

// ─── submitTrialRequest ──────────────────────────────────────────────────────
// The form, from a phone-verified session. The number is the one on the
// caller's ID token — proven by the SMS code — never one sent in the call.
exports.submitTrialRequest = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    try {
      if (!context.auth) {
        throw new functions.https.HttpsError("unauthenticated", "تحقق من رقمك أولاً.");
      }
      const phone = normalizePhone(String(context.auth.token.phone_number || ""));
      const key = phoneKeyOf(phone);
      if (!key) {
        throw new functions.https.HttpsError("failed-precondition", "تحقق من رقمك أولاً.");
      }
      const uid = context.auth.uid;
      const form = trialRules.validateSubmission(data);
      const fcmToken = String((data && data.fcmToken) || "").slice(0, 4096) || null;
      // The email the requester linked (with their own password) to this
      // same account before sending — read off the token, like the number.
      // After approval it is how they sign in. Older apps link none.
      const email = String(context.auth.token.email || "").trim().toLowerCase() || null;
      const db = getFirestore();

      const userDoc = await db.collection("users").doc(uid).get();
      if (userDoc.exists || await _phoneHasAccount(db, phone, key, uid)) {
        throw new functions.https.HttpsError("already-exists",
          "هالرقم عنده حساب بـ NEXUS. سجّل دخولك بدل طلب تجربة.");
      }

      const counterRef = db.collection("trialPhones").doc(key);
      const reqRef = db.collection("trialRequests").doc();
      const result = await db.runTransaction(async (tx) => {
        const [counter, existing] = await Promise.all([
          tx.get(counterRef),
          tx.get(db.collection("trialRequests").where("phoneKey", "==", key)),
        ]);
        const allowance = trialRules.checkPhoneAllowance(
          counter.exists ? counter.data() : null,
          existing.docs.map((d) => ({ id: d.id, status: d.data().status })));
        if (!allowance.ok) {
          if (allowance.reason === "open") {
            // Sent again from the form: keep the email they chose this time.
            if (email) {
              tx.update(db.collection("trialRequests").doc(allowance.requestId), {
                email,
                updatedAt: FieldValue.serverTimestamp(),
              });
            }
            return { id: allowance.requestId, existing: true };
          }
          throw new functions.https.HttpsError("resource-exhausted",
            "وصلت للحد الأقصى من طلبات التجربة لهذا الرقم. تواصل مع NEXUS.");
        }
        const now = FieldValue.serverTimestamp();
        tx.set(reqRef, {
          uid,
          phone,
          phoneKey: key,
          email,
          name: form.name,
          city: form.city,
          goal: form.goal,
          goalNote: form.goalNote,
          status: trialRules.STATUS.pending,
          fcmToken,
          createdAt: now,
          updatedAt: now,
          history: [_trialHistory(trialRules.STATUS.pending, uid, "requester")],
        });
        tx.set(counterRef, {
          count: FieldValue.increment(1),
          lastRequestId: reqRef.id,
          lastRequestAt: now,
          uid,
        }, { merge: true });
        return { id: reqRef.id, existing: false };
      });

      if (!result.existing) {
        await _notifySuperAdmins(`trial_${result.id}`, {
          title: `🧪 طلب تجربة جديد · ${form.name}`,
          body: [trialRules.GOALS[form.goal], form.city].filter(Boolean).join(" · "),
          type: "sa_trial",
          route: "/super_admin?open=trials",
          senderId: uid,
        }).catch((e) => console.warn("[trial] notify failed", e));
      }
      return { id: result.id, existing: result.existing };
    } catch (e) {
      throw _trialHttps(e);
    }
  });

// ─── answerTrialRequest ──────────────────────────────────────────────────────
// The requester's reply to «بحاجة لمعلومات». Back to the queue as pending.
exports.answerTrialRequest = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    try {
      if (!context.auth) throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
      const id = String((data && data.requestId) || "");
      if (!/^[A-Za-z0-9]{1,64}$/.test(id)) {
        throw new functions.https.HttpsError("invalid-argument", "requestId required.");
      }
      const answer = trialRules.cleanAnswer(data && data.answer);
      const db = getFirestore();
      const ref = db.collection("trialRequests").doc(id);
      const name = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists || snap.data().uid !== context.auth.uid) {
          throw new functions.https.HttpsError("not-found", "الطلب مش موجود.");
        }
        const r = snap.data();
        if (!trialRules.canTransition(r.status, trialRules.STATUS.pending, "requester")) {
          throw new functions.https.HttpsError("failed-precondition", "الطلب مش بانتظار ردّك.");
        }
        const token = String((data && data.fcmToken) || "").slice(0, 4096);
        tx.update(ref, {
          status: trialRules.STATUS.pending,
          infoAnswer: answer,
          infoAnsweredAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
          ...(token ? { fcmToken: token } : {}),
          history: FieldValue.arrayUnion(
            _trialHistory(trialRules.STATUS.pending, context.auth.uid, "requester", answer)),
        });
        return r.name;
      });
      await _notifySuperAdmins(`trial_${id}_answer_${Date.now()}`, {
        title: `🧪 ردّ على طلب تجربة · ${name}`,
        body: answer.length > 140 ? `${answer.slice(0, 140)}…` : answer,
        type: "sa_trial",
        route: "/super_admin?open=trials",
        senderId: context.auth.uid,
      }).catch(() => {});
      return { ok: true };
    } catch (e) {
      throw _trialHttps(e);
    }
  });

// ─── reviewTrialRequest ──────────────────────────────────────────────────────
// Super admin only: approve (days, features, when the clock starts), reject
// (an optional reason) or ask for more information. Club owners and coaches
// cannot: a trial is NEXUS's to give, not a club's.
//
// Approving creates users/{uid} — a player with NO gymId, so isSameGym() can
// never be true for it and no club's members, plans or chats are readable —
// and records on the request who approved it, when, and for how long.
exports.reviewTrialRequest = functions
  .runWith({ timeoutSeconds: 30, memory: "256MB" })
  .https.onCall(async (data, context) => {
    try {
      if (!context.auth) throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
      const db = getFirestore();
      if (!(await _trialCallerIsSuperAdmin(db, context))) {
        throw new functions.https.HttpsError("permission-denied", "للسوبر أدمن فقط.");
      }
      const id = String((data && data.requestId) || "");
      if (!/^[A-Za-z0-9]{1,64}$/.test(id)) {
        throw new functions.https.HttpsError("invalid-argument", "requestId required.");
      }
      const d = trialRules.validateDecision(data);
      const adminUid = context.auth.uid;
      const adminSnap = await db.collection("users").doc(adminUid).get();
      const a = adminSnap.exists ? adminSnap.data() : {};
      const adminName = `${a.firstName || ""} ${a.lastName || ""}`.trim() || String(a.email || adminUid);

      const ref = db.collection("trialRequests").doc(id);
      const out = await db.runTransaction(async (tx) => {
        const snap = await tx.get(ref);
        if (!snap.exists) throw new functions.https.HttpsError("not-found", "الطلب مش موجود.");
        const r = snap.data();
        const S = trialRules.STATUS;
        const reviewed = {
          reviewedBy: adminUid,
          reviewedByName: adminName,
          reviewedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        };

        if (d.decision === "reject") {
          if (!trialRules.canTransition(r.status, S.rejected, "admin")) {
            throw new functions.https.HttpsError("failed-precondition", "تمت مراجعة الطلب مسبقاً.");
          }
          tx.update(ref, {
            ...reviewed,
            status: S.rejected,
            rejectReason: d.reason,
            history: FieldValue.arrayUnion(_trialHistory(S.rejected, adminUid, "admin", d.reason)),
          });
          return { r, status: S.rejected };
        }

        if (d.decision === "needs_info") {
          if (!trialRules.canTransition(r.status, S.needsInfo, "admin")) {
            throw new functions.https.HttpsError("failed-precondition", "تمت مراجعة الطلب مسبقاً.");
          }
          tx.update(ref, {
            ...reviewed,
            status: S.needsInfo,
            infoQuestion: d.question,
            infoRequestedAt: FieldValue.serverTimestamp(),
            infoAnswer: FieldValue.delete(),
            history: FieldValue.arrayUnion(_trialHistory(S.needsInfo, adminUid, "admin", d.question)),
          });
          return { r, status: S.needsInfo };
        }

        // A retry after a lost response must not restart or duplicate approval.
        if ([S.approved, S.active].includes(r.status)) {
          return { r, status: r.status };
        }
        // Approve.
        const startNow = d.startMode === "on_approval";
        const target = startNow ? S.active : S.approved;
        if (!trialRules.canTransition(r.status, target, "admin")) {
          throw new functions.https.HttpsError("failed-precondition", "تمت مراجعة الطلب مسبقاً.");
        }
        const userRef = db.collection("users").doc(r.uid);
        const userSnap = await tx.get(userRef);
        if (userSnap.exists) {
          throw new functions.https.HttpsError("already-exists",
            "صاحب الطلب عنده حساب أصلاً — ما بننشئ حساب ثاني.");
        }
        // The sign-in email lives on the Auth account (linked by the app
        // with the requester's own password); the profile shows the same.
        let authUser;
        try {
          authUser = await admin.auth().getUser(r.uid);
        } catch (e) {
          if (e.code === "auth/user-not-found") {
            throw new functions.https.HttpsError("failed-precondition",
              "حساب تسجيل الدخول غير موجود. اطلب من اللاعب إكمال طلب التجربة من جديد.");
          }
          throw e; // A lookup outage must not approve an unusable account.
        }
        const authEmail = trialRules.approvalEmail(authUser, r.phone);
        const nowMs = Date.now();
        const Ts = TrialTs;
        const win = trialRules.trialWindow(nowMs, d.days);
        const activateBy = nowMs + trialRules.LIMITS.activationWindowDays * trialRules.DAY_MS;
        const subEndMs = startNow ? win.endMs : trialRules.provisionalEnd(nowMs, d.days);
        const decision = {
          by: adminUid,
          byName: adminName,
          at: Ts.fromMillis(nowMs),
          days: d.days,
          features: d.features,
          startMode: d.startMode,
          ...(d.note ? { note: d.note } : {}),
        };
        const { firstName, lastName } = trialRules.splitName(r.name);
        const pro = {};
        for (const f of trialRules.PRO_FEATURES) if (d.features.includes(f)) pro[f] = true;

        tx.set(userRef, {
          uid: r.uid,
          role: "player",
          accountType: "trial",
          firstName,
          lastName,
          phone: r.phone,
          email: authEmail,
          ...(authEmail ? { authEmail } : {}),
          ...(r.city ? { city: r.city } : {}),
          trainingGoal: r.goal,
          isActive: true,
          ...(r.fcmToken ? { fcmToken: r.fcmToken } : {}),
          ...pro,
          // The rules' accountUsable() reads this: the server is what ends a
          // trial, whatever the app does. Until the trial is opened it is the
          // outer limit (activation window + days); startMyTrial tightens it.
          subscriptionEnd: Ts.fromMillis(subEndMs),
          trial: {
            requestId: id,
            status: target,
            days: d.days,
            features: d.features,
            startMode: d.startMode,
            approvedAt: Ts.fromMillis(nowMs),
            approvedBy: adminUid,
            ...(startNow
              ? { startedAt: Ts.fromMillis(win.startMs), endsAt: Ts.fromMillis(win.endMs) }
              : { activateBy: Ts.fromMillis(activateBy) }),
            remindersSent: [],
          },
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
          registeredBy: adminUid,
        });
        tx.update(ref, {
          ...reviewed,
          status: target,
          decision,
          ...(startNow
            ? { trialStartedAt: Ts.fromMillis(win.startMs), trialEndsAt: Ts.fromMillis(win.endMs) }
            : {}),
          history: FieldValue.arrayUnion(_trialHistory(S.approved, adminUid, "admin",
            `${d.days} يوم · ${d.features.join(", ")}`)),
        });
        // Atomic with approval: failures leave both pending; retries never
        // report a failed approval after its profile has already been created.
        tx.set(userRef.collection("notifications").doc(`trial_approved_${id}`), {
            title: "تمت الموافقة على تجربتك 🎉",
            body: "ادخل الآن بإيميلك وكلمة السر وابدأ تجربتك في NEXUS. ستجد تاريخ انتهاء التجربة في ملفك الشخصي.",
            type: "trial",
            route: "/dashboard",
            read: false,
            createdAt: FieldValue.serverTimestamp(),
          });
        return { r, status: target };
      });

      const r = out.r;
      const S = trialRules.STATUS;
      if (out.status === S.needsInfo) {
        await _pushToToken(r.fcmToken, "طلبك بحاجة لمعلومات إضافية",
          d.question.length > 140 ? `${d.question.slice(0, 140)}…` : d.question);
      } else if (out.status === S.rejected) {
        await _pushToToken(r.fcmToken, "تحديث على طلب تجربتك",
          "راجعنا طلبك. افتح التطبيق لتشوف التفاصيل.");
      }
      console.log(`[trial] ${id} → ${out.status} by ${adminUid}`);
      return { status: out.status };
    } catch (e) {
      throw _trialHttps(e);
    }
  });

// ─── startMyTrial ────────────────────────────────────────────────────────────
// The first sign-in after an approval starts the clock (startMode
// first_login). Called by the app; the dates are the server's. Calling it
// again once started changes nothing.
exports.startMyTrial = functions
  .runWith({ timeoutSeconds: 15, memory: "256MB" })
  .https.onCall(async (_data, context) => {
    try {
      if (!context.auth) throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
      const db = getFirestore();
      const userRef = db.collection("users").doc(context.auth.uid);
      return await db.runTransaction(async (tx) => {
        const snap = await tx.get(userRef);
        const u = snap.exists ? snap.data() : null;
        const t = u && u.accountType === "trial" ? u.trial : null;
        if (!t) throw new functions.https.HttpsError("failed-precondition", "ما في تجربة على هالحساب.");
        const S = trialRules.STATUS;
        if (t.status === S.active) {
          return { status: t.status, endsAt: t.endsAt ? t.endsAt.toMillis() : null };
        }
        if (!trialRules.canTransition(t.status, S.active, "requester")) {
          return { status: t.status };
        }
        if (t.activateBy && Date.now() >= t.activateBy.toMillis()) {
          throw new functions.https.HttpsError("failed-precondition", "انتهت مهلة تفعيل التجربة.");
        }
        const win = trialRules.trialWindow(Date.now(), Number(t.days) || trialRules.LIMITS.defaultDays);
        const Ts = TrialTs;
        tx.update(userRef, {
          "trial.status": S.active,
          "trial.startedAt": Ts.fromMillis(win.startMs),
          "trial.endsAt": Ts.fromMillis(win.endMs),
          "trial.activateBy": FieldValue.delete(),
          subscriptionEnd: Ts.fromMillis(win.endMs),
          updatedAt: FieldValue.serverTimestamp(),
        });
        if (t.requestId) {
          tx.update(db.collection("trialRequests").doc(t.requestId), {
            status: S.active,
            trialStartedAt: Ts.fromMillis(win.startMs),
            trialEndsAt: Ts.fromMillis(win.endMs),
            updatedAt: FieldValue.serverTimestamp(),
            history: FieldValue.arrayUnion(_trialHistory(S.active, context.auth.uid, "requester")),
          });
        }
        return { status: S.active, endsAt: win.endMs };
      });
    } catch (e) {
      throw _trialHttps(e);
    }
  });

/// Ends a trial: its status, the PRO switches it had turned on, its request.
/// The account and everything in it stay — no second account, no deletion.
function _trialExpireWrites(db, batch, doc, why) {
  const u = doc.data();
  const t = u.trial || {};
  const S = trialRules.STATUS;
  const updates = {
    "trial.status": S.expired,
    "trial.expiredAt": FieldValue.serverTimestamp(),
    "trial.expiredWhy": why,
    updatedAt: FieldValue.serverTimestamp(),
  };
  for (const f of trialRules.PRO_FEATURES) {
    if ((t.features || []).includes(f)) updates[f] = false;
  }
  // Never started: its outer limit may still be weeks away — close it now.
  if (why === "never_started") updates.subscriptionEnd = TrialTs.now();
  batch.update(doc.ref, updates);
  if (t.requestId) {
    batch.update(db.collection("trialRequests").doc(t.requestId), {
      status: S.expired,
      updatedAt: FieldValue.serverTimestamp(),
      history: FieldValue.arrayUnion(_trialHistory(S.expired, "system", "system", why)),
    });
  }
  batch.set(doc.ref.collection("notifications").doc(`trial_expired_${t.requestId || doc.id}`), {
    title: "انتهت تجربتك في NEXUS",
    body: "حسابك وبياناتك محفوظة. تواصل مع NEXUS أو انضم لنادٍ لتكمل بنفس الحساب.",
    type: "trial",
    route: "/dashboard",
    read: false,
    createdAt: FieldValue.serverTimestamp(),
  });
}

// ─── trialMaintenance ────────────────────────────────────────────────────────
// Daily: a reminder before a trial ends (two days before, and on the day),
// and the end itself. An approved trial never opened stops waiting after the
// activation window.
exports.trialMaintenance = functions
  .runWith({ timeoutSeconds: 300, memory: "256MB" })
  .pubsub.schedule("0 9 * * *")
  .timeZone("Asia/Amman")
  .onRun(async () => {
    const db = getFirestore();
    const nowMs = Date.now();
    const snap = await db.collection("users")
      .where("accountType", "==", "trial")
      .where("trial.status", "in", [trialRules.STATUS.approved, trialRules.STATUS.active])
      .get();
    let batch = db.batch();
    let ops = 0;
    let expired = 0;
    let reminded = 0;
    const flush = async () => {
      if (ops > 0) { await batch.commit(); batch = db.batch(); ops = 0; }
    };
    for (const doc of snap.docs) {
      const t = doc.data().trial || {};
      const act = trialRules.maintenanceAction({
        status: t.status,
        endsAtMs: t.endsAt && t.endsAt.toMillis ? t.endsAt.toMillis() : null,
        activateByMs: t.activateBy && t.activateBy.toMillis ? t.activateBy.toMillis() : null,
        remindersSent: t.remindersSent || [],
      }, nowMs);
      if (!act) continue;
      if (act.kind === "expire") {
        _trialExpireWrites(db, batch, doc, act.why);
        ops += 3;
        expired++;
      } else {
        const msg = trialRules.reminderText(act.daysLeft);
        batch.set(doc.ref.collection("notifications").doc(`trial_reminder_${act.daysLeft}_${t.requestId || ""}`), {
          ...msg,
          type: "trial",
          route: "/profile",
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        });
        batch.update(doc.ref, { "trial.remindersSent": FieldValue.arrayUnion(act.daysLeft) });
        ops += 2;
        reminded++;
      }
      if (ops >= 400) await flush();
    }
    await flush();
    console.log(`[trialMaintenance] expired=${expired} reminded=${reminded}`);
    return null;
  });

// ─── onTrialAccountJoinedGym ─────────────────────────────────────────────────
// «أصبح عضوًا»: a club linked the trial account to a membership (for example
// the super admin's «نقل لنادي», superAdminTransferPlayer). Same account, same
// data; the trial's own PRO switches go, the club's subscription takes over.
exports.onTrialAccountJoinedGym = functions.firestore
  .document("users/{uid}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    if (after.accountType !== "trial") return null;
    const hadGym = String(before.gymId || "").trim() !== "";
    const hasGym = String(after.gymId || "").trim() !== "";
    if (hadGym || !hasGym) return null;
    const db = getFirestore();
    const t = after.trial || {};
    const S = trialRules.STATUS;
    const updates = {
      accountType: "member",
      "trial.status": S.member,
      "trial.memberAt": FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    for (const f of trialRules.PRO_FEATURES) {
      if ((t.features || []).includes(f)) updates[f] = false;
    }
    const batch = db.batch();
    batch.update(change.after.ref, updates);
    if (t.requestId) {
      batch.update(db.collection("trialRequests").doc(t.requestId), {
        status: S.member,
        memberGymId: after.gymId,
        updatedAt: FieldValue.serverTimestamp(),
        history: FieldValue.arrayUnion(_trialHistory(S.member, "system", "system", after.gymId)),
      });
    }
    await batch.commit();
    console.log(`[trial] ${context.params.uid} became a member of ${after.gymId}`);
    return null;
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _trialHttps,
    _trialHistory,
    _pushToToken,
    _trialCallerIsSuperAdmin,
    _phoneHasAccount,
    _trialExpireWrites,
  },
});
