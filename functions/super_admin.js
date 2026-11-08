// Cloud Functions: super admin. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const admin = require("firebase-admin");
const {
  _isSuperAdminRole,
  phoneKeyOf,
} = require("./shared");


// ─── superAdminDeleteUser ─────────────────────────────────────────────────────
// «حذف الحساب» on the super admin's person page — for ANY account, with or
// without a gym (players, coaches, owners, kitchens). deletePlayerAccount is
// gym-scoped (it needs a gymId and cleans that gym's member lists), so a
// kitchen or a gymless user could not be deleted at all.
//
// Same meaning as the player delete: the person can never sign in again and
// their email and phone are freed (Auth user deleted); the users/{uid} doc is
// kept as a tombstone (deleted: true) so payments and orders still resolve.
// A kitchen also loses its storefront: products, join code, pictures and the
// vendors doc — its past orders are kept. Super admin accounts (and yourself)
// are refused.
exports.superAdminDeleteUser = functions
  .runWith({ timeoutSeconds: 300, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerSnap = await db.collection("users").doc(context.auth.uid).get();
    if (!_isSuperAdminRole(callerSnap.exists ? callerSnap.data().role : "")) {
      throw new functions.https.HttpsError("permission-denied", "Super admin only.");
    }
    const uid = String((data && data.uid) || "").trim();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    if (uid === context.auth.uid) {
      throw new functions.https.HttpsError("failed-precondition", "ما بتقدر تحذف حسابك إنت.");
    }

    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    const u = snap.exists ? snap.data() : {};
    if (_isSuperAdminRole(u.role || "")) {
      throw new functions.https.HttpsError("failed-precondition", "ما بينحذف حساب سوبر أدمن من هون.");
    }
    const report = { userDoc: false, gym: false, recovery: false, vendor: false, auth: false };
    const email = String(u.email || "").trim().toLowerCase();
    const gymId = String(u.gymId || "").trim();

    // ── A kitchen: take down its storefront (orders are kept).
    const vendorId = String(u.vendorId || "").trim();
    if (String(u.role || "").toLowerCase() === "vendor" && vendorId) {
      const vRef = db.collection("vendors").doc(vendorId);
      const vSnap = await vRef.get();
      if (vSnap.exists) {
        const v = vSnap.data();
        const prods = await db.collection("vendorProducts").where("vendorId", "==", vendorId).get();
        for (let i = 0; i < prods.docs.length; i += 400) {
          const batch = db.batch();
          for (const d of prods.docs.slice(i, i + 400)) batch.delete(d.ref);
          await batch.commit();
        }
        const offers = await db.collection("vendorOffers").where("vendorId", "==", vendorId).get();
        for (const d of offers.docs) await d.ref.delete().catch(() => {});
        if (v.joinCode) await db.collection("vendorCodes").doc(String(v.joinCode)).delete().catch(() => {});
        try {
          await admin.storage().bucket().deleteFiles({ prefix: `vendorAssets/${vendorId}/` });
        } catch (e) {
          console.warn(`[superAdminDeleteUser] storage cleanup failed: ${e.message}`);
        }
        await vRef.delete();
        report.vendor = true;
      }
    }

    // ── Gym membership lists.
    if (gymId) {
      const batch = db.batch();
      batch.delete(db.collection("gyms").doc(gymId).collection("members").doc(uid));
      if (email) batch.delete(db.collection("gyms").doc(gymId).collection("memberEmails").doc(email));
      await batch.commit().catch(() => {});
      // Players assigned to this person as their coach.
      const assigned = await db.collection("users")
        .where("gymId", "==", gymId).where("assignedCoachUid", "==", uid).get().catch(() => null);
      if (assigned && !assigned.empty) {
        let wb = db.batch();
        let ops = 0;
        for (const d of assigned.docs) {
          wb.update(d.ref, {
            assignedCoachUid: FieldValue.delete(),
            assignedCoachName: FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          });
          ops++;
          if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
        }
        if (ops > 0) await wb.commit();
      }
      report.gym = true;
    }

    // ── Phone recovery index.
    const phoneKey = String(u.phone || "").replace(/\D/g, "");
    if (phoneKey) {
      const recRef = db.collection("accountRecovery").doc(phoneKey);
      const rec = await recRef.get();
      if (rec.exists && rec.data().uid === uid) {
        await recRef.delete();
        report.recovery = true;
      }
    }

    // ── Tombstone the profile (payments and orders keep resolving).
    if (snap.exists) {
      await ref.set({
        deleted: true,
        deletedAt: FieldValue.serverTimestamp(),
        deletedBy: context.auth.uid,
        isActive: false,
        _deletedName: `${u.firstName || ""} ${u.lastName || ""}`.trim(),
      }, { merge: true });
      report.userDoc = true;
    }

    // ── Sign-in gone: email and phone are free again.
    try {
      await getAuth().deleteUser(uid);
      report.auth = true;
    } catch (e) {
      if (!e || e.code !== "auth/user-not-found") {
        throw new functions.https.HttpsError("internal", "Auth delete failed: " + (e && e.message));
      }
    }

    console.log(`[superAdminDeleteUser] ${uid} by ${context.auth.uid}`, report);
    return { success: true, ...report };
  });

// ─── superAdminTransferPlayer ─────────────────────────────────────────────────
// Super admin only. Moves a player from their gym to another one — with their
// subscription (plan, dates, amounts, any freeze) exactly as it is, or without
// it (the new gym then sets one). Everything that ties a player to a gym moves
// in ONE batch, so a half-moved player can't happen:
//
//   users/{uid}                    gymId, gymCode, coach (new one or none)
//   gyms/{to}/members/{uid}        created from the player's record
//   gyms/{from}/members/{uid}      removed (the old gym's lists drop them)
//   gyms/{to}/memberEmails/{email} created; the old gym's entry removed
//   accountRecovery/{phoneKey}     points at the new gym
//   users/{uid}/appData/plan_prefs back to their own plan (the old gym's
//                                  coach can't follow them any more)
//   gyms/{from}/spotPresence/{uid} removed
//
// Plus a notification to the player and to the new gym's owner/admins, and a
// playerTransfers/{id} record of who moved whom, from where, to where.
//
// Payments already made stay on the old gym's books (each payment carries
// its own gymId); what is still owed (amountRemaining) moves with the player.
exports.superAdminTransferPlayer = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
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

    const uid = String((data && data.uid) || "").trim();
    const toGymId = String((data && data.toGymId) || "").trim();
    const coachUid = String((data && data.coachUid) || "").trim();
    const keepSub = !(data && data.keepSubscription === false);
    const note = String((data && data.note) || "").trim().slice(0, 300);
    if (!uid || !toGymId) {
      throw new functions.https.HttpsError("invalid-argument", "uid and toGymId required.");
    }

    const userRef = db.collection("users").doc(uid);
    const toGymRef = db.collection("gyms").doc(toGymId);
    const [uSnap, toSnap] = await Promise.all([userRef.get(), toGymRef.get()]);
    if (!uSnap.exists) {
      throw new functions.https.HttpsError("not-found", "اللاعب مش موجود.");
    }
    const u = uSnap.data();
    if (u.deleted === true || u.isDeleted === true) {
      throw new functions.https.HttpsError("failed-precondition", "هاد الحساب محذوف.");
    }
    if (String(u.role || "").toLowerCase() !== "player") {
      throw new functions.https.HttpsError("failed-precondition", "بس اللاعبين بينتقلوا بين الأندية من هون.");
    }
    if (!toSnap.exists) {
      throw new functions.https.HttpsError("not-found", "النادي الجديد مش موجود.");
    }
    const fromGymId = String(u.gymId || "").trim();
    if (fromGymId === toGymId) {
      throw new functions.https.HttpsError("failed-precondition", "اللاعب أصلاً بهاد النادي.");
    }
    const g = toSnap.data();
    const toGymCode = String(g.gymCode || g.code || toGymId);
    const toGymName = String(g.name || g.gymName || toGymId);
    let fromGymName = fromGymId;
    if (fromGymId) {
      const f = await db.collection("gyms").doc(fromGymId).get();
      if (f.exists) fromGymName = String(f.data().name || f.data().gymName || fromGymId);
    }

    // The new coach, if one was picked — must belong to the new gym.
    let coachName = "";
    if (coachUid) {
      const c = await db.collection("users").doc(coachUid).get();
      const cd = c.exists ? c.data() : {};
      const role = String(cd.role || "").toLowerCase();
      if (!c.exists || String(cd.gymId || "") !== toGymId ||
          !["coach", "admin", "owner"].includes(role)) {
        throw new functions.https.HttpsError("failed-precondition", "المدرب المختار مش من النادي الجديد.");
      }
      coachName = `${cd.firstName || ""} ${cd.lastName || ""}`.trim();
    }

    const email = String(u.email || "").trim().toLowerCase();
    const playerName = `${u.firstName || ""} ${u.lastName || ""}`.trim() || email;
    const nowTs = admin.firestore.Timestamp.now();

    const oldMemberRef = fromGymId
      ? db.collection("gyms").doc(fromGymId).collection("members").doc(uid) : null;
    const oldEmailRef = fromGymId && email
      ? db.collection("gyms").doc(fromGymId).collection("memberEmails").doc(email) : null;
    const presenceRef = fromGymId
      ? db.collection("gyms").doc(fromGymId).collection("spotPresence").doc(uid) : null;
    const prefsRef = userRef.collection("appData").doc("plan_prefs");
    const recKey = phoneKeyOf(u.phone || "") || String(u.phone || "").replace(/\D/g, "");
    const recRef = recKey ? db.collection("accountRecovery").doc(recKey) : null;

    const [oldMember, oldEmail, presence, prefs, rec] = await Promise.all([
      oldMemberRef ? oldMemberRef.get() : null,
      oldEmailRef ? oldEmailRef.get() : null,
      presenceRef ? presenceRef.get() : null,
      prefsRef.get(),
      recRef ? recRef.get() : null,
    ]);

    // ── The player's own record.
    const coachFields = coachUid
      ? { assignedCoachUid: coachUid, assignedCoachName: coachName }
      : { assignedCoachUid: FieldValue.delete(), assignedCoachName: FieldValue.delete() };
    const subReset = keepSub ? {} : {
      // Without the subscription: it ends now; the new gym sets the next one.
      subscriptionPlan: FieldValue.delete(),
      subscriptionStart: FieldValue.delete(),
      subscriptionEnd: nowTs,
      totalAmount: 0,
      amountPaid: 0,
      amountRemaining: 0,
      discountAmount: 0,
      isFrozen: false,
      frozenAt: FieldValue.delete(),
      freezeDays: FieldValue.delete(),
      freezeReason: FieldValue.delete(),
    };
    const userUpdate = {
      gymId: toGymId,
      gymCode: toGymCode,
      ...coachFields,
      ...subReset,
      transferredFrom: fromGymId || null,
      transferredAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };

    // ── The new gym's member row, built from the record (not copied from the
    // old gym's row, which can carry that gym's leftovers).
    const after = { ...u, ...(keepSub ? {} : {
      subscriptionEnd: nowTs, totalAmount: 0, amountPaid: 0, amountRemaining: 0, discountAmount: 0,
    }) };
    const pick = (k) => (after[k] === undefined || after[k] === null ? undefined : after[k]);
    const memberRow = {
      uid,
      email,
      gymId: toGymId,
      gymCode: toGymCode,
      role: "player",
      displayName: playerName,
      phone: u.phone || "",
      status: u.isActive === false ? "suspended" : "active",
      ...coachFields,
      joinedAt: FieldValue.serverTimestamp(),
      transferredFrom: fromGymId || null,
      updatedAt: FieldValue.serverTimestamp(),
    };
    for (const k of ["subscriptionPlan", "subscriptionStart", "subscriptionEnd", "totalAmount",
      "discountAmount", "amountPaid", "amountRemaining", "paymentMethod",
      "isFrozen", "freezeDays", "freezeReason"]) {
      if (k === "subscriptionPlan" && !keepSub) continue;
      if (k === "subscriptionStart" && !keepSub) continue;
      if (["isFrozen", "freezeDays", "freezeReason"].includes(k) && !keepSub) continue;
      const v = pick(k);
      if (v !== undefined) memberRow[k] = v;
    }

    const batch = db.batch();
    batch.update(userRef, userUpdate);
    batch.set(toGymRef.collection("members").doc(uid), memberRow, { merge: true });
    if (oldMember && oldMember.exists) batch.delete(oldMemberRef);

    if (email) {
      const old = oldEmail && oldEmail.exists ? oldEmail.data() : {};
      batch.set(toGymRef.collection("memberEmails").doc(email), {
        role: "player",
        status: "active",
        firstName: u.firstName || old.firstName || "",
        lastName: u.lastName || old.lastName || "",
        phone: u.phone || old.phone || "",
        gymCode: toGymCode,
        ...coachFields,
        addedBy: context.auth.uid,
        addedAt: FieldValue.serverTimestamp(),
        transferredFrom: fromGymId || null,
      }, { merge: true });
      if (oldEmail && oldEmail.exists) batch.delete(oldEmailRef);
    }

    if (rec && rec.exists && rec.data().uid === uid) {
      batch.update(recRef, { gymId: toGymId, updatedAt: FieldValue.serverTimestamp() });
    }
    if (prefs && prefs.exists) {
      batch.set(prefsRef, {
        source: "self",
        chosen: false,
        lockedByCoach: false,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
    if (presence && presence.exists) batch.delete(presenceRef);

    const endDate = keepSub && u.subscriptionEnd && typeof u.subscriptionEnd.toDate === "function"
      ? u.subscriptionEnd.toDate() : null;
    const endText = endDate ? endDate.toLocaleDateString("en-CA", { timeZone: "Asia/Amman" }) : "";

    batch.set(db.collection("playerTransfers").doc(), {
      uid,
      playerName,
      fromGymId: fromGymId || null,
      fromGymName,
      toGymId,
      toGymName,
      keepSubscription: keepSub,
      subscriptionEnd: keepSub ? (u.subscriptionEnd || null) : nowTs,
      amountRemaining: keepSub ? Number(u.amountRemaining) || 0 : 0,
      coachUid: coachUid || null,
      note,
      by: context.auth.uid,
      at: FieldValue.serverTimestamp(),
    });

    batch.set(userRef.collection("notifications").doc(), {
      title: "🏋️ انتقلت لنادي جديد",
      body: keepSub
        ? `صرت مسجّل بنادي ${toGymName}${endText ? `، واشتراكك مستمر لحد ${endText}` : ""}.`
        : `صرت مسجّل بنادي ${toGymName}. النادي رح يفعّلك اشتراك جديد.`,
      type: "gym_transfer",
      read: false,
      senderId: context.auth.uid,
      createdAt: FieldValue.serverTimestamp(),
    });

    await batch.commit();

    // Tell the new gym's owner/admins (best-effort, after the move is done).
    try {
      const staff = await db.collection("users")
        .where("gymId", "==", toGymId)
        .where("role", "in", ["owner", "admin"])
        .get();
      if (!staff.empty) {
        const nb = db.batch();
        for (const s of staff.docs) {
          nb.set(s.ref.collection("notifications").doc(), {
            title: "👋 لاعب انتقل لناديكم",
            body: keepSub
              ? `${playerName} انتقل من ${fromGymName || "نادي ثاني"}${endText ? ` باشتراك لحد ${endText}` : ""}.`
              : `${playerName} انتقل من ${fromGymName || "نادي ثاني"} — بحاجة لاشتراك جديد.`,
            type: "gym_transfer_in",
            read: false,
            senderId: context.auth.uid,
            createdAt: FieldValue.serverTimestamp(),
          });
        }
        await nb.commit();
      }
    } catch (e) {
      console.warn(`[superAdminTransferPlayer] staff notify failed: ${e.message}`);
    }

    console.log(`[superAdminTransferPlayer] ${uid} ${fromGymId} -> ${toGymId} keepSub=${keepSub} by ${context.auth.uid}`);
    return { success: true, fromGymId, toGymId, keepSubscription: keepSub };
  });
