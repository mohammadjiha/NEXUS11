// «رفيق الالتزام» — the pure rules behind the buddy functions in index.js:
// availability slots, the agreed plan, which day is a session, and what a
// session became once both answered. No Firestore here, so it is tested
// beside it (buddy_rules.test.js).

/// Days of the gym week, Saturday first, as the app shows them.
const DAYS = ["sat", "sun", "mon", "tue", "wed", "thu", "fri"];

/// Parts of the day a player can say they are free, and the hour the app
/// suggests for each.
const SLOTS = { m: "09:00", a: "14:00", e: "18:00" };

/// ISO weekday (Mon=1 … Sun=7) → day key.
const ISO_DAY = { 1: "mon", 2: "tue", 3: "wed", 4: "thu", 5: "fri", 6: "sat", 7: "sun" };

/// The ready-made messages: cheers, and the short ones for a session day.
const QUICK = {
  push: "شد حيلك 💪",
  one_left: "باقي تمرين واحد 🔥",
  proud: "فخور فيك 👏",
  together: "يلا نكمّل سوا 🤝",
  rest: "ارتاح منيح وارجع أقوى 😴",
  arrived: "أنا وصلت 📍",
  waiting: "ناطرَك ⏳",
  on_way: "بالطريق 🚗",
  late: "تأخرت شوي 🙏",
  well_done: "يعطيك العافية 💪",
};

const KINDS = ["ongoing", "once"];
const RSVPS = ["coming", "postpone", "excuse"];
const OUTCOMES = ["together", "postponed", "excused"];

/// Together sessions before the «رفيق تمرين نشط» badge can be offered.
const BADGE_AT = 10;
/// Days between the private «حاب تكملوا؟» questions.
const CHECKIN_EVERY_DAYS = 28;

/// A clean list of slot keys ("sat_e") from whatever the phone sent.
function cleanSlots(v) {
  if (!Array.isArray(v)) return [];
  const ok = new Set();
  for (const s of v) {
    const [d, p] = String(s || "").split("_");
    if (DAYS.includes(d) && SLOTS[p]) ok.add(`${d}_${p}`);
  }
  return sortSlots([...ok]);
}

function sortSlots(list) {
  const order = (s) => {
    const [d, p] = s.split("_");
    return DAYS.indexOf(d) * 3 + Object.keys(SLOTS).indexOf(p);
  };
  return [...list].sort((a, b) => order(a) - order(b));
}

/// Slots both players are free in.
function overlap(a, b) {
  const other = new Set(cleanSlots(b));
  return cleanSlots(a).filter((s) => other.has(s));
}

/// "HH:MM" → minutes, or null.
function minutesOf(t) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(t || "").trim());
  if (!m) return null;
  const h = Number(m[1]);
  const mm = Number(m[2]);
  if (h > 23 || mm > 59) return null;
  return h * 60 + mm;
}

const isDayKey = (s) => /^\d{4}-\d{2}-\d{2}$/.test(String(s || ""));

/// Days from [a] to [b] (yyyy-mm-dd), b − a.
function daysBetween(a, b) {
  return Math.round((Date.parse(`${b}T12:00:00Z`) - Date.parse(`${a}T12:00:00Z`)) / 86400000);
}

function addDays(dayKey, n) {
  const d = new Date(`${dayKey}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

/// The day key ("sat") of a yyyy-mm-dd.
function dayNameOf(dayKey) {
  const wd = new Date(`${dayKey}T12:00:00Z`).getUTCDay(); // Sun 0
  return ISO_DAY[wd === 0 ? 7 : wd];
}

/// A plan the phone proposed, checked. Ongoing: weekdays and a time.
/// Once: one date (today … 30 days on) and a time. Null when it is not one.
function cleanPlan(input, kind, today) {
  const i = input || {};
  const time = minutesOf(i.time) == null ? null : String(i.time).trim().padStart(5, "0");
  if (!time) return null;
  if (kind === "once") {
    const date = String(i.date || "");
    if (!isDayKey(date)) return null;
    const ahead = daysBetween(today, date);
    if (ahead < 0 || ahead > 30) return null;
    return { days: [], date, time };
  }
  const days = DAYS.filter((d) => Array.isArray(i.days) && i.days.includes(d));
  if (days.length === 0) return null;
  return { days, date: "", time };
}

/// Is [dayKey] a session day under [plan]?
function isSessionDay(plan, kind, dayKey) {
  if (!plan || plan.agreed !== true) return false;
  if (kind === "once") return plan.date === dayKey;
  return (plan.days || []).includes(dayNameOf(dayKey));
}

/// What a session became from both sides' answers: before it (rsvp) and
/// after it (out). An apology or a postponement from either side settles it
/// that way — never as "missed".
function sessionStatus(session, members) {
  const s = session || {};
  const rsvp = s.rsvp || {};
  const out = s.out || {};
  const all = members || [];
  if (all.some((m) => out[m] === "excused" || rsvp[m] === "excuse")) return "excused";
  if (all.some((m) => out[m] === "postponed" || rsvp[m] === "postpone")) return "postponed";
  if (all.length > 0 && all.every((m) => out[m] === "together")) return "together";
  return "open";
}

/// Reminder windows, in minutes against the session's start: the shared
/// reminder two hours before, and «كيف كان؟» an hour and a half after.
/// The tick runs every 15 minutes, so each window is 15 minutes wide.
function dueNotices(startMin, nowMin) {
  const d = nowMin - startMin;
  return {
    remind: d >= -120 && d < -105,
    ask: d >= 90 && d < 105,
  };
}

/// Drop sessions older than [keepDays] (the map would grow forever).
function prunedSessions(sessions, today, keepDays = 21) {
  const out = {};
  for (const [k, v] of Object.entries(sessions || {})) {
    if (isDayKey(k) && daysBetween(k, today) <= keepDays) out[k] = v;
  }
  return out;
}

module.exports = {
  DAYS, SLOTS, ISO_DAY, QUICK, KINDS, RSVPS, OUTCOMES, BADGE_AT, CHECKIN_EVERY_DAYS,
  cleanSlots, overlap, minutesOf, isDayKey, daysBetween, addDays, dayNameOf,
  cleanPlan, isSessionDay, sessionStatus, dueNotices, prunedSessions,
};
