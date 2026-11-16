// Cloud Functions: «forgot password» by email. Loaded by index.js.
//
// The login screen's «forgot password» offers two ways back in: an SMS code
// (resetPasswordViaPhone, login_security.js) and a link by email (here). The
// link is Firebase's own password-reset link, so the new password is set on
// Firebase's page and becomes the account's one password at once: the same
// Firebase Auth credential every sign-in in the app checks (email + password,
// club code login, the phone 2FA that follows it, MFA).
//
// What a reset by email cannot do on its own is tidy up the copies the app
// keeps next to that password (the staff-set password in
// users/{uid}/credentials/current and the temporaryPasswordSet flag). The
// SMS path does that in the same call; for the email path it happens on the
// account's next sign-in (syncMyPasswordState, account_notice.js), which is
// the first moment the app can know the password changed.
//
// Nothing here says whether an email has an account: an unknown address gets
// the same answer as a known one.

const crypto = require("node:crypto");
const functions = require("firebase-functions");
const { getFirestore, Timestamp } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const { MAIL_SECRETS, render, sendMail } = require("./mailer");
const { isMadeUpEmail } = require("./notices");

// One email a minute and five an hour per address; sixty an hour per caller.
const COOLDOWN_MS = 60 * 1000;
const WINDOW_MS = 60 * 60 * 1000;
const PER_EMAIL = 5;
const PER_CALLER = 60;

// usedRecoveryProofs is closed to every client, the super admin included
// (firestore.rules), so a throttle kept there cannot be cleared or
// pre-filled from the app. The prefix keeps these apart from the SMS proofs.
const THROTTLE = "usedRecoveryProofs";

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

const hash = (v) => crypto.createHash("sha256").update(v).digest("hex");

function mailConfigured() {
  return Boolean((process.env.SMTP_USER || "").trim() &&
    (process.env.SMTP_PASS || "").trim());
}

function callerOf(context) {
  const req = context.rawRequest || {};
  const h = req.headers || {};
  return String(h["x-forwarded-for"] || req.ip || "").split(",")[0].trim();
}

// Records one send for [id] unless that would pass [limit] in the window or
// come within the cooldown. True when the send may go ahead.
async function take(db, id, limit, now, cooldown) {
  const ref = db.collection(THROTTLE).doc(id);
  return db.runTransaction(async (t) => {
    const snap = await t.get(ref);
    const sent = ((snap.exists && snap.data().sentAt) || [])
      .filter((ms) => typeof ms === "number" && now - ms < WINDOW_MS);
    if (sent.length >= limit) return false;
    if (cooldown && sent.length && now - sent[sent.length - 1] < cooldown) return false;
    t.set(ref, {
      kind: "password_reset_email",
      sentAt: [...sent, now],
      expiresAt: Timestamp.fromMillis(now + WINDOW_MS),
    });
    return true;
  });
}

function sendResetEmail(email, link) {
  return sendMail({
    to: email,
    subject: "🔑 تغيير كلمة المرور لحسابك على NEXUS",
    text: `افتح هذا الرابط لتختار كلمة مرور جديدة لحسابك على NEXUS:\n${link}\n\n` +
      `Open this link to choose a new password for your NEXUS account:\n${link}`,
    html: render("reset_email.html", { LINK: link, EMAIL: email }),
  });
}

// Answers with one of:
//   sent      the link is on its way (or the address has no account)
//   fallback  no SMTP account is set up: the app asks Firebase to send its
//             own reset email instead
//   use_phone the address is one the app made up for a player with no email;
//             it may belong to a stranger, so recovery is by SMS only
//   too_many  wait a minute (or an hour) before asking again
exports.requestPasswordResetEmail = functions
  .runWith({ timeoutSeconds: 20, secrets: MAIL_SECRETS })
  .https.onCall(async (data, context) => {
    const email = String((data && data.email) || "").trim().toLowerCase();
    if (email.length > 254 || !EMAIL_RE.test(email)) {
      throw new functions.https.HttpsError("invalid-argument", "Enter a valid email.");
    }
    if (isMadeUpEmail(email)) return { status: "use_phone" };

    const db = getFirestore();
    const now = Date.now();
    const caller = callerOf(context);
    if (caller && !(await take(db, `pwreset_ip_${hash(caller)}`, PER_CALLER, now, 0))) {
      return { status: "too_many" };
    }
    if (!(await take(db, `pwreset_${hash(email)}`, PER_EMAIL, now, COOLDOWN_MS))) {
      return { status: "too_many" };
    }

    // Decided before the lookup, so the answer never depends on whether the
    // address has an account.
    if (!mailConfigured()) return { status: "fallback" };

    let user;
    try {
      user = await getAuth().getUserByEmail(email);
    } catch (e) {
      if (e.code === "auth/user-not-found") return { status: "sent" };
      functions.logger.error("requestPasswordResetEmail: lookup failed", e.message);
      throw new functions.https.HttpsError("internal", "Try again.");
    }
    if (user.disabled || !user.email || isMadeUpEmail(user.email)) {
      return { status: "sent" };
    }
    try {
      const link = await getAuth().generatePasswordResetLink(user.email);
      if (await sendResetEmail(user.email, link)) return { status: "sent" };
    } catch (e) {
      functions.logger.error("requestPasswordResetEmail: designed email failed", e.message);
    }
    // The designed email could not go; Firebase's own one still can.
    return { status: "fallback" };
  });
