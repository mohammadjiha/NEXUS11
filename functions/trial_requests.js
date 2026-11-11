// «طلب تجربة NEXUS» — the rules of a trial request, with no Firebase in them.
//
// A person with no club asks to try the app from their own phone. Nothing is
// granted by asking: the request waits for a super admin, who approves it (with
// a length and a set of features), rejects it, or sends it back with a
// question. Everything that changes a request's status runs in a Cloud
// Function (index.js → submitTrialRequest, answerTrialRequest,
// reviewTrialRequest, startMyTrial, trialMaintenance); the client can write
// none of it (firestore.rules → trialRequests, trialPhones).
//
// Kept apart from index.js, like library_moderation.js, so the state machine
// and the validation can be tested without an emulator
// (trial_requests.test.js).

"use strict";

/// Every status a request can be in, in the order a request lives through them.
const STATUS = Object.freeze({
  pending: "pending", //       sent, nobody has looked yet
  needsInfo: "needs_info", //  the super admin asked a question
  approved: "approved", //     approved, the clock has not started
  active: "active", //         the trial is running
  rejected: "rejected", //     not approved
  expired: "expired", //       the trial ran out (or was never started)
  member: "member", //         the account was linked to a club later
});

/// Statuses that still hold the phone's one open slot: while one of these is
/// on file, the same number cannot send another request.
const OPEN_STATUSES = Object.freeze([
  STATUS.pending, STATUS.needsInfo, STATUS.approved, STATUS.active,
]);

/// Who may move a request from one status to the next. "admin" is the super
/// admin through reviewTrialRequest; "requester" is the person themselves
/// through answerTrialRequest / startMyTrial; "system" is the scheduled job
/// and the join-a-club trigger. Anything not listed is refused.
const TRANSITIONS = Object.freeze({
  [STATUS.pending]: {
    admin: [STATUS.approved, STATUS.active, STATUS.rejected, STATUS.needsInfo],
  },
  [STATUS.needsInfo]: {
    admin: [STATUS.approved, STATUS.active, STATUS.rejected, STATUS.needsInfo],
    requester: [STATUS.pending],
  },
  [STATUS.approved]: {
    requester: [STATUS.active],
    system: [STATUS.expired, STATUS.member],
  },
  [STATUS.active]: {
    system: [STATUS.expired, STATUS.member],
  },
  [STATUS.expired]: {
    system: [STATUS.member],
  },
  [STATUS.rejected]: {},
  [STATUS.member]: {},
});

function canTransition(from, to, actor) {
  const byActor = TRANSITIONS[from] || {};
  return (byActor[actor] || []).includes(to);
}

/// What the person says they want from the app. No health questions here on
/// purpose — those come after approval, inside the plan set-up.
const GOALS = Object.freeze({
  fitness: "لياقة",
  strength: "قوة",
  muscle_gain: "بناء العضلات",
  fat_loss: "خسارة وزن",
  other: "غير ذلك",
});

/// What a trial can open. The first three are tabs of the player app; the
/// last three are the existing PRO switches on users/{uid}, which every PRO
/// screen already checks (pro_features_provider.dart).
const FEATURES = Object.freeze({
  trainingPlan: "الخطة والملف التدريبي",
  exerciseLibrary: "مكتبة التمارين",
  nutrition: "التغذية",
  proFoodScan: "تصوير الأكل وحساب السعرات",
  proFormCheck: "تحليل الأداء بالكاميرا",
  proAiCoachPlan: "خطة المدرب الذكي",
});
const PRO_FEATURES = Object.freeze(["proFoodScan", "proFormCheck", "proAiCoachPlan"]);
const DEFAULT_FEATURES = Object.freeze(["trainingPlan", "exerciseLibrary", "nutrition"]);

/// When the clock starts: at the person's first sign-in after approval (the
/// default), or the moment the super admin approves.
const START_MODES = Object.freeze(["first_login", "on_approval"]);

const LIMITS = Object.freeze({
  /// Requests one phone number may ever send. Counted in trialPhones/{key},
  /// which outlives the requests themselves.
  maxRequestsPerPhone: 3,
  minDays: 1,
  maxDays: 90,
  defaultDays: 14,
  /// An approved trial that is never opened stops waiting after this long.
  activationWindowDays: 30,
  /// Reminders go out this many days before the end (and on the last day).
  reminderDays: [2, 0],
  name: 60,
  city: 60,
  note: 300,
  question: 300,
  answer: 500,
  reason: 300,
});

const DAY_MS = 24 * 60 * 60 * 1000;

class TrialError extends Error {
  constructor(code, message) {
    super(message);
    this.code = code; // an https.HttpsError code
  }
}

function _text(v, max) {
  // Control characters out, whitespace folded, then trimmed to the limit.
  return String(v == null ? "" : v)
    // eslint-disable-next-line no-control-regex
    .replace(/[\u0000-\u001F\u007F]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, max);
}

/// The request form, cleaned. Throws TrialError on anything unusable.
function validateSubmission(raw) {
  const d = raw || {};
  const name = _text(d.name, LIMITS.name);
  if (name.length < 2) throw new TrialError("invalid-argument", "اكتب اسمك.");
  const city = _text(d.city, LIMITS.city);
  const goal = String(d.goal || "");
  if (!Object.prototype.hasOwnProperty.call(GOALS, goal)) {
    throw new TrialError("invalid-argument", "اختر هدفك من التطبيق.");
  }
  const goalNote = _text(d.goalNote, LIMITS.note);
  return { name, city: city || null, goal, goalNote: goalNote || null };
}

function cleanAnswer(raw) {
  const a = _text(raw, LIMITS.answer);
  if (a.length < 1) throw new TrialError("invalid-argument", "اكتب ردّك.");
  return a;
}

/// The super admin's decision, cleaned. Throws TrialError on anything unusable.
function validateDecision(raw) {
  const d = raw || {};
  const decision = String(d.decision || "");
  if (decision === "approve") {
    const days = Number(d.days == null ? LIMITS.defaultDays : d.days);
    if (!Number.isInteger(days) || days < LIMITS.minDays || days > LIMITS.maxDays) {
      throw new TrialError("invalid-argument",
        `مدة التجربة بين ${LIMITS.minDays} و ${LIMITS.maxDays} يوم.`);
    }
    const list = Array.isArray(d.features) ? d.features : DEFAULT_FEATURES;
    const features = [...new Set(list.map(String))]
      .filter((f) => Object.prototype.hasOwnProperty.call(FEATURES, f));
    if (features.length === 0) {
      throw new TrialError("invalid-argument", "اختر ميزة وحدة على الأقل.");
    }
    const startMode = START_MODES.includes(d.startMode) ? d.startMode : "first_login";
    return { decision, days, features, startMode, note: _text(d.note, LIMITS.note) || null };
  }
  if (decision === "reject") {
    return { decision, reason: _text(d.reason, LIMITS.reason) || null };
  }
  if (decision === "needs_info") {
    const question = _text(d.question, LIMITS.question);
    if (question.length < 3) {
      throw new TrialError("invalid-argument", "اكتب السؤال يلي بدك تسأله.");
    }
    return { decision, question };
  }
  throw new TrialError("invalid-argument", "قرار غير معروف.");
}

/// Whether this phone may send a new request, given its counter document and
/// the requests already on file for it.
function checkPhoneAllowance(phoneDoc, existing) {
  const open = (existing || []).find((r) => OPEN_STATUSES.includes(r.status));
  if (open) return { ok: false, reason: "open", requestId: open.id };
  const count = Number((phoneDoc && phoneDoc.count) || 0);
  if (count >= LIMITS.maxRequestsPerPhone) return { ok: false, reason: "limit" };
  return { ok: true, remaining: LIMITS.maxRequestsPerPhone - count - 1 };
}

/// The window a trial runs for, from its start.
function trialWindow(startMs, days) {
  return { startMs, endMs: startMs + days * DAY_MS };
}

/// Until a trial is opened, its account may be used no later than this — the
/// rules enforce subscriptionEnd, so an approved trial that is never "started"
/// (a modified app skipping startMyTrial) still runs out.
function provisionalEnd(approvedMs, days) {
  return approvedMs + (LIMITS.activationWindowDays + days) * DAY_MS;
}

/// What the daily job should do with one trial account: "expire", a reminder
/// (with its days-left), or nothing.
function maintenanceAction(trial, nowMs) {
  if (!trial) return null;
  if (trial.status === STATUS.approved) {
    const by = trial.activateByMs;
    if (by && nowMs >= by) return { kind: "expire", why: "never_started" };
    return null;
  }
  if (trial.status !== STATUS.active || !trial.endsAtMs) return null;
  if (nowMs >= trial.endsAtMs) return { kind: "expire", why: "ended" };
  const daysLeft = Math.floor((trial.endsAtMs - nowMs) / DAY_MS);
  if (LIMITS.reminderDays.includes(daysLeft) &&
      !(trial.remindersSent || []).includes(daysLeft)) {
    return { kind: "remind", daysLeft };
  }
  return null;
}

function reminderText(daysLeft) {
  if (daysLeft <= 0) {
    return {
      title: "⏳ تجربتك تنتهي اليوم",
      body: "آخر يوم بتجربة NEXUS. تواصل معنا أو انضم لنادٍ لتكمل بنفس حسابك.",
    };
  }
  return {
    title: `⏳ باقي ${daysLeft === 1 ? "يوم" : daysLeft === 2 ? "يومين" : `${daysLeft} أيام`} على نهاية تجربتك`,
    body: "استفد من تجربتك في NEXUS. بعد انتهائها يبقى حسابك وبياناتك كما هي.",
  };
}

/// Split a full name into the first/last the user document uses.
function splitName(name) {
  const parts = _text(name, LIMITS.name).split(" ").filter(Boolean);
  return { firstName: parts[0] || "", lastName: parts.slice(1).join(" ") };
}

// Approval must point to a real, usable sign-in account, not just a profile.
function approvalEmail(authUser, expectedPhone) {
  if (!authUser || authUser.disabled || !authUser.email ||
      !(authUser.providerData || []).some((p) => p.providerId === "password") ||
      String(authUser.phoneNumber || "").replace(/[^0-9]/g, "") !==
        String(expectedPhone || "").replace(/[^0-9]/g, "")) {
    throw new TrialError("failed-precondition",
      "حساب الدخول غير مكتمل أو معطّل. يجب إكمال ربط الإيميل وكلمة المرور بنفس الرقم قبل الموافقة.");
  }
  return String(authUser.email).trim().toLowerCase();
}

module.exports = {
  approvalEmail,
  STATUS,
  OPEN_STATUSES,
  TRANSITIONS,
  GOALS,
  FEATURES,
  PRO_FEATURES,
  DEFAULT_FEATURES,
  START_MODES,
  LIMITS,
  DAY_MS,
  TrialError,
  canTransition,
  validateSubmission,
  cleanAnswer,
  validateDecision,
  checkPhoneAllowance,
  trialWindow,
  provisionalEnd,
  maintenanceAction,
  reminderText,
  splitName,
};
