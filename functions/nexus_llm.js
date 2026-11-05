// NEXUS's own fine-tuned model, served by llama.cpp's llama-server on Cloud
// Run (see tools/nexus_llm_server/). geminiGenerate / geminiChat try it first
// for the tasks it was trained on, and fall back to Gemini on any failure.
//
// functions/.env:
//   NEXUS_LLM_URL         the Cloud Run URL. Unset = off, everything on Gemini.
//   NEXUS_LLM_TASKS       comma list of tasks to send to it. Default
//                         "workout_plan". Also: "chat" (general coaching only,
//                         see GEMINI_ONLY_CHAT), "nutrition_plan".
//   NEXUS_LLM_TIMEOUT_MS  per-call timeout, default 55000: the 2B model takes
//                         31-52 s for a plan on 8 vCPU; Gemini keeps ~15 s of
//                         the app's 70 s wait.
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
// numbers, so they stay on Gemini. So does pain and injury: the 2B told a sore
// player to stop training.
const GEMINI_ONLY_CHAT = [
  /بديل|بدائل|بدل |\b(alternative|substitute|replace|swap)/i,
  /لأي عضل|لاي عضل|شو بتشغل|شو بيشغل|\bwhat muscles?\b|\bmuscles? does\b/i,
  /\d+\s*(غرام|جرام|غ(?![\u0600-\u06FF])|g\b|grams?)|\b(calories|kcal|protein|macros?) in\b/i,
  /إصاب|اصاب|ألم|الم |وجع|بوجع|بتوجع|\b(injur\w*|pain\w*|hurts?|sore)\b/i,
  // Asking for an exercise, a change to the plan or a new plan: the reply
  // then ends with an action line for the app (chat_actions.dart), which the
  // model was never trained to write.
  /(أفضل|افضل|أحسن|احسن) تمرين|تمرين (مفيد|منيح|كويس|حلو)|\b(best|good) exercises?\b|\bexercises? for\b/i,
  /(غيّر|غير|عدّل|عدل|بدّل|شيل|ضيف|زيد) .{0,15}(تمرين|جدول|خط[ةت])|(جدول|خطة|برنامج) (جديد|جديدة|ل[اله]?أسبوع|لهالأسبوع)|(اعطيني|عطيني|اعملي|ابنيلي|بدي) (جدول|خطة|برنامج)/,
  /\b(new|change|edit|modify|update)\s+(my\s+|the\s+|this\s+)?(plan|program|routine|schedule|workout|exercise)\b/i,
];

// Without the player file (app builds before it), the model only had the five
// head lines to go on and was trained on full sentences only: questions about
// exercises or calories, and greetings or quick-action chips ("التغذية"), got
// made-up numbers or a refusal, so those stay on Gemini too.
const GEMINI_ONLY_CHAT_NO_FILE = [
  /تمرين|تمارين|عضل|\b(exercise|muscles?)\b/i,
  /سعر|كالوري|ماكروز|\b(calories|kcal|macros?)\b/i,
];

function taskOfChat(systemInstruction, message = "") {
  const sys = String(systemInstruction || "");
  if (!sys.trimStart().startsWith("You are NEXUS AI")) return null;
  const m = String(message || "");
  if (GEMINI_ONLY_CHAT.some((re) => re.test(m))) return null;
  if (sys.includes("FULL PLAYER FILE")) return "chat";
  if (m.trim().split(/\s+/).filter(Boolean).length < 3) return null;
  return GEMINI_ONLY_CHAT_NO_FILE.some((re) => re.test(m)) ? null : "chat";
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

// What the reply may ask the app to do (chat_actions.dart). Only Gemini gets
// it: the model was trained on the system prompt without it.
const APP_ACTIONS = /\s*\[APP ACTIONS\][\s\S]*?\[\/APP ACTIONS\]/g;

function toMessages({ system, history, message }) {
  const lf = (s) => String(s).replace(/\r\n?/g, "\n");
  const out = [];
  if (system) out.push({ role: "system", content: lf(system).replace(APP_ACTIONS, "") });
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
async function complete(messages, { jsonOnly = false, maxTokens = 2048, timeoutMs = 0 } = {}, env = process.env) {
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
  const timer = setTimeout(() => ctrl.abort(), timeoutMs || Number(env.NEXUS_LLM_TIMEOUT_MS) || 55000);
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

// The model alone, for app text that has a built-in fallback (the plan
// setup's coach tip): on whenever NEXUS_LLM_URL is set, whatever
// NEXUS_LLM_TASKS says, since there is no Gemini answer to protect. null when
// off or failed.
async function tryOwn(messages, opts, env = process.env) {
  if (!String(env.NEXUS_LLM_URL || "").trim()) return null;
  try {
    return await complete(messages, opts, env);
  } catch (e) {
    console.warn("[nexus-llm:own] no reply: " + (e.message || e));
    return null;
  }
}

// Wakes the model's Cloud Run service before a question needs it: the AI
// coach chat calls warmNexusLlm when it opens, so the first message doesn't
// also wait for a cold start (the model loading, tens of seconds on
// --min-instances 0). A GET of /health starts an instance and answers once
// the model is loaded. true when it answered, false when off or it failed.
async function warm(env = process.env, timeoutMs = 50000) {
  const base = String(env.NEXUS_LLM_URL || "").trim().replace(/\/+$/, "");
  if (!base) return false;
  const headers = {};
  if (String(env.NEXUS_LLM_AUTH || "").trim().toLowerCase() !== "none") {
    headers.Authorization = "Bearer " + (await _idToken(base));
  }
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const resp = await fetch(base + "/health", { headers, signal: ctrl.signal });
    return resp.ok;
  } catch (e) {
    console.warn("[nexus-llm:warm] " + (e.message || e));
    return false;
  } finally {
    clearTimeout(timer);
  }
}

module.exports = { taskOfPrompt, taskOfChat, enabledTasks, isEnabledFor, toMessages, complete, tryComplete, tryOwn, warm };
