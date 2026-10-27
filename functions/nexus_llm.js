// NEXUS's own fine-tuned model, served by llama.cpp's llama-server on Cloud
// Run (see tools/nexus_llm_server/). geminiGenerate / geminiChat try it first
// for the tasks it was trained on, and fall back to Gemini on any failure.
//
// functions/.env:
//   NEXUS_LLM_URL         the Cloud Run URL. Unset = off, everything on Gemini.
//   NEXUS_LLM_TASKS       comma list of tasks to send to it. Default
//                         "workout_plan". Also: "chat" (general coaching only,
//                         see GEMINI_ONLY_CHAT), "nutrition_plan".
//   NEXUS_LLM_TIMEOUT_MS  per-call timeout, default 35000: leaves Gemini ~10 s
//                         of the app's 45 s wait for a workout plan.
//   NEXUS_LLM_AUTH        "none" when the service is public (not advised);
//                         otherwise the call carries a Google ID token and the
//                         functions' service account needs roles/run.invoker.

const KNOWN_TASKS = ["workout_plan", "nutrition_plan", "chat"];

// The prompts the app sends today (gemini_workout_service.dart,
// ai_coach_service.dart). Anything else — food photos, InBody, form videos,
// the AI-tracking reports — stays on Gemini.
function taskOfPrompt(prompt) {
  const p = String(prompt || "").trimStart();
  if (p.startsWith("You are an elite strength & conditioning coach")) return "workout_plan";
  if (p.startsWith("You are an elite, highly critical AI personal trainer")) return "nutrition_plan";
  return null;
}

// Coach-chat questions the model can't answer from memory: which exercise
// to swap in, what a named exercise works, what a given amount of a food holds.
// It was trained on the app's database for these and still invents names and
// numbers, so they stay on Gemini. So do pain and injuries (the 2B told a
// sore player to stop training) and one- or two-word messages: a greeting or
// a quick-action chip ("التغذية", "تقدّمي") gets a refusal, since its training
// questions were all full sentences. Protein targets, general coaching and
// off-topic refusals go to the model.
const GEMINI_ONLY_CHAT = [
  /بديل|بدائل|بدل |\b(alternative|substitute|replace|swap)/i,
  /تمرين|تمارين|عضل|\b(exercise|muscles?)\b/i,
  /\d+\s*(غرام|جرام|غ(?![\u0600-\u06FF])|g\b|grams?)|سعر|كالوري|ماكروز|\b(calories|kcal|macros?)\b/i,
  /إصاب|اصاب|ألم|الم |وجع|بوجع|بتوجع|\b(injur\w*|pain\w*|hurts?|sore)\b/i,
];

function taskOfChat(systemInstruction, message = "") {
  if (!String(systemInstruction || "").trimStart().startsWith("You are NEXUS AI")) return null;
  const m = String(message || "");
  if (m.trim().split(/\s+/).filter(Boolean).length < 3) return null;
  return GEMINI_ONLY_CHAT.some((re) => re.test(m)) ? null : "chat";
}

function enabledTasks(env = process.env) {
  if (!String(env.NEXUS_LLM_URL || "").trim()) return [];
  const raw = String(env.NEXUS_LLM_TASKS || "workout_plan");
  return raw.split(",").map((t) => t.trim()).filter((t) => KNOWN_TASKS.includes(t));
}

function isEnabledFor(task, env = process.env) {
  return !!task && enabledTasks(env).includes(task);
}

// Gemini-style history ({role: "user"|"model", text}) → OpenAI messages.
// CRLF becomes \n: ai_coach_service.dart is saved with CRLF, so its prompt
// strings carry \r\n, and the model was trained on \n.
// The app's error bubbles ("الخادم مشغول…") come back as model turns; the
// model copied them ("انتظر ثانية") into its own replies, so they are dropped.
// It was trained on single questions, so only the last HISTORY_TURNS messages
// of the conversation go with the new one.
const ERROR_BUBBLE = /الخادم مشغول|لم أتمكن من معالجة|server is currently busy|could not process that/i;
const HISTORY_TURNS = 4;

function toMessages({ system, history, message }) {
  const lf = (s) => String(s).replace(/\r\n?/g, "\n");
  const out = [];
  if (system) out.push({ role: "system", content: lf(system) });
  const turns = [];
  for (const h of Array.isArray(history) ? history : []) {
    const text = h && h.text ? String(h.text) : "";
    if (!text || (h.role === "model" && ERROR_BUBBLE.test(text))) continue;
    turns.push({ role: h.role === "model" ? "assistant" : "user", content: lf(text) });
  }
  out.push(...turns.slice(-HISTORY_TURNS));
  if (message) out.push({ role: "user", content: lf(message) });
  return out;
}

// A Google ID token for the Cloud Run URL, from the metadata server.
async function _idToken(audience) {
  const url = "http://metadata.google.internal/computeMetadata/v1/instance/" +
    "service-accounts/default/identity?audience=" + encodeURIComponent(audience);
  const resp = await fetch(url, { headers: { "Metadata-Flavor": "Google" } });
  if (!resp.ok) throw new Error("metadata identity " + resp.status);
  return resp.text();
}

// One chat completion → the plain text. Throws on any failure.
async function complete(messages, { jsonOnly = false, maxTokens = 2048 } = {}, env = process.env) {
  const base = String(env.NEXUS_LLM_URL || "").trim().replace(/\/+$/, "");
  if (!base) throw new Error("NEXUS_LLM_URL not set");
  const headers = { "Content-Type": "application/json" };
  if (String(env.NEXUS_LLM_AUTH || "").trim().toLowerCase() !== "none") {
    headers.Authorization = "Bearer " + (await _idToken(base));
  }
  // enable_thinking off here too, in case the server was started without
  // --reasoning-budget 0: a thinking reply has an empty `content`.
  const body = {
    model: "nexus", messages, temperature: 0.3, max_tokens: maxTokens,
    chat_template_kwargs: { enable_thinking: false },
  };
  if (jsonOnly) body.response_format = { type: "json_object" };

  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), Number(env.NEXUS_LLM_TIMEOUT_MS) || 35000);
  try {
    const resp = await fetch(base + "/v1/chat/completions", {
      method: "POST", headers, body: JSON.stringify(body), signal: ctrl.signal,
    });
    if (!resp.ok) {
      const errText = await resp.text().catch(() => "");
      throw new Error("upstream " + resp.status + ": " + errText.slice(0, 300));
    }
    const json = await resp.json();
    const text = json && json.choices && json.choices[0] && json.choices[0].message &&
      json.choices[0].message.content;
    if (!text || !String(text).trim()) throw new Error("empty reply");
    if (jsonOnly) JSON.parse(text); // a broken plan is a failure: Gemini answers instead
    return String(text);
  } finally {
    clearTimeout(timer);
  }
}

// Tries the NEXUS model for [task]; null when it is off for that task or
// failed (the caller then asks Gemini).
async function tryComplete(task, messages, opts, env = process.env) {
  if (!isEnabledFor(task, env)) return null;
  try {
    return await complete(messages, opts, env);
  } catch (e) {
    console.warn("[nexus-llm:" + task + "] falling back to Gemini: " + (e.message || e));
    return null;
  }
}

module.exports = { taskOfPrompt, taskOfChat, enabledTasks, isEnabledFor, toMessages, complete, tryComplete };
