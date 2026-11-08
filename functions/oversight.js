// Cloud Functions: oversight. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const audit = require("./admin_audit");
const {
  _isSuperAdminRole,
  normalizeEmailKey,
} = require("./shared");


async function _assertSuperAdmin(db, context) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  const me = await db.collection("users").doc(context.auth.uid).get();
  if (!me.exists || !_isSuperAdminRole(me.data().role)) {
    throw new functions.https.HttpsError("permission-denied", "Super admin only.");
  }
  return me.data();
}

// Names for the actor, cached per instance: the same few staff make most of
// the changes, and each lookup is a read.
const _actorCache = new Map();
async function _actorInfo(db, uid) {
  if (!uid) return { actorName: "", actorRole: "system" };
  const hit = _actorCache.get(uid);
  if (hit && Date.now() - hit.at < 10 * 60 * 1000) return hit.info;
  let info = { actorName: "", actorRole: "" };
  try {
    const s = await db.collection("users").doc(uid).get();
    if (s.exists) {
      const d = s.data();
      info = { actorName: audit.userLabel(d), actorRole: String(d.role || "") };
    }
  } catch (_) {}
  _actorCache.set(uid, { at: Date.now(), info });
  return info;
}

async function _writeAudit(db, entry) {
  const actor = await _actorInfo(db, entry.actorUid);
  await db.collection("adminAuditLog").add({
    ...entry,
    actorUid: entry.actorUid || null,
    actorName: actor.actorName,
    actorRole: entry.actorUid ? actor.actorRole : "system",
    source: "server",
    at: FieldValue.serverTimestamp(),
  });
}

exports.auditUserChanges = functions.firestore
  .document("users/{uid}")
  .onWrite(async (change, context) => {
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.exists ? change.after.data() : null;
    const changes = audit.diffFields(before, after, audit.USER_FIELDS);
    // A new account and a removed one are always worth a line; otherwise only
    // a change to a tracked field is.
    if (before && after && changes.length === 0) return null;
    const db = getFirestore();
    const d = after || before || {};
    await _writeAudit(db, {
      action: audit.userAction(before, after, changes),
      targetType: "user",
      targetId: context.params.uid,
      targetLabel: audit.userLabel(d),
      targetRole: String(d.role || ""),
      gymId: String(d.gymId || (before && before.gymId) || ""),
      actorUid: audit.resolveActor(before, after),
      changes: changes.slice(0, 40),
    });
    return null;
  });

exports.auditGymChanges = functions.firestore
  .document("gyms/{gymId}")
  .onWrite(async (change, context) => {
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.exists ? change.after.data() : null;
    const changes = audit.diffFields(before, after, audit.GYM_FIELDS);
    if (before && after && changes.length === 0) return null;
    const db = getFirestore();
    const d = after || before || {};
    await _writeAudit(db, {
      action: audit.gymAction(before, after, changes),
      targetType: "gym",
      targetId: context.params.gymId,
      targetLabel: String(d.name || d.gymName || context.params.gymId),
      gymId: context.params.gymId,
      actorUid: audit.resolveActor(before, after),
      changes,
    });
    return null;
  });

// Payments carry `registeredBy` themselves; a deleted one is logged with
// what it was, since the record itself is gone.
exports.auditPaymentChanges = functions.firestore
  .document("users/{uid}/payments/{paymentId}")
  .onWrite(async (change, context) => {
    const before = change.before.exists ? change.before.data() : null;
    const after = change.after.exists ? change.after.data() : null;
    const fields = ["amount", "planName", "paymentMethod", "totalAmount",
      "amountRemaining", "startDate", "endDate"];
    const changes = audit.diffFields(before, after, fields);
    if (before && after && changes.length === 0) return null;
    const db = getFirestore();
    const d = after || before || {};
    const action = !before ? "payment.create" : !after ? "payment.delete" : "payment.update";
    let label = String(d.playerName || "");
    if (!label) {
      const u = await db.collection("users").doc(context.params.uid).get();
      label = u.exists ? audit.userLabel(u.data()) : "";
    }
    await _writeAudit(db, {
      action,
      targetType: "user",
      targetId: context.params.uid,
      targetLabel: label,
      gymId: String(d.gymId || ""),
      // Who registered it; on a delete, nobody stamps — the log says so.
      actorUid: action === "payment.create" ? String(d.registeredBy || "") || null : null,
      changes,
      paymentId: context.params.paymentId,
    });
    return null;
  });

// Signs a person out of every phone now: the refresh tokens are revoked (no
// new ID token after the current one, at most an hour), and forceSignOutAt
// tells the open app to sign out at once (app_router.dart).
exports.superAdminForceSignOut = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const uid = String((data && data.uid) || "").trim();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    if (uid === context.auth.uid) {
      throw new functions.https.HttpsError("failed-precondition", "ما بتقدر تطلّع حسابك إنت من هون.");
    }
    try {
      await getAuth().revokeRefreshTokens(uid);
    } catch (e) {
      if (e.code !== "auth/user-not-found") throw e;
    }
    await db.collection("users").doc(uid).set({
      forceSignOutAt: FieldValue.serverTimestamp(),
      lastEditedBy: context.auth.uid,
      lastEditedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ok: true };
  });

// A new sign-in email for an account: Auth, the profile, the gym's invite
// list (memberEmails is keyed by email), the owner's private record and the
// phone-recovery entry, so every place that finds the account by email
// still does.
exports.superAdminChangeEmail = functions
  .runWith({ timeoutSeconds: 60 })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const uid = String((data && data.uid) || "").trim();
    const email = String((data && data.email) || "").trim().toLowerCase();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      throw new functions.https.HttpsError("invalid-argument", "الإيميل مش صحيح.");
    }
    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "الحساب مش موجود.");
    const u = snap.data();
    if (_isSuperAdminRole(u.role) && uid !== context.auth.uid) {
      throw new functions.https.HttpsError("failed-precondition", "ما بيتغيّر إيميل سوبر أدمن ثاني من هون.");
    }
    const old = String(u.email || "").trim().toLowerCase();
    if (old === email) return { ok: true, unchanged: true };
    try {
      const other = await getAuth().getUserByEmail(email);
      if (other.uid !== uid) {
        throw new functions.https.HttpsError("already-exists", "الإيميل مستعمل بحساب ثاني.");
      }
    } catch (e) {
      if (e instanceof functions.https.HttpsError) throw e;
      if (e.code !== "auth/user-not-found") throw e;
    }
    await getAuth().updateUser(uid, { email, emailVerified: true });

    const batch = db.batch();
    batch.set(ref, {
      email,
      emailVerified: true,
      lastEditedBy: context.auth.uid,
      lastEditedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    const gymId = String(u.gymId || "").trim();
    if (gymId && old) {
      const gymRef = db.collection("gyms").doc(gymId);
      const inv = await gymRef.collection("memberEmails").doc(old).get();
      if (inv.exists) {
        batch.set(gymRef.collection("memberEmails").doc(email), inv.data());
        batch.delete(inv.ref);
      }
      const gym = await gymRef.get();
      if (gym.exists && gym.data().ownerId === uid) {
        batch.set(gymRef.collection("private").doc("owner"), { ownerEmail: email }, { merge: true });
      }
    }
    const rec = await db.collection("accountRecovery").where("uid", "==", uid).get();
    for (const d of rec.docs) batch.set(d.ref, { email, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    await batch.commit();
    return { ok: true };
  });

// The login lock (5 wrong passwords → 15 minutes) for one account: read it,
// or lift it. /loginAttempts is closed to every client.
exports.superAdminLoginLock = functions
  .runWith({ timeoutSeconds: 15 })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const email = normalizeEmailKey(data && data.email);
    if (!email) throw new functions.https.HttpsError("invalid-argument", "Missing email");
    const ref = db.collection("loginAttempts").doc(email);
    if (data && data.clear === true) {
      await ref.set({ count: 0, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    }
    const s = await ref.get();
    const d = s.exists ? s.data() : {};
    const lockedUntilMs = d.lockedUntil ? d.lockedUntil.toMillis() : 0;
    let lastSignInMs = null;
    try {
      const au = await getAuth().getUserByEmail(email);
      lastSignInMs = au.metadata.lastSignInTime ? Date.parse(au.metadata.lastSignInTime) : null;
    } catch (_) {}
    return {
      failedAttempts: d.count || 0,
      locked: lockedUntilMs > Date.now(),
      lockedUntilMs: lockedUntilMs || null,
      lastSignInMs,
    };
  });

// AI usage per person (geminiRateLimits is closed to clients), with the
// person's name, role and gym joined in for the screen.
exports.superAdminAiUsage = functions
  .runWith({ timeoutSeconds: 60, memory: "512MB" })
  .https.onCall(async (data, context) => {
    const db = getFirestore();
    await _assertSuperAdmin(db, context);
    const month = new Date().toISOString().slice(0, 7);
    const snap = await db.collection("geminiRateLimits").get();
    const rows = snap.docs.map((d) => {
      const x = d.data();
      const sameMonth = x.month === month;
      return {
        uid: d.id,
        totalCalls: x.totalCalls || 0,
        monthCalls: sameMonth ? (x.monthCalls || 0) : 0,
        byKind: sameMonth ? (x.byKind || {}) : {},
        lastCallMs: x.lastCallAt ? x.lastCallAt.toMillis()
          : (x.updatedAt ? x.updatedAt.toMillis() : null),
      };
    });
    const refs = rows.map((r) => db.collection("users").doc(r.uid));
    for (let i = 0; i < refs.length; i += 300) {
      const docs = refs.length ? await db.getAll(...refs.slice(i, i + 300)) : [];
      docs.forEach((s, j) => {
        const r = rows[i + j];
        const u = s.exists ? s.data() : {};
        r.name = audit.userLabel(u);
        r.role = String(u.role || "");
        r.gymId = String(u.gymId || "");
        r.aiDisabled = u.aiDisabled === true;
      });
    }
    rows.sort((a, b) => b.monthCalls - a.monthCalls || b.totalCalls - a.totalCalls);
    return { month, rows };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _assertSuperAdmin,
    _actorCache,
    _actorInfo,
    _writeAudit,
  },
});
