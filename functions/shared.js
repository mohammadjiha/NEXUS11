// Helpers, constants and Firebase setup that more than one feature uses.
// Every feature module requires this first, so Firebase is initialised once.

const functions = require("firebase-functions");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const admin = require("firebase-admin");


initializeApp();

// Lazy Stripe init — avoids crash during Firebase CLI local analysis
// when env vars aren't loaded yet. The package itself is required here too,
// not at the top: loading it cost ~0.46 s of the CLI's 10-second discovery
// window on every deploy, for the four payment functions that use it.
let _stripe = null;
function getStripe() {
  if (!_stripe) {
    const Stripe = require("stripe");
    _stripe = new Stripe(process.env.STRIPE_SECRET_KEY);
  }
  return _stripe;
}
const JOD_TO_USD = 1.41;

// ─── _authUpdateError ─────────────────────────────────────────────────────────
// Turns an Admin-SDK auth failure into a code the app can act on.
//
// admin.auth().updateUser throws auth/user-not-found when a Firestore user
// document has outlived its Auth account. No path in the app produces that:
// addPlayer creates the Auth account before the document, deletePlayerAccount
// removes the document before the account, so both fail the other way. It
// happens when an account is deleted from the Firebase Console, which knows
// nothing about Firestore — the player stays in the coach's list, with a plan
// and a subscription, and simply cannot sign in.
//
// Every caller used to let that surface as a bare INTERNAL. A coach resetting
// such a player's password got a red box containing a Dart stack trace, and a
// player using forgot-password got "internal error, contact your coach" — two
// messages that name no cause and suggest no action, for a problem that takes
// one command to fix.
//
// data-loss (not not-found) because forgot-password already uses not-found to
// mean "no account has this phone number", which is a different answer.
function _authUpdateError(err, uid) {
  const code = err && err.code ? String(err.code) : "";
  if (code === "auth/user-not-found") {
    console.error(`[auth] ORPHANED DOCUMENT: users/${uid} has no Auth account`);
    return new functions.https.HttpsError("data-loss", `auth-account-missing:${uid}`);
  }
  if (code === "auth/user-disabled") {
    return new functions.https.HttpsError("permission-denied", "account-disabled");
  }
  if (code === "auth/email-already-exists") {
    return new functions.https.HttpsError("already-exists", "email-taken");
  }
  if (code === "auth/invalid-password" || code === "auth/weak-password") {
    return new functions.https.HttpsError("invalid-argument", "weak-password");
  }
  return new functions.https.HttpsError("internal", (err && err.message) || "auth-update-failed");
}

// What a push shows, from a notification's title and body.
//
// A notification written with a title and no text (or the other way round)
// used to be dropped before it was sent: it appeared in the app's list and
// never on the phone. Whichever of the two exists is now shown, as the
// message itself, so the phone's banner always has text under the app name.
function _pushText(title, body) {
  const t = String(title || "").trim();
  const b = String(body || "").trim();
  if (t && b) return { title: t, body: b };
  return { body: t || b };
}

// ─── Helper: send FCM push to a single user ──────────────────────────────────
//
// Returns what became of the push, as one word:
//   sent        FCM accepted it for the device
//   no_user     no users/{uid} document
//   no_token    the account has no device token — it never opened a recent
//               build, or refused notifications on the phone
//   token_dead  FCM refused the token (app removed / reinstalled); cleared
//   apns_key    Apple refused it: the APNs key in Firebase is missing/wrong
//   failed      anything else
//
// It used to return nothing, and "no token" was a console.warn nobody read:
// the in-app notification still appeared, the sender saw "sent ✅", and the
// phone stayed silent. onNotificationCreated now stores this word on the
// notification, so the sender can be told the truth.
async function sendFcmToUser(uid, title, body, data = {}) {
  const db = getFirestore();
  const userSnap = await db.collection("users").doc(uid).get();
  if (!userSnap.exists) return "no_user";
  const token = userSnap.data().fcmToken;
  if (!token) {
    console.warn(`[FCM] uid=${uid} has no fcmToken — nothing sent`);
    return "no_token";
  }
  try {
    await admin.messaging().send({
      token,
      notification: _pushText(title, body),
      data: { ...data },
      android: {
        // Delivery speed. On its own this says nothing about sound.
        priority: "high",
        notification: {
          // THE CHANNEL IS THE WHOLE THING ON ANDROID 8+.
          //
          // When the app is in the FOREGROUND the app draws the notification
          // itself and picks this channel explicitly, so it was always loud.
          // When the app is CLOSED, Android draws it — and looks for a channel
          // in the payload, then for default_notification_channel_id in the
          // manifest, and failing both drops the notification into a fallback
          // channel with DEFAULT importance: no sound, no heads-up banner.
          //
          // That is why a message "arrived" but never rang. Naming the app's
          // own high-importance channel is what makes the closed-app case
          // behave like the open-app one.
          channelId: "nexus_push_channel",
          sound: "default",
          // Heads-up banner rather than a silent row in the shade.
          notificationPriority: "PRIORITY_MAX",
          defaultVibrateTimings: true,
          // No `icon` field on purpose. FCM resolves it against res/drawable,
          // and ic_launcher lives in res/mipmap — naming it would simply fail
          // to resolve and fall back to the manifest's app icon, which is what
          // we want anyway. Leaving it out gets the same result without the
          // silent lookup miss.
        },
      },
      apns: {
        headers: { "apns-priority": "10" },
        payload: { aps: { sound: "default", badge: 1 } },
      },
    });
    // Logged on success too. Without this line a delivered push and a push
    // that was never attempted looked identical in the log — both silent —
    // and "did it go out?" could not be answered from the console.
    console.log(`[FCM] sent to uid=${uid} type=${data.type || "-"}`);
    return "sent";
  } catch (e) {
    // A token that FCM rejects as unregistered is DEAD — the app was
    // uninstalled, its data cleared, or the token rotated while the device was
    // offline. Leaving it in place means every future send to this user fails
    // the same way, forever, in a log nobody reads.
    //
    // Deleting it is also what lets the app heal itself: the client rewrites
    // the field on its next launch (see NotificationService._watchToken), so a
    // reinstalled app starts receiving again instead of staying silently
    // broken against a corpse of a token.
    const dead =
      e.code === "messaging/registration-token-not-registered" ||
      e.code === "messaging/invalid-registration-token" ||
      e.code === "messaging/invalid-argument";

    if (dead) {
      console.warn(`[FCM] uid=${uid} token is dead (${e.code}) — clearing it`);
      await db
        .collection("users")
        .doc(uid)
        .update({ fcmToken: FieldValue.delete() })
        .catch(() => {});
      return "token_dead";
    } else if (e.code === "messaging/third-party-auth-error") {
      // FCM accepted the message but Apple refused it: the project has no
      // (or a wrong) APNs authentication key. Every iPhone fails this way at
      // once, while Android keeps working — so it is named here outright.
      console.error(
        `[FCM] APNs rejected the push for uid=${uid} — upload the APNs ` +
        `Auth Key (.p8) in Firebase → Project settings → Cloud Messaging.`
      );
      return "apns_key";
    } else {
      console.warn(`[FCM] Failed to send to uid=${uid}: ${e.code} ${e.message}`);
    }
    return "failed";
  }
}

/// Asia/Amman day key and the Saturday that starts its week.
function _trophyDay(date) {
  const now = _ammanNow(date);
  // ISO weekday (Mon=1 … Sun=7) → days since Saturday: Sat 0, Sun 1, … Fri 6.
  const sinceSat = (now.weekday + 1) % 7;
  return { day: now.dateKey, week: _dayKeyDaysAgo(now.dateKey, sinceSat) };
}

/// When a session happened: the server's createdAt, else the phone's stamp.
function _sessionDate(session) {
  const c = session.createdAt;
  if (c && typeof c.toDate === "function") return c.toDate();
  const t = Date.parse(session.timestampIso || "");
  return Number.isFinite(t) ? new Date(t) : new Date();
}

// Matches both role-string conventions used across this codebase for the
// app-level super admin: the Dart client's canonical AppRole.superAdmin
// constant is 'super_admin', but the actual bootstrap account
// (superadmin.nexus@gmail.com, see firestore.rules) is created with role
// 'SuperAdmin' — which .toLowerCase()'s to 'superadmin' (no underscore),
// not 'super_admin'. Checking only 'super_admin' silently failed to
// recognize the real super-admin account as a super admin, and every
// Cloud Function guarded by _assertCanManageGym then wrongly enforced the
// "same gym" restriction on someone who is supposed to bypass it.
// The ways the role is stored, for a query: Firestore cannot fold case.
const _SUPER_ADMIN_ROLE_SPELLINGS = [
  "super_admin", "superadmin", "SuperAdmin", "Super_Admin", "SUPER_ADMIN", "SUPERADMIN",
];

function _isSuperAdminRole(role) {
  const r = (role || "").toLowerCase();
  return r === "super_admin" || r === "superadmin";
}

async function _assertCanManageGym(db, callerUid, gymId) {
  const callerDoc = await db.collection("users").doc(callerUid).get();
  if (!callerDoc.exists) {
    throw new functions.https.HttpsError("permission-denied", "Caller not found");
  }
  const c = callerDoc.data();
  const role = (c.role || "").toLowerCase();
  if (role === "player") {
    throw new functions.https.HttpsError("permission-denied", "Not allowed");
  }
  if (!_isSuperAdminRole(c.role) && c.gymId !== gymId) {
    throw new functions.https.HttpsError("permission-denied", "Different gym");
  }
}

function normalizeEmailKey(email) {
  return String(email || "").trim().toLowerCase();
}

// ─── Phone identity ───────────────────────────────────────────────────────────
//
// normalizePhone/phoneKey, transcribed from lib/src/core/utils/phone_utils.dart.
// Two normalisers drift; this one is marked as a copy so the next person knows
// which is the original.
function _foldDigits(s) {
  let out = "";
  for (const ch of String(s || "")) {
    const c = ch.codePointAt(0);
    if (c >= 0x0660 && c <= 0x0669) out += String.fromCharCode(0x30 + (c - 0x0660));
    else if (c >= 0x06f0 && c <= 0x06f9) out += String.fromCharCode(0x30 + (c - 0x06f0));
    else out += ch;
  }
  return out;
}
const _PHONE_SEPARATORS =
  /[\s()\-.\u00A0\u200B-\u200F\u202A-\u202E\u2066-\u2069]/g;

function normalizePhone(input) {
  let v = _foldDigits(input).replace(_PHONE_SEPARATORS, "").trim();
  if (!v) return "";
  if (v.startsWith("00")) v = "+" + v.slice(2);
  if (v.startsWith("+")) return v;
  if (v.startsWith("962")) return "+" + v;
  if (v.startsWith("0")) return "+962" + v.slice(1);
  return "+962" + v;
}

/// Digits only. Empty when the number cannot identify anybody — a country
/// code alone, or a fragment.
function phoneKeyOf(input) {
  const k = normalizePhone(input).replace(/[^0-9]/g, "");
  return k.length >= 11 && k !== "962" ? k : "";
}

/// 'yyyy-MM-dd' for a Date, in the gym's timezone rather than UTC.
function _dayKey(d) {
  return d.toLocaleDateString("en-CA", { timeZone: "Asia/Amman" });
}

function _daysBetweenKeys(fromKey, toKey) {
  const a = Date.UTC(+fromKey.slice(0, 4), +fromKey.slice(5, 7) - 1, +fromKey.slice(8, 10));
  const b = Date.UTC(+toKey.slice(0, 4), +toKey.slice(5, 7) - 1, +toKey.slice(8, 10));
  return Math.round((b - a) / 86400000);
}

// ─── Coach activity (Club 360) ───────────────────────────────────────────────
//
// Counts what each coach does, per day, so the owner can see coaching work
// next to its results. Counts only — no message text, no plan content.
//
//   gyms/{gymId}/coachActivity/{yyyy-MM-dd}
//     { day, coaches: { <coachUid>: { messages, planEdits, nutritionEdits,
//                                     sessions, notes, decisions } } }
//
// Written only by the server (Admin SDK). Staff of the gym can read it.
const COACH_ACTION_ROLES = new Set(["coach", "owner", "admin", "gym_admin"]);

async function _logCoachAction(coachUid, kind) {
  if (!coachUid || typeof coachUid !== "string") return;
  try {
    const db = getFirestore();
    const u = (await db.collection("users").doc(coachUid).get()).data() || {};
    const role = String(u.role || "").toLowerCase();
    const gymId = typeof u.gymId === "string" ? u.gymId : "";
    if (!gymId || !COACH_ACTION_ROLES.has(role)) return;
    const day = _dayKey(new Date());
    await db.collection("gyms").doc(gymId).collection("coachActivity").doc(day).set({
      day,
      coaches: { [coachUid]: { [kind]: FieldValue.increment(1) } },
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  } catch (e) {
    console.warn(`[coachActivity] ${kind} uid=${coachUid}: ${e.message}`);
  }
}

async function _notifySuperAdmins(docId, payload) {
  const db = getFirestore();
  // Every spelling _isSuperAdminRole accepts. The query used to name two of
  // them, so an account stored as "superadmin" ran the product and was told
  // nothing.
  const snap = await db.collection("users")
    .where("role", "in", _SUPER_ADMIN_ROLE_SPELLINGS).get();
  if (snap.empty) {
    console.warn("[notifySuperAdmins] no super admin accounts found");
    return;
  }
  const batch = db.batch();
  for (const d of snap.docs) {
    batch.set(d.ref.collection("notifications").doc(docId), {
      ...payload,
      read: false,
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
}

// Asia/Amman calendar parts for "now": day key, ISO weekday (1 = Monday) and
// minutes after midnight — what a kitchen's hours are written in.
function _ammanNow(d = new Date()) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Amman", year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", weekday: "short", hour12: false,
  }).formatToParts(d).map((p) => [p.type, p.value]));
  const wd = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 }[parts.weekday] || 1;
  const hour = Number(parts.hour) % 24;
  return {
    dateKey: `${parts.year}-${parts.month}-${parts.day}`,
    weekday: wd,
    minutes: hour * 60 + Number(parts.minute),
  };
}

function _dayKeyDaysAgo(dateKey, n) {
  const d = new Date(`${dateKey}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() - n);
  return d.toISOString().slice(0, 10);
}

// One-device lock: the helpers the device and account features share. How the
// lock works is described at the top of device_lock.js.

const DEVICE_TRANSFER_LIMIT = 2;
const DEVICE_TRANSFER_WINDOW_MS = 30 * 24 * 60 * 60 * 1000;

function _isPlayerAccount(u) {
  return String((u && u.role) || "").toLowerCase() === "player";
}

function _tsToMs(v) {
  if (!v) return 0;
  if (typeof v === "number") return v;
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v._seconds === "number") return v._seconds * 1000;
  const t = Date.parse(v);
  return isNaN(t) ? 0 : t;
}

/// Self-service moves inside the last 30 days, oldest first.
function _recentDeviceTransfers(u, now) {
  const list = Array.isArray(u && u.deviceTransfers) ? u.deviceTransfers : [];
  return list
    .map(_tsToMs)
    .filter((t) => t > 0 && now - t < DEVICE_TRANSFER_WINDOW_MS)
    .sort((a, b) => a - b);
}

/// The fields that make [dev] the account's device and close any request.
/// [transfers] — the new self-service history, or null to leave it alone.
function _deviceBindFields(dev, transfers) {
  const f = {
    boundDeviceId: dev.id,
    boundDevice: {
      id: dev.id,
      name: dev.name || "",
      platform: dev.platform || "",
      since: FieldValue.serverTimestamp(),
    },
    pendingDeviceId: FieldValue.delete(),
    pendingDevice: FieldValue.delete(),
    deviceChangeRequested: false,
    deviceChangeRequestedAt: FieldValue.delete(),
    deviceTransferChallenge: FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (transfers) f.deviceTransfers = transfers;
  return f;
}

async function _deviceEvent(userRef, ev) {
  try {
    await userRef.collection("deviceEvents").add({
      ...ev,
      at: FieldValue.serverTimestamp(),
    });
  } catch (e) {
    console.warn("[device] history not written:", e.message);
  }
}

module.exports = {
  COACH_ACTION_ROLES,
  DEVICE_TRANSFER_LIMIT,
  DEVICE_TRANSFER_WINDOW_MS,
  JOD_TO_USD,
  _PHONE_SEPARATORS,
  _SUPER_ADMIN_ROLE_SPELLINGS,
  _ammanNow,
  _assertCanManageGym,
  _authUpdateError,
  _dayKey,
  _dayKeyDaysAgo,
  _daysBetweenKeys,
  _deviceBindFields,
  _deviceEvent,
  _foldDigits,
  _isPlayerAccount,
  _isSuperAdminRole,
  _logCoachAction,
  _notifySuperAdmins,
  _pushText,
  _recentDeviceTransfers,
  _sessionDate,
  _trophyDay,
  _tsToMs,
  getStripe,
  normalizeEmailKey,
  normalizePhone,
  phoneKeyOf,
  sendFcmToUser,
};
