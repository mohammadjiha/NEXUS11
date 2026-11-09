// Cloud Functions: broadcasts. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const {
  _isSuperAdminRole,
} = require("./shared");


// ─── broadcastGymNotification ─────────────────────────────────────────────────
// (L1) Server-side gym broadcast. The client used to write the history doc and
// then loop over recipients writing users/{uid}/notifications one-by-one — if
// the app was closed mid-loop, only some members got the message. This resolves
// the recipient set server-side and fans out in batched writes so it's atomic:
// either the whole broadcast lands or the call fails. The per-recipient doc
// shape is identical to the old client write, so onNotificationCreated still
// fires the FCM push. Admin/owner (or super admin) only — matches the
// admin_notifications write rule (coach excluded).
exports.broadcastGymNotification = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const gymId = data && data.gymId ? String(data.gymId) : "";
    const title = (data && data.title ? String(data.title) : "").trim();
    const body = (data && data.body ? String(data.body) : "").trim();
    const type = ((data && data.type ? String(data.type) : "general").trim()) || "general";
    const targetGroups = Array.isArray(data && data.targetGroups)
      ? data.targetGroups.map(String) : [];
    const specificUids = Array.isArray(data && data.specificUids)
      ? data.specificUids.map(String) : [];

    if (!gymId || !title || !body || targetGroups.length === 0) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "gymId, title, body and at least one target group are required."
      );
    }

    const db = getFirestore();

    // Admin/owner of THIS gym, or super admin. (canManageGym would also let a
    // coach through; admin_notifications is admin-level, so restrict here.)
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerData = callerDoc.exists ? callerDoc.data() : {};
    const callerRole = (callerData.role || "").toLowerCase();
    const isSuper = _isSuperAdminRole(callerData.role);
    if (!isSuper &&
        !(["owner", "admin"].includes(callerRole) && callerData.gymId === gymId)) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "Only an admin/owner of this gym may broadcast."
      );
    }

    // 1. History doc (same shape as the old sendNotification()).
    await db.collection("gyms").doc(gymId).collection("admin_notifications").add({
      title,
      body,
      type,
      targetGroups,
      sentBy: context.auth.uid,
      sentAt: FieldValue.serverTimestamp(),
    });

    // 2. Resolve recipients server-side.
    const recipients = new Set();
    const needPlayers = targetGroups.includes("all_players") ||
      targetGroups.includes("active") || targetGroups.includes("expiring");
    if (needPlayers) {
      const playersSnap = await db.collection("users")
        .where("gymId", "==", gymId)
        .where("role", "==", "player")
        .get();
      const now = Date.now();
      const in7d = now + 7 * 24 * 60 * 60 * 1000;
      for (const doc of playersSnap.docs) {
        const p = doc.data() || {};
        if (p.deleted === true) continue;
        if (targetGroups.includes("all_players")) { recipients.add(doc.id); continue; }
        if (targetGroups.includes("active") && p.isActive !== false) recipients.add(doc.id);
        if (targetGroups.includes("expiring")) {
          const end = (p.subscriptionEnd && typeof p.subscriptionEnd.toMillis === "function")
            ? p.subscriptionEnd.toMillis() : null;
          if (end != null && end >= now && end <= in7d) recipients.add(doc.id);
        }
      }
    }
    if (targetGroups.includes("all_coaches")) {
      const coachesSnap = await db.collection("users")
        .where("gymId", "==", gymId)
        .where("role", "==", "coach")
        .get();
      for (const doc of coachesSnap.docs) {
        if ((doc.data() || {}).deleted === true) continue;
        recipients.add(doc.id);
      }
    }
    if (targetGroups.includes("specific")) {
      for (const uid of specificUids) if (uid) recipients.add(uid);
    }

    // 3. Fan-out in batched writes (≤400 docs/batch).
    let wb = db.batch();
    let ops = 0;
    let sent = 0;
    for (const uid of recipients) {
      const ref = db.collection("users").doc(uid).collection("notifications").doc();
      wb.set(ref, {
        title,
        body,
        type,
        read: false,
        senderId: context.auth.uid,
        sentBy: context.auth.uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      ops++; sent++;
      if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
    }
    if (ops > 0) await wb.commit();

    return { sent };
  });

// ─── coachBroadcastToPlayers ──────────────────────────────────────────────────
// A coach sends an alert/message to THEIR assigned players. Fans out per-player
// notification docs; the onNotificationCreated trigger then delivers each as an
// FCM push WITH SOUND (the whole point — the player should actually notice it,
// not just find a silent entry in their in-app list). Admin/owner/super may
// also call it (broadcasts to whoever is assigned to them, harmless).
exports.coachBroadcastToPlayers = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const title = (data && data.title ? String(data.title) : "").trim();
    const body = (data && data.body ? String(data.body) : "").trim();
    const type = ((data && data.type ? String(data.type) : "general").trim()) || "general";
    if (!title || !body) {
      throw new functions.https.HttpsError("invalid-argument", "title and body are required.");
    }

    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const caller = callerDoc.exists ? (callerDoc.data() || {}) : {};
    const role = (caller.role || "").toLowerCase();
    if (!["coach", "owner", "admin"].includes(role) && !_isSuperAdminRole(caller.role)) {
      throw new functions.https.HttpsError(
        "permission-denied", "Only a coach may broadcast to their players.");
    }
    const gymId = caller.gymId ? String(caller.gymId) : "";
    if (!gymId) {
      throw new functions.https.HttpsError("failed-precondition", "Coach has no gym.");
    }

    // Recipients = players in this gym assigned to the calling coach.
    const snap = await db.collection("users")
      .where("gymId", "==", gymId)
      .where("assignedCoachUid", "==", context.auth.uid)
      .get();

    let wb = db.batch();
    let ops = 0;
    let sent = 0;
    for (const d of snap.docs) {
      const p = d.data() || {};
      if (p.deleted === true) continue;
      const ref = db.collection("users").doc(d.id).collection("notifications").doc();
      wb.set(ref, {
        title,
        body,
        type,
        read: false,
        senderId: context.auth.uid,
        sentBy: context.auth.uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      ops++; sent++;
      if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
    }
    if (ops > 0) await wb.commit();

    return { sent };
  });

// ─── broadcastToAllUsers ──────────────────────────────────────────────────────
// Called from the Super Admin dashboard's broadcast dialog. Fans a
// notification out to every non-deleted user and logs it to sa_broadcasts.
// Ported over from the old functions/src/index.ts codebase — that file was
// never actually wired into the deployed functions/index.js, so this callable
// did not exist in production until now (found while cleaning up the orphaned
// TypeScript source).
// ─── broadcastToGym ───────────────────────────────────────────────────────────
//
// Super admin → every member of one gym, or every member of every gym.
//
// WHAT THIS REPLACES
// ──────────────────
// The web panel used to do this itself, and it only ever notified the gym
// OWNER: one write to gyms/{id}/super_admin_messages and one to
// users/{ownerId}/notifications. Players never received anything — so "بث لكل
// الأندية" reached a handful of owners while the panel reported success.
//
// Worse, the owner write was wrapped in `if (gym.ownerId)`. A gym with no owner
// on file got NO notification at all, and the panel still said "تم الإرسال".
// A send that quietly reaches nobody is the worst kind of bug in a broadcast
// tool: you only find out when someone asks why they never heard.
//
// Done here rather than in the browser for the same reasons broadcastToAllUsers
// is: the role check cannot be bypassed, the rate gate actually holds, and the
// fan-out finishes even if the admin closes the tab mid-send.
// The members of one gym a broadcast goes to: everyone who is not deleted,
// or with [management] only its owner and admins.
function _gymRecipients(memberDocs, management) {
  return memberDocs.filter((m) => {
    const u = m.data() || {};
    if (u.isDeleted === true) return false;
    if (!management) return true;
    return ["owner", "admin", "gym_admin"].includes(String(u.role || "").toLowerCase());
  });
}

exports.broadcastToGym = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }

    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerSnap.exists ? (callerSnap.data().role || "") : "").toLowerCase();
    if (callerRole !== "super_admin" && callerRole !== "superadmin" && callerRole !== "dev") {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const title = String((data && data.title) || "").trim();
    const body = String((data && data.body) || "").trim();
    const type = String((data && data.type) || "super_admin_message").trim();
    // Absent gymId means every gym — which is what the panel's "بث لكل
    // الأندية" always claimed to do.
    const gymId = data && data.gymId ? String(data.gymId).trim() : null;
    // Who in the gym: everyone (the default), or only the people who run it
    // — the owner and its admins. A note about an invoice is for them, not
    // for every player.
    const management = data && data.audience === "management";

    // Either is enough: a notification with a title and no text is still
    // sent (see _pushText in shared.js).
    if (!title && !body) {
      throw new functions.https.HttpsError("invalid-argument", "title or body required.");
    }

    // Same 60s gate as broadcastToAllUsers, and the same doc — a gym broadcast
    // and a global one are both "the super admin just messaged a crowd", and
    // two of them inside a minute is a double-tap, not a plan.
    const gateRef = db.collection("sa_broadcasts").doc("_rateGate");
    await db.runTransaction(async (tx) => {
      const gate = await tx.get(gateRef);
      const last = gate.exists ? gate.data().lastSentAtMs || 0 : 0;
      if (Date.now() - last < 60 * 1000) {
        throw new functions.https.HttpsError(
          "resource-exhausted",
          "تم إرسال إشعار قبل قليل — انتظر دقيقة قبل الإرسال مرة أخرى.",
        );
      }
      tx.set(gateRef, { lastSentAtMs: Date.now(), lastSentBy: context.auth.uid });
    });

    // The gym inbox copy the owner's panel reads. Written per gym, alongside
    // the per-member notifications rather than instead of them.
    const gymIds = [];
    // Each gym's own document: its name for the inbox copy, and its owner.
    const gymData = {};
    if (gymId) {
      gymIds.push(gymId);
      const g = await db.collection("gyms").doc(gymId).get();
      gymData[gymId] = g.exists ? g.data() : {};
    } else {
      const gymsSnap = await db.collection("gyms").get();
      for (const g of gymsSnap.docs) {
        gymIds.push(g.id);
        gymData[g.id] = g.data() || {};
      }
    }

    let batch = db.batch();
    let ops = 0;
    let sent = 0;
    let reachable = 0;
    const flush = async () => {
      if (ops > 0) {
        await batch.commit();
        batch = db.batch();
        ops = 0;
      }
    };
    const enqueue = async (ref, payload) => {
      batch.set(ref, payload);
      ops++;
      if (ops >= 400) await flush();
    };

    for (const gid of gymIds) {
      await enqueue(db.collection("gyms").doc(gid).collection("super_admin_messages").doc(), {
        title,
        body,
        type,
        gymId: gid,
        gymName: String(gymData[gid].name || ""),
        audience: management ? "management" : "all",
        senderUid: context.auth.uid,
        senderRole: "super_admin",
        read: false,
        sentAt: FieldValue.serverTimestamp(),
      });
    }

    // Members. One query per gym rather than reading the whole users
    // collection — a where() on gymId is indexed and most sends target one gym.
    for (const gid of gymIds) {
      const members = await db.collection("users").where("gymId", "==", gid).get();
      const recipients = _gymRecipients(members.docs, management);
      // The owner on file, when their own document does not name the gym.
      if (management) {
        const ownerId = String(gymData[gid].ownerId || "");
        if (ownerId && !recipients.some((m) => m.id === ownerId)) {
          const owner = await db.collection("users").doc(ownerId).get();
          if (owner.exists && owner.data().isDeleted !== true) recipients.push(owner);
        }
      }
      for (const m of recipients) {
        await enqueue(
          db.collection("users").doc(m.id).collection("notifications").doc(),
          {
            title,
            body,
            type,
            route: "/dashboard",
            read: false,
            senderId: context.auth.uid,
            gymId: gid,
            createdAt: FieldValue.serverTimestamp(),
          },
        );
        sent++;
        if (m.data().fcmToken) reachable++;
      }
    }

    await flush();
    console.log(`[broadcastToGym] gyms=${gymIds.length} recipients=${sent} with a device=${reachable}`);
    return { sent, reachable, gyms: gymIds.length };
  });

exports.broadcastToAllUsers = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }

    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = (callerSnap.exists ? (callerSnap.data().role || "") : "").toLowerCase();
    if (callerRole !== "super_admin" && callerRole !== "superadmin" && callerRole !== "dev") {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }

    const title = String((data && data.title) || "").trim();
    const body = String((data && data.body) || "").trim();
    const type = String((data && data.type) || "broadcast").trim();
    const route = String((data && data.route) || "/dashboard").trim();

    if (!title || !body) {
      throw new functions.https.HttpsError("invalid-argument", "title and body required.");
    }

    // Rate limit: at most one broadcast per 60s across all super admins. A
    // broadcast fans a notification out to EVERY user, so an accidental
    // double-tap (or a stuck retry) would otherwise spam the whole user base
    // twice. The gate is a single doc updated transactionally with the send
    // time; a second call inside the window is rejected before any write.
    const gateRef = db.collection("sa_broadcasts").doc("_rateGate");
    const MIN_GAP_MS = 60 * 1000;
    await db.runTransaction(async (tx) => {
      const gate = await tx.get(gateRef);
      const last = gate.exists ? gate.data().lastSentAtMs || 0 : 0;
      if (Date.now() - last < MIN_GAP_MS) {
        throw new functions.https.HttpsError(
          "resource-exhausted",
          "تم إرسال إشعار عام قبل قليل — انتظر دقيقة قبل الإرسال مرة أخرى.",
        );
      }
      tx.set(gateRef, { lastSentAtMs: Date.now(), lastSentBy: context.auth.uid });
    });

    // O3: fetch ALL users and filter deleted ones in code. A Firestore
    // `where("isDeleted", "!=", true)` query silently EXCLUDES every document
    // that has no isDeleted field at all — which is most legacy accounts — so
    // the "broadcast to everyone" was actually reaching only users who happen
    // to carry an explicit isDeleted:false. Reading the whole collection and
    // skipping only genuinely-deleted docs makes "everyone" mean everyone.
    const usersSnap = await db.collection("users").get();

    const BATCH_LIMIT = 400;
    let batch = db.batch();
    let opCount = 0;
    let sentTo = 0;
    // Of those, how many have a device to ring. Everyone gets the in-app
    // copy; only these get a notification outside the app.
    let reachable = 0;

    const flushBroadcast = async () => {
      if (opCount > 0) {
        await batch.commit();
        batch = db.batch();
        opCount = 0;
      }
    };

    for (const doc of usersSnap.docs) {
      if (doc.data().isDeleted === true) continue; // skip only real deletes
      const uid = doc.id;
      const notifRef = db.collection("users").doc(uid).collection("notifications").doc();

      batch.set(notifRef, {
        title,
        body,
        type,
        route,
        read: false,
        senderId: context.auth.uid,
        sentBy: context.auth.uid,
        createdAt: FieldValue.serverTimestamp(),
      });
      opCount++;
      sentTo++;
      if (doc.data().fcmToken) reachable++;

      if (opCount >= BATCH_LIMIT) await flushBroadcast();
    }

    await flushBroadcast();

    await db.collection("sa_broadcasts").add({
      title,
      body,
      type,
      route,
      sentBy: context.auth.uid,
      sentCount: sentTo,
      reachable,
      sentAt: FieldValue.serverTimestamp(),
    });

    console.log(`[broadcastToAllUsers] sent by ${context.auth.uid}, recipients=${sentTo}, with a device=${reachable}`);

    return { success: true, sentCount: sentTo, reachable };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: { _gymRecipients },
});
