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
const METHODS = {
  password: "الإيميل وكلمة المرور",
  password_email_link: "الإيميل وكلمة المرور + تأكيد بالإيميل",
  password_sms: "الإيميل وكلمة المرور + رمز SMS",
  google: "حساب Google",
  apple: "Apple ID",
};

const clean = (v, max) => String(v || "").replace(/[\r\n]/g, " ").trim().slice(0, max);

// The account holder's name: the profile's first and last name, else the
// Auth display name.
async function nameOf(uid, user) {
  try {
    const d = (await getFirestore().collection("users").doc(uid).get()).data() || {};
    const full = [d.firstName, d.lastName].map((p) => clean(p, 40)).filter(Boolean).join(" ");
    if (full) return full;
    if (d.name) return clean(d.name, 60);
  } catch (_) {
    // The name is a nicety; the notice goes without it.
  }
  return clean(user.displayName, 60);
}

// Sends one notice to the account's own email. Best effort: returns false
// when there is no real email, the cooldown is running or no SMTP account
// is set. [method] says how a sign-in was confirmed; [ip] and [place] come
// from the request when known.
async function notifyAccount(uid, kind, {
  device, byRole, method, ip, place, now = Date.now(),
} = {}) {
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
  const details = {
    NAME: await nameOf(uid, user),
    METHOD: METHODS[method] || "",
    IP: clean(ip, 45),
    PLACE: clean(place, 80),
  };
  const keep = Object.keys(details).filter((k) => details[k]);
  if (link) keep.push("ACTION");
  const lines = [
    details.NAME && `الاسم: ${details.NAME}`,
    `الوقت: ${formatTime(now)}`,
    `الجهاز: ${deviceLabel(device)}`,
    details.METHOD && `طريقة الدخول: ${details.METHOD}`,
    details.IP && `IP: ${details.IP}`,
    details.PLACE && `الموقع: ${details.PLACE}`,
  ].filter(Boolean).join("\n");
  return sendMail({
    to: user.email,
    subject: copy.subject,
    text: `${copy.body}\n${copy.enBody}\n\n${lines}${resetText}`,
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
      ...details,
    }, { keep }),
  });
}

// A password the user chose themselves is never kept in plain text, so the
// staff screens must stop showing the one staff set earlier as soon as the
// account's password changed after it: through «forgot password» (SMS or the
// emailed link), the Firebase reset page or the app. Firebase moves
// tokensValidAfterTime forward on every password change; a stored credential
// older than that is stale and is removed, along with the temporary-password
// flag.
//
// An account created with a temporary password but no stored copy (a coach
// invited by the gym, a kitchen) has only the flag. Its tokensValidAfterTime
// starts at the account's creation, so a later one means the password was
// changed since, and the flag, which would send the user to choose yet
// another password, is cleared.
//
// A super admin's «sign out everywhere» (superAdminForceSignOut) also moves
// tokensValidAfterTime without touching the password; the forceSignOutAt it
// stamps tells the two apart.
const SAME_EVENT_MS = 60 * 1000;

async function dropStaleStoredPassword(uid, user) {
  const changedAt = Date.parse(user.tokensValidAfterTime || "");
  if (!changedAt) return false;
  const userRef = getFirestore().collection("users").doc(uid);
  const credRef = userRef.collection("credentials").doc("current");
  const [cred, profile] = await Promise.all([
    credRef.get().then((s) => s.data()),
    userRef.get().then((s) => s.data() || {}),
  ]);
  const signedOutAt = profile.forceSignOutAt?.toMillis?.();
  if (signedOutAt && Math.abs(changedAt - signedOutAt) < SAME_EVENT_MS) return false;

  const clearFlag = () => userRef.set({
    temporaryPasswordSet: false,
    temporaryPassword: FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });

  if (cred) {
    const setAt = cred.setAt?.toMillis?.();
    if (!setAt || changedAt <= setAt + 5000) return false;
    await credRef.delete();
    await clearFlag();
    return true;
  }
  if (profile.temporaryPasswordSet !== true && !profile.temporaryPassword) return false;
  // An email change by staff may move the time too; staff edits stamp
  // lastEditedAt (actor_stamp.dart, oversight.js), so one that close to the
  // change leaves the flag alone.
  const editedAt = profile.lastEditedAt?.toMillis?.();
  if (editedAt && Math.abs(changedAt - editedAt) < SAME_EVENT_MS) return false;
  const createdAt = Date.parse(user.metadata?.creationTime || "");
  if (!createdAt || changedAt <= createdAt + SAME_EVENT_MS) return false;
  await clearFlag();
  return true;
}

module.exports = { KINDS, dropStaleStoredPassword, isMadeUpEmail, notifyAccount };
