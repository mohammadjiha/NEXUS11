// Cloud Functions: login security. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const admin = require("firebase-admin");
const {
  freshPhoneAuthentication,
  recoveryOwner,
  validNewPassword,
} = require("./auth_security");
const {
  DEVICE_TRANSFER_LIMIT,
  _authUpdateError,
  _deviceBindFields,
  _deviceEvent,
  _isPlayerAccount,
  _recentDeviceTransfers,
  phoneKeyOf,
} = require("./shared");
const { MAIL_SECRETS } = require("./mailer");
const { notifyAccount } = require("./notices");

// Enrollment is opt-in during rollout. Once enrolled, Firebase itself blocks
// first-factor sign-in until the resolver accepts the second factor.
exports.finalizeNativeMfaEnrollment = functions.runWith({ timeoutSeconds: 30 })
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const user = await getAuth().getUser(context.auth.uid);
    // Nothing here grants access: it only removes a phone sign-in that would
    // skip the second factor. So it never refuses. An account Firebase shows
    // with no enrolled factor (even though this session's token says it
    // passed one) has nothing to tidy; refusing it used to lock the user on
    // "token: failed-precondition". The email's verified flag is not asked
    // for either: it can turn false after enrollment.
    if (!user.multiFactor?.enrolledFactors?.length) {
      functions.logger.warn("finalizeNativeMfaEnrollment: no enrolled factor", {
        uid: user.uid,
        tokenSecondFactor: context.auth.token?.firebase?.sign_in_second_factor || null,
        emailVerified: user.emailVerified,
      });
      return { success: true, needsReauthentication: false };
    }
    // A primary phone provider would allow SMS-only sign-in to bypass MFA.
    // Remove it only after Firebase confirms successful factor enrollment.
    const removedPrimaryPhone = user.providerData.some(
      (provider) => provider.providerId === "phone",
    );
    if (removedPrimaryPhone) {
      await getAuth().updateUser(user.uid, { providersToUnlink: ["phone"] });
      await getAuth().revokeRefreshTokens(user.uid);
    }
    return { success: true, needsReauthentication: removedPrimaryPhone };
  });

// Compatibility endpoints for older clients. Never accept client-reported
// failures/successes as an account-wide security decision: an unauthenticated
// caller could lock another user out or clear their counter. Firebase Auth
// enforces credential throttling at the actual authentication endpoint.
const legacyLoginStatus = () => ({
  locked: false,
  attemptsRemaining: 5,
  lockedUntilMs: null,
});
exports.checkLoginLock = functions.runWith({ timeoutSeconds: 10 })
  .https.onCall(legacyLoginStatus);
exports.recordLoginResult = functions.runWith({ timeoutSeconds: 10 })
  .https.onCall(legacyLoginStatus);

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

    // A phone changed by staff (not stamped by this write) is no longer the
    // user's own unverified entry: drop the old stamp so recovery trusts it.
    const stampMs = (t) => (t && typeof t.toMillis === "function" ? t.toMillis() : null);
    if ((before.phone || "") !== (after.phone || "") && after.phoneSelfSetAt &&
        stampMs(after.phoneSelfSetAt) === stampMs(before.phoneSelfSetAt)) {
      await change.after.ref.update({ phoneSelfSetAt: FieldValue.delete() });
    }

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
  .runWith({ timeoutSeconds: 30, secrets: MAIL_SECRETS })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Phone OTP required.");
    }

    if (!freshPhoneAuthentication(context.auth.token)) {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Verify a new SMS code to recover your account.",
      );
    }
    const verifiedPhone = context.auth.token.phone_number;
    if (!verifiedPhone) {
      throw new functions.https.HttpsError("failed-precondition", "No verified phone number.");
    }

    const newPassword = data && data.newPassword;
    if (!validNewPassword(newPassword)) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "Password must be at least 8 characters.",
      );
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
    const listed = q.docs
      .filter((d) => d.data().isDeleted !== true)
      .map((d) => ({ ...d.data(), uid: d.id }));
    // A number the user typed on their own account (phoneSelfSetAt) counts
    // only when that same account has verified it by SMS. Otherwise anyone
    // with a moment on an account could put their own number on it and
    // keep a way back in, or put someone else's number on theirs to block
    // that person's recovery.
    const owners = [];
    for (const o of listed) {
      if (!o.phoneSelfSetAt) { owners.push(o); continue; }
      try {
        const au = await admin.auth().getUser(o.uid);
        if (au.phoneNumber && au.phoneNumber === verifiedPhone) owners.push(o);
      } catch (_) { /* no Auth account: not an owner */ }
    }

    if (owners.length === 0) {
      throw new functions.https.HttpsError("not-found", "No account linked to this phone number.");
    }

    const ownerForRecovery = recoveryOwner(owners);
    if (!ownerForRecovery) {
      // Do not select an account from a shared number or expose its owners.
      return { success: false, needsSupport: true };
    }
    const uid = ownerForRecovery.uid;

    // SMS recovery is allowed for MFA accounts only through an enrolled
    // phone factor. Password recovery never removes or replaces that factor.
    const authOwner = await admin.auth().getUser(uid);
    const factors = authOwner.multiFactor?.enrolledFactors || [];
    if (factors.length && !factors.some(factor =>
      factor.factorId === "phone" && factor.phoneNumber === verifiedPhone)) {
      return { success: false, needsSupport: true };
    }

    // Consume this exact phone authentication once, atomically across calls.
    // The key is derived only from signed claims, never a caller nonce.
    const proofKey = require("crypto").createHash("sha256")
      .update(`${context.auth.uid}:${context.auth.token.auth_time}`).digest("hex");
    const proofRef = db.collection("usedRecoveryProofs").doc(proofKey);
    await db.runTransaction(async (transaction) => {
      const proof = await transaction.get(proofRef);
      if (proof.exists) {
        throw new functions.https.HttpsError(
          "failed-precondition",
          "Verify a new SMS code to recover your account.",
        );
      }
      transaction.create(proofRef, {
        uid,
        createdAt: FieldValue.serverTimestamp(),
        expiresAt: new Date(Date.now() + 24 * 60 * 60 * 1000),
      });
    });

    try {
      await admin.auth().updateUser(uid, { password: newPassword });
      await admin.auth().revokeRefreshTokens(uid);
    } catch (e) {
      throw _authUpdateError(e, uid);
    }
    console.log(`[resetPasswordViaPhone] Password reset: uid=${uid}`);
    try {
      await notifyAccount(uid, "password_changed", {
        device: String((data && data.platform) || ""),
      });
    } catch (e) {
      console.warn("[resetPasswordViaPhone] notice skipped:", e.message);
    }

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

    // The staff screens show users/{uid}/credentials/current; it holds the
    // password staff set earlier, which stopped working just now.
    try {
      await db.collection("users").doc(uid)
        .collection("credentials").doc("current").delete();
    } catch (e) {
      console.warn("[resetPasswordViaPhone] stored password not cleared:", e.message);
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
