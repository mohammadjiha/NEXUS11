// Cloud Functions: accounts. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const admin = require("firebase-admin");
const {
  _assertCanManageGym,
  _authUpdateError,
  _isSuperAdminRole,
} = require("./shared");
const { MAIL_SECRETS } = require("./mailer");
const { notifyAccount } = require("./notices");


// ─── updatePlayerPassword ─────────────────────────────────────────────────────
// Called by Admin to change a player's Firebase Auth password.
// Only gym admins/coaches of that gym (or super admin) may call this.
exports.updatePlayerPassword = functions
  .runWith({ timeoutSeconds: 30, secrets: MAIL_SECRETS })
  .https.onCall(async (data, context) => {
    const { targetUid, newPassword, callerUid } = data;
    // Default true to preserve old behavior for existing callers that don't
    // pass this — the "quick random-generate" reset flow SHOULD still force
    // the player to pick their own password on next login. Only the "admin
    // types a specific final password" flow passes temporary:false.
    const isTemporary = data && data.temporary === false ? false : true;

    if (!targetUid || !newPassword || newPassword.length < 6) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "targetUid and newPassword (min 6 chars) are required"
      );
    }
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Must be signed in");
    }

    const db = getFirestore();

    // Verify caller has permission: must be admin/coach of same gym OR super admin
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    if (!callerDoc.exists) {
      throw new functions.https.HttpsError("permission-denied", "Caller not found");
    }
    const callerData = callerDoc.data();
    const callerRole = (callerData.role || '').toLowerCase();

    // Players cannot change other users' passwords
    if (callerRole === 'player') {
      throw new functions.https.HttpsError("permission-denied", "Players cannot change passwords");
    }

    // Non-super-admins can only change passwords of users in their own gym.
    // _isSuperAdminRole() handles both 'super_admin' and 'SuperAdmin' (see
    // its definition below) — a plain callerRole === 'super_admin' check
    // here missed the real bootstrap super-admin account entirely, which
    // silently forced the "same gym" restriction onto super admin calls.
    if (!_isSuperAdminRole(callerData.role)) {
      // Only gym staff reset passwords, and only inside a real gym. A
      // gymless caller (a meal kitchen) used to pass the same-gym check
      // against any other gymless account — another kitchen, or the
      // bootstrap super admin — because undefined === undefined.
      if (!["owner", "admin", "coach"].includes(callerRole) ||
          typeof callerData.gymId !== "string" || !callerData.gymId) {
        throw new functions.https.HttpsError("permission-denied", "Not allowed");
      }
      const targetDoc = await db.collection("users").doc(targetUid).get();
      if (!targetDoc.exists) {
        throw new functions.https.HttpsError("not-found", "Target user not found");
      }
      const targetData = targetDoc.data();
      if (_isSuperAdminRole(targetData.role) ||
          (targetData.role || "").toLowerCase() === "vendor") {
        throw new functions.https.HttpsError("permission-denied", "Not allowed");
      }
      if (targetData.gymId !== callerData.gymId) {
        throw new functions.https.HttpsError("permission-denied", "Different gym");
      }

      // Privilege-escalation guard: a coach may ONLY reset a player's
      // password — never an admin's, owner's, another coach's, or a super
      // admin's. Without this a coach could point targetUid at the gym
      // owner's account, reset its password, and log in as owner (full
      // takeover). Admin/owner callers keep the broader reach they already
      // had (they can reset players and coaches in their own gym), so this
      // restriction is scoped to callerRole === 'coach' only.
      const targetRole = (targetData.role || '').toLowerCase();
      if (callerRole === 'coach' && targetRole !== 'player') {
        throw new functions.https.HttpsError(
          "permission-denied",
          "Coaches can only reset player passwords"
        );
      }
    }

    // Update Firebase Auth password via Admin SDK
    console.log(`[updatePlayerPassword] Updating auth for uid=${targetUid}, pwLen=${newPassword.length}`);
    try {
      await admin.auth().updateUser(targetUid, { password: newPassword });

      // While resetting, also repair a bad login email (Arabic/@gym-/uXXXX@…)
      // so the login email matches the clean displayed one. No-op if good.
      try {
        const td = (await db.collection("users").doc(targetUid).get()).data() || {};
        await _repairOnePlayer(db, targetUid, td);
      } catch (e) {
        console.warn("[updatePlayerPassword] email repair skipped:", e.message);
      }

      const updatedUser = await admin.auth().getUser(targetUid);
      console.log(`[updatePlayerPassword] ✅ Auth updated for uid=${targetUid}, email=${updatedUser.email}`);

      // Plaintext temp password lives ONLY in the locked-down
      // users/{uid}/credentials/current subcollection — never on the main
      // user doc, which is bulk-read by every staff member via the player-list
      // query. Writing it to the main doc (as this used to) leaked it to the
      // whole gym staff and undid the deliberate isolation set up by
      // coach_repository.addPlayer(). This matches exactly how addPlayer()
      // seeds the credential, and is the same doc change_password_screen.dart
      // deletes once the player picks a real password.
      await db.collection("users").doc(targetUid)
        .collection("credentials").doc("current")
        .set({
          password: newPassword,
          setAt: FieldValue.serverTimestamp(),
          setBy: context.auth.uid,
        });

      // Main user doc: only the non-sensitive flags + email. temporaryPasswordSet
      // controls whether the router forces the player into /change_password on
      // next login — only true for the "quick random password" reset flow. When
      // the admin deliberately types a specific password (temporary:false), it
      // should just work at login, no forced follow-up change that would
      // silently overwrite what the admin set. temporaryPassword is explicitly
      // DELETED here to purge any plaintext value written by older builds.
      await db.collection("users").doc(targetUid).update({
        temporaryPassword: FieldValue.delete(),
        temporaryPasswordSet: isTemporary,
        email: updatedUser.email,
        authEmail: updatedUser.email,   // the real Firebase Auth login email
        updatedAt: FieldValue.serverTimestamp(),
      });

      // Tell the account's owner, by email, who changed it. Best effort.
      try {
        await notifyAccount(targetUid, "password_set_by_staff", { byRole: callerRole });
      } catch (e) {
        console.warn("[updatePlayerPassword] notice skipped:", e.message);
      }

      return { success: true, uid: targetUid, authEmail: updatedUser.email };
    } catch (authErr) {
      console.error(`[updatePlayerPassword] ❌ Auth update failed:`, authErr.code, authErr.message);
      throw _authUpdateError(authErr, targetUid);
    }
  });

// ════════════════════════════════════════════════════════════════════════════
// Player email repair — fixes old/bad auto-generated emails (Arabic, .nexus,
// uXXXX@, @gym-…) by changing the real Firebase Auth login email to a clean
// transliterated firstname.lastname.xxxx@gmail.com, and syncing Firestore.
// Only the Admin SDK can change an Auth email, so this lives server-side.
// ════════════════════════════════════════════════════════════════════════════

const _ARABIC_MAP = {
  "ا": "a", "أ": "a", "إ": "a", "آ": "a", "ب": "b", "ت": "t", "ث": "th",
  "ج": "j", "ح": "h", "خ": "kh", "د": "d", "ذ": "dh", "ر": "r", "ز": "z",
  "س": "s", "ش": "sh", "ص": "s", "ض": "d", "ط": "t", "ظ": "z", "ع": "a",
  "غ": "gh", "ف": "f", "ق": "q", "ك": "k", "ل": "l", "م": "m", "ن": "n",
  "ه": "h", "و": "w", "ي": "y", "ى": "a", "ة": "h", "ئ": "y", "ء": "", "ؤ": "w",
};

function _transliterate(input) {
  const stripped = (input || "").replace(
    /[ؐ-ًؚ-ْٰـ]/g, "");
  let out = "";
  for (let i = 0; i < stripped.length; i++) {
    const two = stripped.substr(i, 2);
    if (two === "لا") { out += "la"; i++; continue; }
    if (two === "ال") { out += "al"; i++; continue; }
    const ch = stripped[i];
    if (Object.prototype.hasOwnProperty.call(_ARABIC_MAP, ch)) {
      out += _ARABIC_MAP[ch];
    } else if (/[a-zA-Z]/.test(ch)) {
      out += ch.toLowerCase();
    }
  }
  out = out.replace(/[^a-z]/g, "");
  return out || "player";
}

function _genEmail(first, last) {
  const f = _transliterate(first);
  const l = _transliterate(last);
  const chars = "abcdefghjkmnpqrstuvwxyz23456789";
  let rand = "";
  for (let i = 0; i < 6; i++) {
    rand += chars[Math.floor(Math.random() * chars.length)];
  }
  const local = [f, l, rand].filter((s) => s).join(".");
  return `${local}@gmail.com`;
}

function _isBadEmail(email) {
  const e = (email || "").trim().toLowerCase();
  if (!e) return true;
  if (/[؀-ۿ]/.test(e)) return true;   // Arabic characters
  if (e.includes(".nexus")) return true;
  if (/^u\d{10,}@/.test(e)) return true;
  if (/^p09\d+@/.test(e)) return true;
  if (/@gym-/.test(e)) return true;
  return false;
}

// Returns an email guaranteed not to collide with an existing Auth user.
async function _uniqueEmail(seedEmail) {
  let candidate = seedEmail;
  for (let i = 0; i < 6; i++) {
    try {
      await admin.auth().getUserByEmail(candidate);
      // Exists → add a numeric suffix and retry.
      const at = candidate.indexOf("@");
      const local = candidate.slice(0, at);
      const domain = candidate.slice(at + 1);
      candidate = `${local}.${Math.floor(1000 + Math.random() * 9000)}@${domain}`;
    } catch (e) {
      return candidate; // not found → available
    }
  }
  return candidate;
}

// Repairs ONE player's email (Auth + Firestore + memberEmails). Returns the
// final email, or null if nothing changed.
async function _repairOnePlayer(db, uid, data) {
  let authUser;
  try {
    authUser = await admin.auth().getUser(uid);
  } catch (e) {
    return null; // no auth account
  }
  const currentEmail = authUser.email || "";
  if (!_isBadEmail(currentEmail)) return null; // already good

  const newEmail = await _uniqueEmail(
    _genEmail(data.firstName || "", data.lastName || ""));

  await admin.auth().updateUser(uid, { email: newEmail });

  const gymId = data.gymId;
  const userUpdate = {
    email: newEmail,
    authEmail: newEmail,
    updatedAt: FieldValue.serverTimestamp(),
  };
  await db.collection("users").doc(uid).update(userUpdate);

  if (gymId) {
    const gymRef = db.collection("gyms").doc(gymId);
    try {
      if (currentEmail) {
        await gymRef.collection("memberEmails")
          .doc(currentEmail.toLowerCase()).delete();
      }
      await gymRef.collection("memberEmails")
        .doc(newEmail.toLowerCase()).set({
          role: "player",
          status: "active",
          firstName: data.firstName || "",
          lastName: data.lastName || "",
          phone: data.phone || "",
          addedAt: FieldValue.serverTimestamp(),
        }, { merge: true });
      await gymRef.collection("members").doc(uid)
        .set({ email: newEmail }, { merge: true });
    } catch (e) { /* best-effort */ }
  }
  return newEmail;
}

// ─── Health data on delete ────────────────────────────────────────────────────
// What a player told the app about their body and their pain. A soft delete
// keeps the user document and the money (payments, invoices, credit) for the
// club's accounts; it has no reason to keep any of this, so it goes.
// See docs/training/HEALTH_DATA_RETENTION_POLICY.md.
const HEALTH_SUBCOLLECTIONS = Object.freeze([
  "workoutHistory", // sets, pain flags, effort, readiness, warm-up
  "weeklyReviews", // pain region, energy, illness
  "planSuggestions", // carry the pain reason
  "cycleReviews",
  "healthMetrics",
  "metrics", // InBody / body composition / weight
  "aiTracking",
  "aiNotes",
  "trainingSignals",
  "exerciseHistory",
  "exercise_feedback",
  "progressPhotos", // the documents; the files in Storage are not touched here
  "progressMirror",
]);
const HEALTH_USER_FIELDS = Object.freeze(["healthScreen", "healthClearance"]);

/** Removes a player's health records and keeps everything else. */
async function _purgePlayerHealth(db, userRef) {
  for (const name of HEALTH_SUBCOLLECTIONS) {
    await db.recursiveDelete(userRef.collection(name));
  }
  const clear = {};
  for (const f of HEALTH_USER_FIELDS) clear[f] = FieldValue.delete();
  await userRef.set(clear, { merge: true });
}

const _STAFF_ROLES = ["coach", "owner", "admin", "gym_admin"];

/**
 * Deletes the notices about [uid] ("your player felt pain", "marked
 * themselves ill", plan suggestions) from the inboxes of the club's staff,
 * so their name and pain area don't outlive the account.
 */
async function _dropPlayerNotices(db, gymId, uid, alsoUid) {
  const inboxes = new Set();
  if (alsoUid) inboxes.add(String(alsoUid));
  if (gymId) {
    const staff = await db.collection("users")
      .where("gymId", "==", gymId)
      .where("role", "in", _STAFF_ROLES)
      .get();
    for (const d of staff.docs) inboxes.add(d.id);
  }
  inboxes.delete(uid);
  let dropped = 0;
  for (const s of inboxes) {
    const notes = await db.collection("users").doc(s).collection("notifications")
      .where("playerId", "==", uid)
      .get();
    for (const n of notes.docs) {
      await n.ref.delete();
      dropped++;
    }
  }
  return dropped;
}

/** Only the club's owner or admin (or the super admin) removes a player. */
function _canDeletePlayers(role) {
  return _isSuperAdminRole(role) ||
    ["owner", "admin", "gym_admin"].includes(String(role || "").toLowerCase());
}

// ─── deletePlayerAccount ──────────────────────────────────────────────────────
// Fully deletes a player, server-side, in a way the client SDK cannot:
//   1. recursiveDelete() of users/{uid} INCLUDING every subcollection
//      (payments, credentials, notifications, metrics, …). The old client-side
//      deletePlayer() only deleted the top-level user doc, so all of those
//      subcollections were left orphaned — and orphaned payments kept counting
//      toward gym revenue via the collectionGroup('payments') query.
//   2. Removes the gym allow-list entry (memberEmails) and the members link.
//   3. Deletes accountRecovery/{phoneKey} — but ONLY when it still points at
//      THIS uid. Leaving it behind made the phone number map to a deleted uid
//      forever; the next player to reuse that number was then silently skipped
//      by importPlayer()'s conflict guard (existing.uid != newUid) and never
//      got phone-based recovery.
//   4. Deletes the Firebase Auth account, freeing the email for reuse (the
//      client SDK cannot delete another user's Auth account at all).
//
// Everything runs on the Admin SDK, so the whole thing is one server-side
// operation with no half-deleted "deleted:true but doc still present" state
// the previous two-step (batch.commit() then userRef.delete()) flow could
// leave behind.
//
// Authorization mirrors the Firestore rules: the club's owner or admin may
// delete a player in their OWN gym; super admin may delete across gyms. A
// coach may not (the project owner's decision: deleting a player deletes
// their health records). A player belonging to a different gym is rejected
// for non-super callers.
exports.deletePlayerAccount = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const gymId = data && data.gymId ? String(data.gymId) : "";
    const playerUid = data && data.playerUid ? String(data.playerUid) : "";
    let email = (data && data.playerEmail ? String(data.playerEmail) : "")
      .trim()
      .toLowerCase();
    if (!gymId || !playerUid) {
      throw new functions.https.HttpsError(
        "invalid-argument",
        "gymId and playerUid are required."
      );
    }

    const db = getFirestore();

    // Caller must manage this gym (coach/admin/owner) or be super admin.
    await _assertCanManageGym(db, context.auth.uid, gymId);
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    const callerRole = callerDoc.exists ? callerDoc.data().role : "";
    const callerIsSuper = _isSuperAdminRole(callerRole);
    if (!_canDeletePlayers(callerRole)) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "Only the club's owner or admin can delete a player."
      );
    }

    // Load the target so we can (a) confirm same-gym scope and (b) resolve the
    // email/phone needed for the allow-list + accountRecovery cleanup.
    const targetRef = db.collection("users").doc(playerUid);
    const targetSnap = await targetRef.get();
    const target = targetSnap.exists ? targetSnap.data() : null;

    if (target && !callerIsSuper && target.gymId !== gymId) {
      throw new functions.https.HttpsError(
        "permission-denied",
        "That player belongs to a different gym."
      );
    }

    let phone = "";
    if (target) {
      if (!email && target.email) email = String(target.email).trim().toLowerCase();
      if (target.phone) phone = String(target.phone);
    }

    // Soft delete keeps the user document as a record and purges everything
    // that makes the person an ACTIVE account. The panels that own an audit
    // trail pass it; a caller that wants the row gone entirely omits it.
    const softDelete = !!(data && data.softDelete);
    const result = { firestore: false, recovery: false, auth: false, soft: softDelete };

    // 1. The user document.
    //
    // WHY SOFT IS AN OPTION AT ALL
    // ────────────────────────────
    // recursiveDelete erases the row from the Excel export, and with it the
    // member's payments — which are real revenue that really happened and
    // which the gym still has to account for. The super-admin panel had been
    // marking the document deleted for exactly that reason, client-side.
    //
    // What that panel could NOT do from the browser is the part below: an
    // Auth account can only be deleted with the Admin SDK. So a "deleted"
    // member kept a live login (landing on "account suspended", which is not
    // what happened to them) and kept their email and phone reserved forever
    // — addPlayer refuses a number that still has an accountRecovery record,
    // so a returning member could not be re-added under their own number.
    //
    // Hence: the document choice is the caller's, and steps 2-4 run either
    // way. Freeing the identity is the point of deleting; keeping the record
    // is a separate question.
    if (softDelete) {
      await targetRef.set(
        {
          deleted: true,
          deletedAt: FieldValue.serverTimestamp(),
          isActive: false,
          // Snapshot the name so the export still reads correctly even if
          // the live fields are later cleared.
          _deletedName: target
            ? `${target.firstName || ""} ${target.lastName || ""}`.trim()
            : "",
        },
        { merge: true }
      );
      // The record is kept for the money, not for the health data.
      await _purgePlayerHealth(db, targetRef);
      result.healthPurged = true;
    } else {
      await db.recursiveDelete(targetRef);
    }
    result.firestore = true;

    try {
      result.noticesDropped = await _dropPlayerNotices(
        db, gymId, playerUid, target && target.assignedCoachUid);
    } catch (e) {
      functions.logger.warn("deletePlayerAccount: dropping notices failed", {
        playerUid,
        message: e && e.message,
      });
    }

    // 2. Remove gym allow-list entry + member link (best-effort batch).
    const batch = db.batch();
    if (email) {
      batch.delete(
        db.collection("gyms").doc(gymId).collection("memberEmails").doc(email)
      );
    }
    batch.delete(
      db.collection("gyms").doc(gymId).collection("members").doc(playerUid)
    );
    await batch.commit();

    // 3. accountRecovery/{phoneKey} — delete only if it still points at THIS
    //    uid, so a number already reassigned to someone else is never broken.
    if (phone) {
      const phoneKey = phone.replace(/\D/g, "");
      if (phoneKey) {
        const recRef = db.collection("accountRecovery").doc(phoneKey);
        const recSnap = await recRef.get();
        if (recSnap.exists && recSnap.data().uid === playerUid) {
          await recRef.delete();
          result.recovery = true;
        }
      }
    }

    // 4. Delete the Firebase Auth account (frees the email for reuse).
    try {
      await getAuth().deleteUser(playerUid);
      result.auth = true;
    } catch (e) {
      // Already gone / never existed → not an error worth failing the whole
      // delete over; the Firestore side is already clean.
      if (e && e.code !== "auth/user-not-found") {
        functions.logger.warn("deletePlayerAccount: Auth delete failed", {
          playerUid,
          code: e.code,
          message: e.message,
        });
      }
    }

    // 5. (M2) If the deleted user was a coach, clear the now-dangling coach
    //    assignment from every player who had them assigned — on BOTH the
    //    users doc and the members mirror. For a normal player delete this
    //    query is empty (no-op); for a coach it stops players from pointing at
    //    a coach uid that no longer exists.
    try {
      const assignedSnap = await db.collection("users")
        .where("gymId", "==", gymId)
        .where("assignedCoachUid", "==", playerUid)
        .get();
      if (!assignedSnap.empty) {
        let wb = db.batch();
        let ops = 0;
        for (const d of assignedSnap.docs) {
          wb.update(d.ref, {
            assignedCoachUid: FieldValue.delete(),
            assignedCoachName: FieldValue.delete(),
            updatedAt: FieldValue.serverTimestamp(),
          });
          wb.set(
            db.collection("gyms").doc(gymId).collection("members").doc(d.id),
            {
              assignedCoachUid: FieldValue.delete(),
              assignedCoachName: FieldValue.delete(),
              updatedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
          ops += 2;
          if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
        }
        if (ops > 0) await wb.commit();
        result.clearedAssignments = assignedSnap.size;
      }
    } catch (e) {
      functions.logger.warn("deletePlayerAccount: clear-assignments failed", {
        playerUid,
        message: e && e.message,
      });
    }

    return result;
  });

// ─── deleteMyAccount ──────────────────────────────────────────────────────────
// SELF-SERVICE account deletion. Google Play (Data deletion policy) and Apple
// (App Store Review Guideline 5.1.1(v)) BOTH require any app that lets users
// create an account to let them delete it from INSIDE the app. This is the
// server side of that flow: the signed-in caller deletes THEIR OWN account —
// all Firestore data (recursiveDelete of users/{uid} incl. every
// subcollection), the gym allow-list + member link, the accountRecovery entry,
// and finally the Firebase Auth account. Runs on the Admin SDK so it works even
// without a recent re-login (the client SDK's user.delete() would throw
// requires-recent-login). No admin privilege needed — a user may always delete
// themselves.
exports.deleteMyAccount = functions
  .runWith({ timeoutSeconds: 120, memory: "256MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const uid = context.auth.uid;
    const db = getFirestore();

    const selfRef = db.collection("users").doc(uid);
    const selfSnap = await selfRef.get();
    const self = selfSnap.exists ? (selfSnap.data() || {}) : {};
    const gymId = self.gymId ? String(self.gymId) : "";
    const email = (self.email ? String(self.email) : "").trim().toLowerCase();
    const phone = self.phone ? String(self.phone) : "";

    const result = { firestore: false, recovery: false, auth: false };

    // 1. Recursively delete the user doc + ALL subcollections.
    await db.recursiveDelete(selfRef);
    result.firestore = true;

    // 1b. The notices about this player in their coach's and the club
    //     staff's inboxes (name + pain area).
    try {
      await _dropPlayerNotices(db, gymId, uid, self.assignedCoachUid);
    } catch (e) {
      functions.logger.warn("deleteMyAccount: dropping notices failed", {
        uid,
        message: e && e.message,
      });
    }

    // 2. Remove gym allow-list entry + member link (if the user is in a gym).
    if (gymId) {
      const batch = db.batch();
      if (email) {
        batch.delete(
          db.collection("gyms").doc(gymId).collection("memberEmails").doc(email)
        );
      }
      batch.delete(db.collection("gyms").doc(gymId).collection("members").doc(uid));
      await batch.commit();

      // If this user was a coach, clear the now-dangling assignment from every
      // player they coached (users + members mirror).
      try {
        const assignedSnap = await db.collection("users")
          .where("gymId", "==", gymId)
          .where("assignedCoachUid", "==", uid)
          .get();
        if (!assignedSnap.empty) {
          let wb = db.batch();
          let ops = 0;
          for (const d of assignedSnap.docs) {
            wb.update(d.ref, {
              assignedCoachUid: FieldValue.delete(),
              assignedCoachName: FieldValue.delete(),
              updatedAt: FieldValue.serverTimestamp(),
            });
            wb.set(
              db.collection("gyms").doc(gymId).collection("members").doc(d.id),
              {
                assignedCoachUid: FieldValue.delete(),
                assignedCoachName: FieldValue.delete(),
                updatedAt: FieldValue.serverTimestamp(),
              },
              { merge: true }
            );
            ops += 2;
            if (ops >= 400) { await wb.commit(); wb = db.batch(); ops = 0; }
          }
          if (ops > 0) await wb.commit();
        }
      } catch (e) {
        functions.logger.warn("deleteMyAccount: clear-assignments failed", {
          uid,
          message: e && e.message,
        });
      }
    }

    // 3. accountRecovery/{phoneKey} — delete only if it still points at THIS uid.
    if (phone) {
      const phoneKey = phone.replace(/\D/g, "");
      if (phoneKey) {
        const recRef = db.collection("accountRecovery").doc(phoneKey);
        const recSnap = await recRef.get();
        if (recSnap.exists && recSnap.data().uid === uid) {
          await recRef.delete();
          result.recovery = true;
        }
      }
    }

    // 4. Delete the caller's Firebase Auth account.
    try {
      await getAuth().deleteUser(uid);
      result.auth = true;
    } catch (e) {
      if (e && e.code !== "auth/user-not-found") {
        functions.logger.warn("deleteMyAccount: Auth delete failed", {
          uid,
          code: e.code,
          message: e.message,
        });
      }
    }

    return result;
  });

// ─── fixGymPlayerEmails ───────────────────────────────────────────────────────
// Bulk-repairs every player in a gym whose Auth email is bad. Owner-triggered.
exports.fixGymPlayerEmails = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const gymId = data && data.gymId ? String(data.gymId) : "";
    if (!gymId) {
      throw new functions.https.HttpsError("invalid-argument", "gymId required");
    }

    const db = getFirestore();
    await _assertCanManageGym(db, context.auth.uid, gymId);

    const snap = await db.collection("users")
      .where("gymId", "==", gymId)
      .where("role", "==", "player")
      .get();

    let fixed = 0, skipped = 0, failed = 0;
    for (const doc of snap.docs) {
      try {
        const res = await _repairOnePlayer(db, doc.id, doc.data() || {});
        if (res) fixed++; else skipped++;
      } catch (e) {
        failed++;
      }
    }
    return { fixed, skipped, failed, total: snap.size };
  });

// ─── auditPlayerAccounts ──────────────────────────────────────────────────────
// Classifies every Firebase Auth account and (optionally) deletes ONLY the
// confirmed-junk ones. An account is deleted only when ALL of these hold:
//   1. its email matches a junk pattern (Arabic / .nexus / uXXXX@ / @gym-…),
//   2. there is NO users/{uid} Firestore doc (zero player data),
//   3. NO user doc references that email (so it isn't a mis-linked login).
// Accounts that hold player data are never touched. Run with deleteOrphans=false
// first to preview, then deleteOrphans=true to clean.
exports.auditPlayerAccounts = functions
  .runWith({ timeoutSeconds: 540, memory: "512MB" })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const callerDoc = await db.collection("users").doc(context.auth.uid).get();
    // Lists and deletes Auth accounts across EVERY gym, so it is the super
    // admin's alone. Any non-player used to pass, which let a kitchen or
    // one gym's coach read other gyms' login emails and delete accounts.
    if (!callerDoc.exists || !_isSuperAdminRole(callerDoc.data().role)) {
      throw new functions.https.HttpsError("permission-denied", "Not allowed");
    }

    const doDelete = !!(data && data.deleteOrphans === true);

    let linked = 0, mislinked = 0, orphans = 0, deleted = 0, deleteFailed = 0;
    const mislinkedSample = [];
    const orphanSample = [];

    let pageToken = undefined;
    do {
      const res = await admin.auth().listUsers(1000, pageToken);
      for (const u of res.users) {
        const email = (u.email || "").toLowerCase();
        if (!email) continue;          // phone-only / no-email accounts: skip
        if (!_isBadEmail(email)) continue; // clean emails: never touch

        // 1) Does this uid have a player document?
        const docSnap = await db.collection("users").doc(u.uid).get();
        if (docSnap.exists) { linked++; continue; }

        // 2) Is this email referenced by any user doc (mis-linked login)?
        let referenced = false;
        const q1 = await db.collection("users")
          .where("email", "==", email).limit(1).get();
        if (!q1.empty) {
          referenced = true;
        } else {
          const q2 = await db.collection("users")
            .where("authEmail", "==", email).limit(1).get();
          referenced = !q2.empty;
        }
        if (referenced) {
          mislinked++;
          if (mislinkedSample.length < 50) mislinkedSample.push(email);
          continue;
        }

        // 3) Confirmed orphan (junk email, no doc, no reference).
        orphans++;
        if (orphanSample.length < 100) orphanSample.push(email);
        if (doDelete) {
          try {
            await admin.auth().deleteUser(u.uid);
            deleted++;
          } catch (e) {
            deleteFailed++;
          }
        }
      }
      pageToken = res.pageToken;
    } while (pageToken);

    return {
      linked,
      mislinked,
      orphans,
      deleted,
      deleteFailed,
      didDelete: doDelete,
      mislinkedSample,
      orphanSample,
    };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    _ARABIC_MAP,
    _transliterate,
    _genEmail,
    _isBadEmail,
    _uniqueEmail,
    _repairOnePlayer,
    HEALTH_SUBCOLLECTIONS,
    HEALTH_USER_FIELDS,
    _purgePlayerHealth,
    _dropPlayerNotices,
    _canDeletePlayers,
  },
});
