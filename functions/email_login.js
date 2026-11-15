// Cloud Functions: confirming an email + password sign-in by email link.
// Loaded by index.js.
//
// The app asks Firebase to send its standard "verify your email" message. The
// link in it opens Firebase's own page on <project>.firebaseapp.com, which
// works with no Hosting site and on any phone or computer. The app watches
// the account's emailVerified flag and continues as soon as it turns true.
//
// An email verified long ago must not count for a new sign-in, so the flag is
// first cleared here (the client cannot clear it). The record in
// emailLoginChecks/{uid} remembers the flag's earlier value, so a sign-in that
// is cancelled or abandoned gives it back: on cancel, on the next sign-in, or
// after STALE_MS by the scheduled sweep. The users/{uid} document's own
// emailVerified field is never touched.

const functions = require("firebase-functions");
const { getFirestore, FieldValue, Timestamp } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const fs = require("node:fs");
const path = require("node:path");
const nodemailer = require("nodemailer");

const COLLECTION = "emailLoginChecks";
const LIFETIME_MS = 10 * 60 * 1000;
const STALE_MS = 15 * 60 * 1000;

function requireSignedIn(context) {
  if (!context.auth) {
    throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
  }
  return context.auth;
}

const TEMPLATE_DIR = path.join(__dirname, "templates");
const escapeHtml = (v) => String(v).replace(/[&<>"']/g, (c) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", "\"": "&quot;", "'": "&#39;",
})[c]);

// Sends the designed NEXUS email (templates/login_email.html, logo inline)
// through the SMTP account kept in Secret Manager:
//   firebase functions:secrets:set SMTP_USER   (you@gmail.com)
//   firebase functions:secrets:set SMTP_PASS   (16-letter Google app password)
// SMTP_HOST / SMTP_PORT may be set in functions/.env (default
// smtp.gmail.com:465). Returns false when no account is configured, so the
// app falls back to Firebase's plain verification email.
async function sendDesignedEmail(email, link) {
  const user = process.env.SMTP_USER;
  const pass = process.env.SMTP_PASS;
  if (!user || !pass) return false;
  const port = Number(process.env.SMTP_PORT || 465);
  const transport = nodemailer.createTransport({
    host: process.env.SMTP_HOST || "smtp.gmail.com",
    port,
    secure: port === 465,
    auth: { user, pass },
  });
  const html = fs.readFileSync(path.join(TEMPLATE_DIR, "login_email.html"), "utf8")
    .replaceAll("%LINK%", escapeHtml(link))
    .replaceAll("%EMAIL%", escapeHtml(email));
  await transport.sendMail({
    from: { name: "NEXUS", address: user },
    to: email,
    subject: "🔐 تأكيد تسجيل الدخول إلى NEXUS",
    text: `افتح هذا الرابط لتأكيد تسجيل الدخول إلى NEXUS:\n${link}\n\n` +
      `Open this link to confirm your NEXUS sign-in:\n${link}`,
    html,
    attachments: [{
      filename: "nexus.png",
      path: path.join(TEMPLATE_DIR, "nexus_logo_circle.png"),
      cid: "nexus-logo",
    }],
  });
  return true;
}

// Gives back the flag a record took away, and deletes the record.
async function release(uid, ref, record) {
  if (record?.wasVerified === true) {
    const user = await getAuth().getUser(uid).catch(() => null);
    if (user && !user.emailVerified) {
      await getAuth().updateUser(uid, { emailVerified: true });
    }
  }
  await ref.delete();
}

// Starts (or restarts) the check for the caller's current session.
exports.beginEmailLoginCheck = functions
  .runWith({ timeoutSeconds: 20, secrets: ["SMTP_USER", "SMTP_PASS"] })
  .https.onCall(async (_data, context) => {
    const auth = requireSignedIn(context);
    if (auth.token.firebase?.sign_in_provider !== "password") {
      throw new functions.https.HttpsError(
        "failed-precondition",
        "Email confirmation is for email and password sign-in.",
      );
    }
    const user = await getAuth().getUser(auth.uid);
    if (!user.email) {
      throw new functions.https.HttpsError("failed-precondition", "No email.");
    }
    if (user.multiFactor?.enrolledFactors?.length) {
      // Native MFA keeps its own second factor; never weaken it.
      throw new functions.https.HttpsError("failed-precondition", "Use MFA.");
    }
    const ref = getFirestore().collection(COLLECTION).doc(auth.uid);
    const prior = (await ref.get()).data();
    // While a record is open the flag may be false only because of it.
    const wasVerified = prior?.wasVerified === true || user.emailVerified;
    if (user.emailVerified) {
      await getAuth().updateUser(auth.uid, { emailVerified: false });
    }
    await ref.set({
      email: user.email,
      authTime: auth.token.auth_time,
      wasVerified,
      startedAt: FieldValue.serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + LIFETIME_MS),
    });
    // The designed email when an SMTP account is set up; otherwise the app
    // sends Firebase's own. Either link opens Firebase's default page.
    let sent = false;
    try {
      const link = await getAuth().generateEmailVerificationLink(user.email);
      sent = await sendDesignedEmail(user.email, link);
    } catch (e) {
      functions.logger.error("beginEmailLoginCheck: designed email failed", e.message);
    }
    return { started: true, sent };
  });

// Answers whether this session's check is done. Closes it when it is.
exports.completeEmailLoginCheck = functions.runWith({ timeoutSeconds: 20 })
  .https.onCall(async (_data, context) => {
    const auth = requireSignedIn(context);
    const ref = getFirestore().collection(COLLECTION).doc(auth.uid);
    const record = (await ref.get()).data();
    if (!record || record.authTime !== auth.token.auth_time) {
      throw new functions.https.HttpsError("not-found", "No check for this sign-in.");
    }
    if (record.expiresAt.toMillis() < Date.now()) {
      await release(auth.uid, ref, record);
      throw new functions.https.HttpsError("deadline-exceeded", "Link expired.");
    }
    const user = await getAuth().getUser(auth.uid);
    if (!user.emailVerified || user.email !== record.email) {
      return { verified: false };
    }
    await ref.delete();
    return { verified: true };
  });

// The user chose the phone instead, signed out, or is signing in again.
exports.cancelEmailLoginCheck = functions.runWith({ timeoutSeconds: 20 })
  .https.onCall(async (_data, context) => {
    const auth = requireSignedIn(context);
    const ref = getFirestore().collection(COLLECTION).doc(auth.uid);
    const record = (await ref.get()).data();
    if (record) await release(auth.uid, ref, record);
    return { released: Boolean(record) };
  });

// Abandoned checks give the flag back on their own.
exports.releaseStaleEmailLoginChecks = functions.pubsub
  .schedule("every 15 minutes")
  .onRun(async () => {
    const cutoff = Timestamp.fromMillis(Date.now() - (STALE_MS - LIFETIME_MS));
    const stale = await getFirestore().collection(COLLECTION)
      .where("expiresAt", "<", cutoff).limit(200).get();
    for (const doc of stale.docs) {
      try {
        await release(doc.id, doc.ref, doc.data());
      } catch (e) {
        functions.logger.warn("releaseStaleEmailLoginChecks", doc.id, e.message);
      }
    }
    return null;
  });
