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
    warn: "إذا ما كنت إنت، غيّر كلمة المرور فوراً من الزر تحت.",
    enWarn: "If not, change your password now with the button above.",
    resetButton: true,
  },
  password_changed: {
    subject: "🔑 تم تغيير كلمة المرور لحسابك على NEXUS",
    title: "تم تغيير كلمة المرور 🔑",
    body: "كلمة المرور لحسابك في NEXUS تغيّرت هلأ. هاي رسالة تذكير بس.",
    enTitle: "Your password was changed",
    enBody: "The password of your NEXUS account was just changed.",
    warn: "إذا ما كنت إنت، غيّر كلمة المرور فوراً من الزر تحت.",
    enWarn: "If not, change your password now with the button above.",
    resetButton: true,
  },
  // A coach, the gym's admin or owner, or NEXUS support set a new password
  // for this account (functions/accounts.js updatePlayerPassword).
  password_set_by_staff: {
    subject: "🔑 تم تعيين كلمة مرور جديدة لحسابك على NEXUS",
    title: "كلمة مرور جديدة لحسابك 🔑",
    body: "%BY% غيّر كلمة المرور لحسابك في NEXUS هلأ. هاي رسالة تذكير بس.",
    enTitle: "A new password was set for your account",
    enBody: "%EN_BY% just set a new password for your NEXUS account.",
    warn: "إذا ما طلبت هالشي، تواصل مع ناديك فوراً.",
    enWarn: "If you did not ask for this, contact your gym right away.",
    resetButton: false,
  },
};

// Who set the password, by the caller's role.
const STAFF = {
  coach: ["المدرب تبعك", "Your coach"],
  admin: ["إدارة ناديك", "Your gym's management"],
  super_admin: ["فريق NEXUS", "The NEXUS team"],
};

function staffOf(role) {
  const r = String(role || "").toLowerCase();
  if (r.includes("super")) return STAFF.super_admin;
  if (r === "coach" || r === "trainer") return STAFF.coach;
  return STAFF.admin;
}

// Addresses the app made up for players who had none (accounts.js
// _genEmail: name.name.xxxxxx@gmail.com) may belong to strangers; old
// placeholder ones bounce. Neither gets a notice.
function isMadeUpEmail(email) {
  const e = String(email || "").trim().toLowerCase();
  if (/[\u0600-\u06FF]/.test(e) || e.includes(".nexus") || /@gym-/.test(e) ||
      /^u\d{10,}@/.test(e) || /^p09\d+@/.test(e)) return true;
  return /^[a-z]+(\.[a-z]+)*\.[a-hj-km-np-z2-9]{6}(\.\d{4})?@gmail\.com$/.test(e);
}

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
async function notifyAccount(uid, kind, { device, byRole, now = Date.now() } = {}) {
  const base = KINDS[kind];
  if (!base) return false;
  const [by, enBy] = staffOf(byRole);
  const copy = {
    ...base,
    body: base.body.replace("%BY%", by),
    enBody: base.enBody.replace("%EN_BY%", enBy),
  };
  const user = await getAuth().getUser(uid);
  if (!user.email || isMadeUpEmail(user.email)) return false;
  const ref = getFirestore().collection(COLLECTION).doc(uid);
  const last = (await ref.get()).data()?.[kind];
  if (typeof last === "number" && now - last < COOLDOWN_MS) return false;
  await ref.set({ [kind]: now, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  const link = copy.resetButton
    ? await getAuth().generatePasswordResetLink(user.email)
    : "";
  const resetText = link
    ? `\n\nإذا ما كنت إنت، غيّر كلمة المرور / If this wasn't you, reset your password:\n${link}`
    : `\n\n${copy.warn}\n${copy.enWarn}`;
  return sendMail({
    to: user.email,
    subject: copy.subject,
    text: `${copy.body}\n${copy.enBody}${resetText}`,
    html: render("notice_email.html", {
      TITLE: copy.title,
      BODY: copy.body,
      EN_TITLE: copy.enTitle,
      EN_BODY: copy.enBody,
      WARN: copy.warn,
      EN_WARN: copy.enWarn,
      EMAIL: user.email,
      TIME: formatTime(now),
      DEVICE: deviceLabel(device),
      LINK: link,
    }, { keep: link ? ["ACTION"] : [] }),
  });
}

module.exports = { KINDS, isMadeUpEmail, notifyAccount };
