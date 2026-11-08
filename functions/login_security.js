// Cloud Functions: login security. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const admin = require("firebase-admin");
const {
  DEVICE_TRANSFER_LIMIT,
  _authUpdateError,
  _deviceBindFields,
  _deviceEvent,
  _isPlayerAccount,
  _recentDeviceTransfers,
  normalizeEmailKey,
  phoneKeyOf,
} = require("./shared");


// ─── Login brute-force lockout ────────────────────────────────────────────────
// Tracks failed email/password sign-in attempts per email in
// /loginAttempts/{email} (Firestore rules deny ALL client access to this
// collection — only these Cloud Functions, via the Admin SDK, ever touch it).
//
// Both functions are intentionally callable WITHOUT context.auth: the whole
// point is to gate an attempt BEFORE the user has successfully signed in, so
// there is no auth token to check yet. This is safe because the functions
// only ever read/increment a per-email counter — they never expose or modify
// any other user data.
const MAX_LOGIN_ATTEMPTS = 5;
const LOGIN_LOCKOUT_MS = 15 * 60 * 1000; // 15 minutes

// Called by the client right before attempting sign-in.
exports.checkLoginLock = functions
  .runWith({ timeoutSeconds: 10 })
  .https.onCall(async (data) => {
    const email = normalizeEmailKey(data && data.email);
    if (!email) {
      throw new functions.https.HttpsError("invalid-argument", "Missing email");
    }

    const db = getFirestore();
    const doc = await db.collection("loginAttempts").doc(email).get();
    if (!doc.exists) {
      return { locked: false, attemptsRemaining: MAX_LOGIN_ATTEMPTS, lockedUntilMs: null };
    }

    const d = doc.data();
    const lockedUntilMs = d.lockedUntil ? d.lockedUntil.toMillis() : 0;
    if (lockedUntilMs > Date.now()) {
      return { locked: true, attemptsRemaining: 0, lockedUntilMs };
    }

    const count = d.count || 0;
    return {
      locked: false,
      attemptsRemaining: Math.max(0, MAX_LOGIN_ATTEMPTS - count),
      lockedUntilMs: null,
    };
  });

// Called by the client right after every sign-in attempt (success or failure).
exports.recordLoginResult = functions
  .runWith({ timeoutSeconds: 10 })
  .https.onCall(async (data) => {
    const email = normalizeEmailKey(data && data.email);
    const success = data && data.success === true;
    if (!email) {
      throw new functions.https.HttpsError("invalid-argument", "Missing email");
    }

    const db = getFirestore();
    const ref = db.collection("loginAttempts").doc(email);

    if (success) {
      await ref.set(
        { count: 0, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() },
        { merge: true }
      );
      return { locked: false, attemptsRemaining: MAX_LOGIN_ATTEMPTS, lockedUntilMs: null };
    }

    return db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const d = snap.exists ? snap.data() : {};
      const existingLockedUntilMs = d.lockedUntil ? d.lockedUntil.toMillis() : 0;

      // Already locked — don't extend the lock further, just report it.
      if (existingLockedUntilMs > Date.now()) {
        return { locked: true, attemptsRemaining: 0, lockedUntilMs: existingLockedUntilMs };
      }

      const newCount = (d.count || 0) + 1;
      if (newCount >= MAX_LOGIN_ATTEMPTS) {
        const lockedUntilMs = Date.now() + LOGIN_LOCKOUT_MS;
        tx.set(
          ref,
          {
            count: 0, // fresh window once the lock expires
            lockedUntil: new Date(lockedUntilMs),
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        return { locked: true, attemptsRemaining: 0, lockedUntilMs };
      }

      tx.set(
        ref,
        { count: newCount, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() },
        { merge: true }
      );
      return { locked: false, attemptsRemaining: MAX_LOGIN_ATTEMPTS - newCount, lockedUntilMs: null };
    });
  });

// ─── syncPhoneKey ─────────────────────────────────────────────────────────────
// Derives users/{uid}.phoneKey from users/{uid}.phone, server-side.
//
// WHY A TRIGGER AND NOT A FIELD THE CLIENT WRITES
// ───────────────────────────────────────────────
// Six client paths create or edit a player, and every one of them would have
// to remember to normalise the phone the same way. One that forgets does not
// error — it produces an account that cannot be recovered, silently, and the
// only symptom appears months later when somebody taps "forgot password".
//
// The server derives it instead. The client keeps writing `phone` exactly as
// it does today, and no path can miss this.
exports.syncPhoneKey = functions.firestore
  .document("users/{uid}")
  .onWrite(async (change, context) => {
    if (!change.after.exists) return null;
    const after = change.after.data() || {};
    const before = change.before.exists ? change.before.data() || {} : {};

    const want = phoneKeyOf(after.phone || "");
    const have = after.phoneKey || "";
    if (want === have) return null;

    // Guard against a write loop: this function writes phoneKey, which fires
    // it again. The equality check above already stops the second pass, and
    // this second check makes that explicit rather than incidental.
    if ((before.phone || "") === (after.phone || "") &&
        (before.phoneKey || "") !== have) {
      return null;
    }

    await change.after.ref.update({
      phoneKey: want || FieldValue.delete(),
    });
    console.log(`[syncPhoneKey] ${context.params.uid}: "${have}" -> "${want}"`);
    return null;
  });

// Masks an email for display during recovery: "mohammad@gmail.com" becomes
// "m*******d@gmail.com". Enough for somebody to recognise their own address
// and not enough to learn a stranger's.
function _maskEmail(email) {
  const at = String(email || "").indexOf("@");
  if (at < 1) return "";
  const local = email.slice(0, at);
  const domain = email.slice(at);
  if (local.length <= 2) return local[0] + "*" + domain;
  return local[0] + "*".repeat(Math.min(local.length - 2, 8)) + local.slice(-1) + domain;
}

// ─── resetPasswordViaPhone ────────────────────────────────────────────────────
// Called by ForgotPhoneScreen after the user has already completed real
// Firebase Phone Auth (signInWithCredential with a verified SMS code). We
// NEVER trust a client-supplied phone number — we only trust
// context.auth.token.phone_number, which Firebase Auth itself stamps onto the
// caller's ID token, so this cannot be spoofed by sending an arbitrary phone
// string in the request body.
//
// accountRecovery/{phoneKey} (phoneKey = digits-only phone) is maintained by
// admin/coach flows whenever a player's phone is set (see
// admin_repository.dart / coach_repository.dart) and maps a phone number to
// the Firebase Auth uid + email it belongs to.
exports.resetPasswordViaPhone = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Phone OTP required.");
    }

    const verifiedPhone = context.auth.token.phone_number;
    if (!verifiedPhone) {
      throw new functions.https.HttpsError("failed-precondition", "No verified phone number.");
    }

    const newPassword = String((data && data.newPassword) || "").trim();
    if (newPassword.length < 6) {
      throw new functions.https.HttpsError("invalid-argument", "Password must be at least 6 characters.");
    }

    // The device the recovery is happening on. Verifying the SMS OTP already
    // proved ownership of this account, so we auto-rebind the one-device lock
    // to THIS device (and clear any stale pending change request) — otherwise
    // the legitimate owner gets locked out of their own account right after a
    // password reset and would have to wait for super-admin approval.
    const deviceId = String((data && data.deviceId) || "").trim();

    const db = getFirestore();
    const key = phoneKeyOf(verifiedPhone);
    if (!key) {
      throw new functions.https.HttpsError("invalid-argument", "Unusable phone number.");
    }

    // ── Who owns this number? ────────────────────────────────────────────────
    //
    // THIS IS THE ACCOUNT-TAKEOVER FIX.
    //
    // It used to read accountRecovery/{key}.uid and reset whatever it found.
    // That document holds ONE uid, and 68 of 269 accounts in this gym share a
    // phone with somebody else — brothers on a father's number, a family on
    // one line. So the index pointed at whichever account wrote to it last,
    // and a member proving ownership of a shared number was silently handed
    // control of a RELATIVE'S account. It did not error. It succeeded, on the
    // wrong person, and nothing anywhere reported it.
    //
    // The users collection is the source of truth; accountRecovery was only
    // ever an index over it, and an index that can disagree with its source
    // is worse than no index. This function runs with admin privileges, so it
    // can ask the source directly — the client still cannot, which is why the
    // collection exists at all.
    const q = await db.collection("users").where("phoneKey", "==", key).get();
    const owners = q.docs
      .filter((d) => d.data().isDeleted !== true)
      .map((d) => ({ uid: d.id, ...d.data() }));

    if (owners.length === 0) {
      throw new functions.https.HttpsError("not-found", "No account linked to this phone number.");
    }

    // Shared number. Refuse to guess, and hand back enough for the caller to
    // ask the human which account is theirs — a first name and a masked
    // email. Never a full email: proving control of a phone must not turn
    // into a way to read the addresses of everyone else who shares it.
    const chosenUid = String((data && data.chosenUid) || "").trim();
    if (owners.length > 1 && !chosenUid) {
      return {
        success: false,
        needsChoice: true,
        candidates: owners.map((o) => ({
          uid: o.uid,
          name: [o.firstName, o.lastName].filter(Boolean).join(" ").trim() || "—",
          emailHint: _maskEmail(o.email || ""),
        })),
      };
    }

    let uid = owners[0].uid;
    if (chosenUid) {
      // The choice is validated against the set the SERVER computed. A uid
      // sent by the client is otherwise just a uid — accepting it unchecked
      // would rebuild the same takeover through the front door.
      if (!owners.some((o) => o.uid === chosenUid)) {
        throw new functions.https.HttpsError(
          "permission-denied",
          "That account is not on this phone number.",
        );
      }
      uid = chosenUid;
    }

    try {
      await admin.auth().updateUser(uid, { password: newPassword });
    } catch (e) {
      throw _authUpdateError(e, uid);
    }
    console.log(`[resetPasswordViaPhone] Password reset: uid=${uid} phone=${verifiedPhone}`);

    // The player just set their own password — any admin-visible
    // temporaryPassword on file is now stale (wrong) and must never be shown
    // again. Clear it so the admin panel correctly falls back to "no
    // password on file" instead of silently displaying an outdated value.
    try {
      const update = {
        temporaryPassword: FieldValue.delete(),
        temporaryPasswordSet: false,
        updatedAt: FieldValue.serverTimestamp(),
      };
      // Rebind the one-device lock to the recovering device — ownership was
      // just proven by the SMS code — the same move as a self-service
      // transfer (transferDevice), so it counts against the same monthly
      // allowance. Over the allowance the password is still reset, but the
      // device must be approved like any other (see the device screen).
      const owner = owners.find((o) => o.uid === uid) || {};
      const moveDevice = !!deviceId &&
        String(owner.boundDeviceId || "") !== deviceId &&
        (!_isPlayerAccount(owner) ||
          _recentDeviceTransfers(owner, Date.now()).length < DEVICE_TRANSFER_LIMIT);
      if (moveDevice) {
        Object.assign(update, _deviceBindFields(
          { id: deviceId, name: String((data && data.deviceName) || "").slice(0, 60),
            platform: String((data && data.platform) || "").slice(0, 12) },
          _isPlayerAccount(owner) && String(owner.boundDeviceId || "")
            ? [..._recentDeviceTransfers(owner, Date.now()), Date.now()]
            : null,
        ));
      }
      await db.collection("users").doc(uid).update(update);
      if (moveDevice && String(owner.boundDeviceId || "")) {
        await _deviceEvent(db.collection("users").doc(uid), {
          type: "recovered",
          deviceId,
          fromDeviceId: String(owner.boundDeviceId || ""),
          fromDeviceName: String((owner.boundDevice && owner.boundDevice.name) || ""),
        });
      }
    } catch (e) {
      console.warn("[resetPasswordViaPhone] post-reset cleanup skipped:", e.message);
    }

    const email = (owners.find((o) => o.uid === uid) || {}).email || "";
    return { success: true, email };
  });

// ─── syncMyAccountRecovery ─────────────────────────────────────────────────────
// Self-service phone-change sync. Profile edits (player/coach editing their
// OWN phone from Settings) write straight to /users/{uid} from the client,
// which always succeeds — but /accountRecovery/{phoneKey} is locked to
// admins/coaches only (firestore.rules: canManageGym()), so a plain player
// could never legally write their own new mapping there, leaving
// forgot-password-via-phone broken for the number they just switched to.
//
// Call this (no arguments needed) right after a successful profile save that
// touched the phone field. It trusts nothing from the client — it re-reads
// the caller's own /users/{uid} doc (via context.auth.uid) as the source of
// truth, deletes any accountRecovery entries that still point at this uid
// under a stale/old phone key, and writes/refreshes the entry for the
// current phone. Self-healing: safe to call any time, not just on change.
exports.syncMyAccountRecovery = functions
  .runWith({ timeoutSeconds: 30 })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in.");
    }
    const uid = context.auth.uid;
    const db = getFirestore();

    const userSnap = await db.collection("users").doc(uid).get();
    if (!userSnap.exists) {
      throw new functions.https.HttpsError("not-found", "User profile not found.");
    }
    const userData = userSnap.data();
    const rawPhone = String(userData.phone || "").trim();
    const email = String(userData.email || userData.authEmail || "")
      .trim()
      .toLowerCase();
    const gymId = userData.gymId || "";
    const role = userData.role || "";

    let normalizedPhone = null;
    let currentKey = null;
    if (rawPhone) {
      if (rawPhone.startsWith("+")) {
        normalizedPhone = rawPhone;
      } else {
        const digits = rawPhone.replace(/\D/g, "");
        normalizedPhone = digits.startsWith("0")
          ? "+962" + digits.substring(1)
          : digits.startsWith("962")
          ? "+" + digits
          : "+962" + digits;
      }
      currentKey = normalizedPhone.replace(/\D/g, "");
    }

    // Clean up any stale entries pointing at this uid under a different
    // (old) phone key.
    const existingForUid = await db
      .collection("accountRecovery")
      .where("uid", "==", uid)
      .get();

    const batch = db.batch();
    let deleted = 0;
    for (const doc of existingForUid.docs) {
      if (doc.id !== currentKey) {
        batch.delete(doc.ref);
        deleted++;
      }
    }

    let written = false;
    if (currentKey) {
      const targetRef = db.collection("accountRecovery").doc(currentKey);
      const targetSnap = await targetRef.get();
      if (targetSnap.exists && targetSnap.data().uid !== uid) {
        throw new functions.https.HttpsError(
          "already-exists",
          "This phone number is already linked to another account."
        );
      }
      batch.set(
        targetRef,
        {
          uid,
          email,
          phone: normalizedPhone,
          gymId,
          role,
          updatedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
      written = true;
    }

    await batch.commit();
    console.log(
      `[syncMyAccountRecovery] uid=${uid} key=${currentKey} deleted=${deleted} written=${written}`
    );
    return { success: true, deleted, written };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    MAX_LOGIN_ATTEMPTS,
    LOGIN_LOCKOUT_MS,
    _maskEmail,
  },
});
