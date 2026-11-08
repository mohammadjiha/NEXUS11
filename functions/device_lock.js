// Cloud Functions: device lock. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const admin = require("firebase-admin");
const {
  DEVICE_TRANSFER_LIMIT,
  DEVICE_TRANSFER_WINDOW_MS,
  _deviceBindFields,
  _deviceEvent,
  _isPlayerAccount,
  _isSuperAdminRole,
  _recentDeviceTransfers,
  _tsToMs,
  normalizePhone,
  phoneKeyOf,
} = require("./shared");

// ════════════════════════════════════════════════════════════════════════════
// One-device lock (players only)
// ════════════════════════════════════════════════════════════════════════════
//
// A player's account is used on ONE phone at a time, so a membership can't be
// handed around. Super admin, gym staff and kitchens are never locked — they
// legitimately use a phone and a tablet.
//
// It used to live entirely in the app: the sign-in screen compared the phone's
// id with users/{uid}.boundDeviceId and signed a mismatch back out. Three
// holes: Google and Apple sign-in never ran the check; it only ran AT sign-in,
// so a phone that was already in stayed in for ever (also after an approved
// move — two phones on one account); and the router let the player in before
// the check answered, then threw them out with no reason given.
//
// Now the server decides and the app follows a live flag:
//   deviceCheckIn         every session — binds the first phone, otherwise
//                         just reports; never signs anyone out.
//   startDeviceTransfer   the self-service SMS move — switched OFF
//   + transferDevice      (DEVICE_SELF_TRANSFER): refused, kept so an older
//                         app gets a clear answer.
//   requestDeviceApproval «ابعت طلب لـ NEXUS»: the super admins are told.
//   decideDeviceRequest   approve / reject — the super admin only.
//   deviceResetBinding    unbind (super admin only); the next phone to open
//                         the account owns it.
// The phone that is no longer bound sees the block screen at once (the app
// watches boundDeviceId), so there is never more than one phone in.
//
// On users/{uid} — written here only; firestore.rules lets no client write
// any of these (the old self-written request fields and first-bind clause
// are closed; an app build from before this cannot file a request any more and
// should be force-updated). Requests an older build filed earlier may carry no
// pendingDevice name — the panels show the id.
// Fields:
//   boundDeviceId, boundDevice {id,name,platform,since},
//   pendingDeviceId, pendingDevice {id,name,platform,at}, deviceChangeRequested,
//   deviceChangeRequestedAt, deviceRequestStatus 'pending'|'approved'|'rejected',
//   deviceRequestDeviceId, deviceRequestDecidedAt, deviceRequestDecidedBy,
//   deviceTransfers [ms…] (self-service moves, last 30 days),
//   deviceTransferChallenge {deviceId, atMs}.
// History: users/{uid}/deviceEvents/{id} {type, deviceId, deviceName, platform,
//   fromDeviceId, fromDeviceName, byUid, byName, byRole, at} — read by the
//   player, their gym's admins and the super admin; written only here.
//
// Limit worth knowing: the device id comes from the phone, so a modified app
// can lie about it. What the server guarantees is that the account is bound to
// one id at a time and moves only through these doors; an honest app on a
// second phone is shut out immediately.

// The owner's call: a player may NOT move their account to a new phone by
// themselves — the only way is «ابعت طلب لـ NEXUS», decided by the super
// admin. Older apps still calling start/transferDevice are refused.
const DEVICE_SELF_TRANSFER = false;
const DEVICE_CHALLENGE_MAX_AGE_MS = 5 * 60 * 1000;

/// The device the app says it is: id (required for anything to happen), a
/// readable name ("Samsung SM-S918B", "iPhone 15 Pro") and the platform.
function _deviceFromCall(data) {
  const s = (v, max) => String(v == null ? "" : v).trim().slice(0, max);
  const platform = s(data && data.platform, 12).toLowerCase();
  return {
    id: s(data && data.deviceId, 200),
    name: s(data && data.deviceName, 60),
    platform: platform === "android" || platform === "ios" ? platform : "",
  };
}

async function _deviceLockEnabled(db) {
  try {
    const snap = await db.collection("config").doc("security").get();
    return snap.exists && snap.data().deviceLockEnabled === true;
  } catch (e) {
    // Fail open, like the app always has: a read error must never lock a
    // paying member out.
    console.warn("[device] config read failed, treating lock as off:", e.message);
    return false;
  }
}

function _personName(u) {
  return [u && u.firstName, u && u.lastName].filter(Boolean).join(" ").trim() ||
    String((u && u.email) || "");
}

/// What the device screen needs, for the device that asked.
function _deviceStatusFor(u, dev, lockOn, now) {
  const bound = String(u.boundDeviceId || "").trim();
  const recent = _recentDeviceTransfers(u, now);
  const transfersLeft = Math.max(0, DEVICE_TRANSFER_LIMIT - recent.length);
  let status = "ok";
  if (!lockOn) status = "off";
  else if (!_isPlayerAccount(u)) status = "exempt";
  else if (dev.id && bound && bound !== dev.id) status = "locked";
  const bd = u.boundDevice || {};
  return {
    status,
    boundDeviceName: String(bd.name || ""),
    boundDevicePlatform: String(bd.platform || ""),
    // Moving the account yourself (an SMS code) is switched off: a new phone
    // goes only through a request NEXUS approves (DEVICE_SELF_TRANSFER).
    selfTransfer: DEVICE_SELF_TRANSFER,
    transfersLeft: DEVICE_SELF_TRANSFER ? transfersLeft : 0,
    transferLimit: DEVICE_TRANSFER_LIMIT,
    nextTransferAtMs: !DEVICE_SELF_TRANSFER || transfersLeft > 0 ? 0 : recent[0] + DEVICE_TRANSFER_WINDOW_MS,
    hasPhone: !!phoneKeyOf(u.phone || ""),
  };
}

function _requireDevice(dev) {
  if (!dev.id) {
    throw new functions.https.HttpsError("invalid-argument", "DEVICE_UNKNOWN");
  }
}

// ─── deviceCheckIn ───────────────────────────────────────────────────────────
exports.deviceCheckIn = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const ref = db.collection("users").doc(context.auth.uid);
    const dev = _deviceFromCall(data);
    const lockOn = await _deviceLockEnabled(db);

    let boundNow = false;
    const u = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists) return null;
      const cur = snap.data();
      if (!lockOn || !_isPlayerAccount(cur) || !dev.id) return cur;
      const bound = String(cur.boundDeviceId || "").trim();
      if (!bound) {
        // The first phone to open the account owns it.
        tx.update(ref, _deviceBindFields(dev, null));
        boundNow = true;
        return { ...cur, boundDeviceId: dev.id, boundDevice: { name: dev.name, platform: dev.platform } };
      }
      // Accounts bound by the old app have an id and no name — fill it in
      // the first time that phone checks in, so the panels can say what it is.
      if (bound === dev.id && dev.name && !(cur.boundDevice && cur.boundDevice.name)) {
        tx.update(ref, {
          boundDevice: { id: dev.id, name: dev.name, platform: dev.platform, since: FieldValue.serverTimestamp() },
        });
      }
      return cur;
    });
    if (!u) return { status: "ok" };
    if (boundNow) {
      await _deviceEvent(ref, { type: "bound", deviceId: dev.id, deviceName: dev.name, platform: dev.platform });
    }
    return _deviceStatusFor(u, dev, lockOn, Date.now());
  });

// ─── startDeviceTransfer ─────────────────────────────────────────────────────
// Step 1 of the self-service move. The account's number is detached from its
// Firebase sign-in, and the time is written down for this device. The app then
// sends the SMS to that number and links it back with the code
// (User.updatePhoneNumber) — which Firebase only allows with a valid code. So
// in step 2 "the number is linked again" proves the code was entered after
// step 1, without trusting anything the app says.
exports.startDeviceTransfer = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    if (!DEVICE_SELF_TRANSFER) {
      throw new functions.https.HttpsError("failed-precondition", "SELF_TRANSFER_OFF");
    }
    const uid = context.auth.uid;
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const dev = _deviceFromCall(data);
    _requireDevice(dev);
    const now = Date.now();
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No profile.");
    const u = snap.data();
    const lockOn = await _deviceLockEnabled(db);
    const view = _deviceStatusFor(u, dev, lockOn, now);
    if (view.status !== "locked") return view;
    if (!view.hasPhone) {
      throw new functions.https.HttpsError("failed-precondition", "NO_PHONE");
    }
    if (view.transfersLeft <= 0) {
      throw new functions.https.HttpsError("resource-exhausted", "TRANSFER_LIMIT");
    }

    // A second tap within a minute reuses the running challenge instead of
    // detaching the number again.
    const ch = u.deviceTransferChallenge || {};
    if (ch.deviceId === dev.id && now - _tsToMs(ch.atMs) < 60 * 1000) {
      return { ...view, phone: normalizePhone(u.phone) };
    }

    try {
      const authUser = await admin.auth().getUser(uid);
      if (authUser.phoneNumber) {
        await admin.auth().updateUser(uid, { phoneNumber: null });
      }
    } catch (e) {
      console.error("[startDeviceTransfer] could not detach the number:", e.message);
      throw new functions.https.HttpsError("internal", "TRANSFER_START_FAILED");
    }
    await ref.update({ deviceTransferChallenge: { deviceId: dev.id, atMs: now } });
    return { ...view, phone: normalizePhone(u.phone) };
  });

// ─── transferDevice ──────────────────────────────────────────────────────────
exports.transferDevice = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    if (!DEVICE_SELF_TRANSFER) {
      throw new functions.https.HttpsError("failed-precondition", "SELF_TRANSFER_OFF");
    }
    const uid = context.auth.uid;
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const dev = _deviceFromCall(data);
    _requireDevice(dev);
    const lockOn = await _deviceLockEnabled(db);

    const first = await ref.get();
    if (!first.exists) throw new functions.https.HttpsError("not-found", "No profile.");
    const u0 = first.data();
    const now = Date.now();
    if (_deviceStatusFor(u0, dev, lockOn, now).status !== "locked") {
      return _deviceStatusFor(u0, dev, lockOn, now);
    }

    // The proof: a challenge for THIS device from the last five minutes, and
    // the account's number linked to the sign-in again since then.
    const ch = u0.deviceTransferChallenge || {};
    if (ch.deviceId !== dev.id || now - _tsToMs(ch.atMs) > DEVICE_CHALLENGE_MAX_AGE_MS) {
      throw new functions.https.HttpsError("failed-precondition", "NEEDS_SMS");
    }
    let linked = "";
    try {
      linked = (await admin.auth().getUser(uid)).phoneNumber || "";
    } catch (e) {
      throw new functions.https.HttpsError("internal", "AUTH_READ_FAILED");
    }
    const want = phoneKeyOf(u0.phone || "");
    if (!want || phoneKeyOf(linked) !== want) {
      throw new functions.https.HttpsError("failed-precondition", "NEEDS_SMS");
    }

    let from = { id: "", name: "" };
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const u = snap.data() || {};
      const recent = _recentDeviceTransfers(u, now);
      if (recent.length >= DEVICE_TRANSFER_LIMIT) {
        throw new functions.https.HttpsError("resource-exhausted", "TRANSFER_LIMIT");
      }
      from = {
        id: String(u.boundDeviceId || ""),
        name: String((u.boundDevice && u.boundDevice.name) || ""),
      };
      tx.update(ref, {
        ..._deviceBindFields(dev, [...recent, now]),
        deviceRequestStatus: FieldValue.delete(),
        deviceRequestDeviceId: FieldValue.delete(),
      });
    });
    await _deviceEvent(ref, {
      type: "transferred",
      deviceId: dev.id,
      deviceName: dev.name,
      platform: dev.platform,
      fromDeviceId: from.id,
      fromDeviceName: from.name,
      byUid: uid,
    });
    console.log(`[transferDevice] ${uid}: ${from.id} -> ${dev.id}`);
    const after = (await ref.get()).data() || {};
    return _deviceStatusFor(after, dev, lockOn, Date.now());
  });

// ─── requestDeviceApproval ───────────────────────────────────────────────────
exports.requestDeviceApproval = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const dev = _deviceFromCall(data);
    _requireDevice(dev);
    const lockOn = await _deviceLockEnabled(db);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No profile.");
    const u = snap.data();
    const view = _deviceStatusFor(u, dev, lockOn, Date.now());
    if (view.status !== "locked") return view;

    // Asking again from the same phone changes nothing and pings nobody.
    if (u.deviceChangeRequested === true && String(u.pendingDeviceId || "") === dev.id) {
      return view;
    }

    await ref.update({
      pendingDeviceId: dev.id,
      pendingDevice: {
        id: dev.id,
        name: dev.name,
        platform: dev.platform,
        at: FieldValue.serverTimestamp(),
      },
      deviceChangeRequested: true,
      deviceChangeRequestedAt: FieldValue.serverTimestamp(),
      deviceRequestStatus: "pending",
      deviceRequestDeviceId: dev.id,
      deviceRequestDecidedAt: FieldValue.delete(),
      deviceRequestDecidedBy: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await _deviceEvent(ref, {
      type: "requested",
      deviceId: dev.id,
      deviceName: dev.name,
      platform: dev.platform,
      byUid: uid,
    });

    // The request goes to NEXUS: the super admins decide (a push to their
    // phones too — onNotificationCreated). The gym is not asked.
    try {
      const q = await db.collection("users")
        .where("role", "in", ["super_admin", "SuperAdmin", "superadmin"])
        .get();
      const who = _personName(u) || "لاعب";
      let gymName = "";
      const gymId = String(u.gymId || "").trim();
      if (gymId) {
        try {
          gymName = String(((await db.collection("gyms").doc(gymId).get()).data() || {}).name || "");
        } catch (_) { /* the name is only for the text */ }
      }
      const from = String((u.boundDevice && u.boundDevice.name) || "");
      await Promise.all(q.docs.map((d) =>
        db.collection("users").doc(d.id).collection("notifications").add({
          title: "📱 طلب تغيير جهاز",
          body: `${who}${gymName ? ` (${gymName})` : ""} بدّه ينقل حسابه` +
            `${from ? ` من ${from}` : ""} إلى ${dev.name || "جهاز جديد"}. اقبل أو ارفض.`,
          type: "device_request",
          route: "/super_admin",
          targetUid: uid,
          read: false,
          createdAt: FieldValue.serverTimestamp(),
        })));
    } catch (e) {
      console.warn("[requestDeviceApproval] approvers not notified:", e.message);
    }

    return _deviceStatusFor((await ref.get()).data() || {}, dev, lockOn, Date.now());
  });

/// The caller may decide on [target]'s device: the super admin, or an
/// admin/owner of the same gym. Returns the caller's profile.
async function _assertDeviceApprover(db, callerUid, target) {
  const callerSnap = await db.collection("users").doc(callerUid).get();
  const c = callerSnap.exists ? callerSnap.data() : {};
  // NEXUS decides a player's phone — not the gym ([target] kept for the
  // signature; a gym's own admin could approve their gym's players before).
  if (_isSuperAdminRole(c.role || "")) return c;
  throw new functions.https.HttpsError("permission-denied", "NOT_ALLOWED");
}

// ─── decideDeviceRequest ─────────────────────────────────────────────────────
exports.decideDeviceRequest = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = String((data && data.uid) || "").trim();
    const approve = data && data.approve === true;
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No such user.");
    const t = snap.data();
    const caller = await _assertDeviceApprover(db, context.auth.uid, t);

    const pendingId = String(t.pendingDeviceId || "").trim();
    if (t.deviceChangeRequested !== true || !pendingId) {
      throw new functions.https.HttpsError("failed-precondition", "NO_REQUEST");
    }
    const pd = t.pendingDevice || {};
    const byName = _personName(caller);
    const decided = {
      deviceRequestStatus: approve ? "approved" : "rejected",
      deviceRequestDeviceId: pendingId,
      deviceRequestDecidedAt: FieldValue.serverTimestamp(),
      deviceRequestDecidedBy: byName,
    };
    if (approve) {
      await ref.update({
        ..._deviceBindFields(
          { id: pendingId, name: String(pd.name || ""), platform: String(pd.platform || "") },
          null,
        ),
        ...decided,
      });
    } else {
      await ref.update({
        pendingDeviceId: FieldValue.delete(),
        pendingDevice: FieldValue.delete(),
        deviceChangeRequested: false,
        deviceChangeRequestedAt: FieldValue.delete(),
        updatedAt: FieldValue.serverTimestamp(),
        ...decided,
      });
    }
    await _deviceEvent(ref, {
      type: approve ? "approved" : "rejected",
      deviceId: pendingId,
      deviceName: String(pd.name || ""),
      platform: String(pd.platform || ""),
      fromDeviceId: String(t.boundDeviceId || ""),
      fromDeviceName: String((t.boundDevice && t.boundDevice.name) || ""),
      byUid: context.auth.uid,
      byName,
      byRole: String(caller.role || ""),
    });
    try {
      await ref.collection("notifications").add({
        title: approve ? "✅ انقبل جهازك الجديد" : "📱 انرفض طلب تغيير الجهاز",
        body: approve
          ? `صار حسابك على ${pd.name || "الجهاز الجديد"}. افتح التطبيق وكمّل.`
          : "حسابك ضل على جهازك القديم. تواصل مع النادي إذا في غلط.",
        type: "device_request",
        route: "/dashboard",
        read: false,
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (e) {
      console.warn("[decideDeviceRequest] player not notified:", e.message);
    }
    console.log(`[decideDeviceRequest] ${uid} ${approve ? "approved" : "rejected"} by ${context.auth.uid}`);
    return { success: true };
  });

// ─── deviceResetBinding ──────────────────────────────────────────────────────
exports.deviceResetBinding = functions
  .runWith({ timeoutSeconds: 20 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = String((data && data.uid) || "").trim();
    if (!uid) throw new functions.https.HttpsError("invalid-argument", "uid required.");
    const db = getFirestore();
    const ref = db.collection("users").doc(uid);
    const snap = await ref.get();
    if (!snap.exists) throw new functions.https.HttpsError("not-found", "No such user.");
    const t = snap.data();
    const caller = await _assertDeviceApprover(db, context.auth.uid, t);
    await ref.update({
      boundDeviceId: FieldValue.delete(),
      boundDevice: FieldValue.delete(),
      pendingDeviceId: FieldValue.delete(),
      pendingDevice: FieldValue.delete(),
      deviceChangeRequested: false,
      deviceChangeRequestedAt: FieldValue.delete(),
      deviceRequestStatus: FieldValue.delete(),
      deviceRequestDeviceId: FieldValue.delete(),
      deviceTransferChallenge: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    await _deviceEvent(ref, {
      type: "reset",
      fromDeviceId: String(t.boundDeviceId || ""),
      fromDeviceName: String((t.boundDevice && t.boundDevice.name) || ""),
      byUid: context.auth.uid,
      byName: _personName(caller),
      byRole: String(caller.role || ""),
    });
    return { success: true };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    DEVICE_SELF_TRANSFER,
    DEVICE_CHALLENGE_MAX_AGE_MS,
    _deviceFromCall,
    _deviceLockEnabled,
    _personName,
    _deviceStatusFor,
    _requireDevice,
    _assertDeviceApprover,
  },
});
