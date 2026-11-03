// Keeps Gemini's answers to the app's own text tasks as training data for
// NEXUS's own model, so new examples gather by themselves from real use
// instead of being pasted in by hand (tools/training_data/ checks and
// exports them).
//
// Only when both are on:
//   functions/.env  NEXUS_LOG_TRAINING=on   (the switch for the whole app)
//   users/{uid}/appData/ai_settings  shareForTraining: true   (the player's
//                                     own opt-in, from the app's settings)
//
// Written to trainingData/{auto id}, which no client can read or write (no
// rule matches it). The player is kept as a one-way key so their rows can be
// found and deleted on request, never their uid.

const crypto = require("crypto");

// The prompts kept, by how they start. Photos, InBody, menus and the
// AI-training explanations are not.
const TASKS = [
  ["You are an elite strength & conditioning coach", "workout_plan"],
  ["You are an elite, highly critical AI personal trainer", "nutrition_plan"],
  ["You are an elite AI performance analyst for a gym app", "tracking_analysis"],
  ["You are an elite strength coach. Build a COMPLETE structured weekly gym plan", "tracking_plan"],
  ["You are an elite strength coach. Here is a player's current weekly plan", "tracking_plan_adjust"],
  ["You are an elite nutritionist. Build ONE daily meal schedule", "tracking_meals"],
  ["You are an elite nutritionist. Here is a gym player's current daily meal schedule", "tracking_meals_adjust"],
];

function taskForLog(prompt) {
  const p = String(prompt || "").trimStart();
  for (const [start, task] of TASKS) {
    if (p.startsWith(start)) return task;
  }
  return null;
}

function isOn(env = process.env) {
  return String(env.NEXUS_LOG_TRAINING || "").trim().toLowerCase() === "on";
}

function playerKey(uid) {
  return crypto.createHash("sha256").update("nexus-training|" + String(uid)).digest("hex").slice(0, 16);
}

// Names the app puts in a prompt (the chat's "User Name", the buddy's and
// the gym coach's) are swapped for a stand-in everywhere, the answer too
// ("Hi Ahmad" -> "Hi Player"). Each name and each word of it of 3+ letters.
const NAME_SPOTS = [
  [/User Name: ([^\n]+)/g, "Player"],
  [/Accountability buddy: ([^,\n]+),/g, "Buddy"],
  [/gym coach ([^,\n]+)/g, "Coach"],
  [/From coach ([^:\n]+):/g, "Coach"],
];

// A name starts a word, or follows an Arabic one-letter prefix (وسامي، لأحمد).
const NOT_IN_WORD = "(?<=^|[^\\p{L}\\p{N}]|(?:^|[^\\p{L}\\p{N}])[وبلفك])";

function _escape(s) {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function scrub(messages, answer) {
  const all = messages.map((m) => String(m.content || "")).join("\n");
  const swaps = new Map();
  for (const [re, stand] of NAME_SPOTS) {
    for (const m of all.matchAll(re)) {
      const name = m[1].trim();
      if (name.length < 2 || /^(buddy|player|coach|there)$/i.test(name)) continue;
      swaps.set(name, stand);
      for (const w of name.split(/\s+/)) if (w.length >= 3 && !swaps.has(w)) swaps.set(w, stand);
    }
  }
  if (swaps.size === 0) return { messages, answer };
  // Longest first, so a full name goes before its first word.
  const order = [...swaps.keys()].sort((a, b) => b.length - a.length);
  const fix = (text) => {
    let out = String(text || "");
    for (const n of order) {
      out = out.replace(new RegExp(`${NOT_IN_WORD}${_escape(n)}(?![\\p{L}\\p{N}])`, "gu"), swaps.get(n));
    }
    return out;
  };
  return {
    messages: messages.map((m) => ({ ...m, content: fix(m.content) })),
    answer: fix(answer),
  };
}

// The row as the training files hold it: messages in the same form NEXUS's
// own model is sent them (nexus_llm.toMessages), and Gemini's answer.
function row(task, messages, answer, uid) {
  const clean = scrub(messages, String(answer || ""));
  return {
    task,
    messages: clean.messages,
    answer: clean.answer,
    player: playerKey(uid),
    source: "gemini",
  };
}

// Saves one answer when logging is on and the player opted in. Never throws:
// a failed save must not cost the player their answer.
async function maybeLog(db, uid, task, messages, answer, env = process.env, now = new Date()) {
  try {
    if (!task || !isOn(env) || !uid || !String(answer || "").trim()) return false;
    const settings = await db.collection("users").doc(uid).collection("appData").doc("ai_settings").get();
    if (!settings.exists || settings.data().shareForTraining !== true) return false;
    await db.collection("trainingData").add({ ...row(task, messages, answer, uid), createdAt: now });
    return true;
  } catch (e) {
    console.warn("[training-log] not saved: " + (e && e.message ? e.message : e));
    return false;
  }
}

module.exports = { taskForLog, isOn, playerKey, scrub, row, maybeLog };
