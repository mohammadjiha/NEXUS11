// Reminder emails when an account signs in or its password changes, in the
// same NEXUS design as the sign-in email (see mailer.js). A notice only ever
// goes to the account's own address, and at most once a minute per kind.
// Functions that call notifyAccount must list MAIL_SECRETS in runWith.

const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const { render, sendMail } = require("./mailer");

const COLLECTION = "accountNotices";
const COOLDOWN_MS = 60 * 1000;

const KINDS = {
  signed_in: {
    subject: "🔔 تسجيل دخول جديد لحسابك على NEXUS",
    title: "تسجيل دخول جديد 🔔",
    body: "حدا سجّل دخول هلأ على حسابك في NEXUS. هاي رسالة تذكير بس.",
    enTitle: "New sign-in to your account",
    enBody: "Someone just signed in to your NEXUS account.",
  },
  password_changed: {
    subject: "🔑 تم تغيير كلمة المرور لحسابك على NEXUS",
    title: "تم تغيير كلمة المرور 🔑",
    body: "كلمة المرور لحسابك في NEXUS تغيّرت هلأ. هاي رسالة تذكير بس.",
    enTitle: "Your password was changed",
    enBody: "The password of your NEXUS account was just changed.",
  },
};

function formatTime(ms) {
  return new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Amman",
    dateStyle: "medium",
    timeStyle: "short",
  }).format(new Date(ms)) + " (Amman)";
}

function deviceLabel(raw) {
  const text = String(raw || "").replace(/[\r\n]/g, " ").trim().slice(0, 40);
  return text || "غير معروف";
}

// Sends one notice to the account's own email. Best effort: returns false
// when there is no email, the cooldown is running or no SMTP account is set.
async function notifyAccount(uid, kind, { device, now = Date.now() } = {}) {
  const copy = KINDS[kind];
  if (!copy) return false;
  const user = await getAuth().getUser(uid);
  if (!user.email) return false;
  const ref = getFirestore().collection(COLLECTION).doc(uid);
  const last = (await ref.get()).data()?.[kind];
  if (typeof last === "number" && now - last < COOLDOWN_MS) return false;
  await ref.set({ [kind]: now, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  const link = await getAuth().generatePasswordResetLink(user.email);
  return sendMail({
    to: user.email,
    subject: copy.subject,
    text: `${copy.body}\n${copy.enBody}\n\n` +
      `إذا ما كنت إنت، غيّر كلمة المرور / If this wasn't you, reset your password:\n${link}`,
    html: render("notice_email.html", {
      TITLE: copy.title,
      BODY: copy.body,
      EN_TITLE: copy.enTitle,
      EN_BODY: copy.enBody,
      EMAIL: user.email,
      TIME: formatTime(now),
      DEVICE: deviceLabel(device),
      LINK: link,
    }),
  });
}

module.exports = { KINDS, notifyAccount };
