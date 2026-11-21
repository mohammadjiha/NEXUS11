// generationConfig for geminiGenerate (index.js), kept here so it can be
// tested without the Firebase runtime.
//
// The form check (the player films a set, ai_coach_service.dart) asks
// Gemini for a fixed JSON report. The app now sends the set as text, the
// joint angles its pose tracking measured (pose_track.dart), with one small
// grey picture of the key moments (form_keyframes.dart); older app builds
// still send a video. Both are recognised here.
//
// That picture is read at low media resolution: a few hundred tokens where
// the default reads it at its most detailed, and the angles already carry
// the detail. Left alone, Gemini 3 thinks at its default
// (high) level before answering, and those thinking tokens are billed at the
// output price: they cost more than the input. Low keeps the report the same for a fraction of that.
//
// thinkingLevel exists on Gemini 3 only. Older models (GEMINI_MODEL set to a
// 2.x one) take thinkingBudget instead and reject thinkingLevel, so they are
// left as they were.

// The enum's canonical spelling, which Vertex and the API key route both take.
const VIDEO_THINKING_LEVEL = "LOW";
const FORM_PICTURE_RESOLUTION = "MEDIA_RESOLUTION_LOW";

// A cap on the form check's answer. The app asks for a short report (about
// 400-600 tokens); thinking counts against the cap too, so it leaves room
// for low thinking and only stops a runaway answer.
const FORM_CHECK_MAX_OUTPUT_TOKENS = 2048;

function supportsThinkingLevel(model) {
  const m = String(model || "").match(/^gemini-(\d+)/);
  return !!m && Number(m[1]) >= 3;
}

// The opening of the app's text form check prompt (ai_coach_service.dart
// analyzeMovement). Keep the two in step.
const FORM_CHECK_PROMPT_START = "You are NEXUS Form Coach";

function isFormCheckPrompt(prompt) {
  return String(prompt || "").trimStart().startsWith(FORM_CHECK_PROMPT_START);
}

function isVideo(mimeType) {
  return /^video\//i.test(String(mimeType || "").trim());
}

// The form check's own model, from GEMINI_FORM_MODEL in functions/.env (for
// example a Flash-Lite model: cheaper per token). Unset, or when the app
// asked for a model itself, the call keeps [defaultModel]. geminiGenerate
// falls back to [defaultModel] once if the form model fails the request.
function isFormCheck({ prompt, mimeType, hasFile }) {
  return (hasFile && isVideo(mimeType)) || isFormCheckPrompt(prompt);
}

function formCheckModel({ requestedModel, defaultModel, prompt, mimeType, hasFile, env = process.env }) {
  const formModel = String(env.GEMINI_FORM_MODEL || "").trim();
  // The caller pays nothing for the model it names, the platform does: only
  // the models configured on the server may be asked for. Anything else
  // (a pricier "pro" model) is ignored.
  if (requestedModel && (requestedModel === defaultModel || requestedModel === formModel)) {
    return requestedModel;
  }
  if (formModel && isFormCheck({ prompt, mimeType, hasFile })) return formModel;
  return defaultModel;
}

// Returns the generationConfig for one geminiGenerate call. Every call gets
// an output cap.
function generateConfig({ model, mimeType, hasFile, jsonOnly, prompt }) {
  const cfg = {};
  if (jsonOnly) cfg.responseMimeType = "application/json";
  const video = hasFile && isVideo(mimeType);
  const formCheck = isFormCheck({ prompt, mimeType, hasFile });
  if (formCheck && supportsThinkingLevel(model)) {
    cfg.thinkingConfig = { thinkingLevel: VIDEO_THINKING_LEVEL };
  }
  if (formCheck && hasFile && !video) cfg.mediaResolution = FORM_PICTURE_RESOLUTION;
  cfg.maxOutputTokens = formCheck ? FORM_CHECK_MAX_OUTPUT_TOKENS : GENERATE_MAX_OUTPUT_TOKENS;
  return cfg;
}

// A cap on every other answer. A full workout or nutrition plan in JSON is
// the longest thing the app asks for (a few thousand tokens); thinking
// counts against the cap too, so this leaves ample room and only stops a
// runaway, billed-by-the-token answer.
const GENERATE_MAX_OUTPUT_TOKENS = 16384;
const CHAT_MAX_OUTPUT_TOKENS = 4096;

// What one call may send. The app's own prompts are far below these; they
// stop a signed-in caller from sending a context-sized input on every call.
const LIMITS = {
  prompt: 60000,          // characters
  systemInstruction: 30000,
  message: 8000,
  historyTurns: 80,       // the app keeps the last 80
  historyTurn: 8000,
  fileBase64: 8 * 1024 * 1024, // about 6 MB of file
};

// Returns the name of the first field over its limit, or null.
function overLimit({ prompt = "", systemInstruction = "", message = "", history = [], fileBase64 = "" }) {
  if (String(prompt).length > LIMITS.prompt) return "prompt";
  if (String(systemInstruction).length > LIMITS.systemInstruction) return "systemInstruction";
  if (String(message).length > LIMITS.message) return "message";
  if (Array.isArray(history)) {
    if (history.length > LIMITS.historyTurns) return "history";
    for (const h of history) {
      if (h && String(h.text || "").length > LIMITS.historyTurn) return "history";
    }
  }
  if (String(fileBase64).length > LIMITS.fileBase64) return "fileBase64";
  return null;
}

module.exports = {
  generateConfig, supportsThinkingLevel, isVideo, isFormCheckPrompt, isFormCheck,
  formCheckModel, overLimit, LIMITS,
  GENERATE_MAX_OUTPUT_TOKENS, CHAT_MAX_OUTPUT_TOKENS,
  FORM_CHECK_PROMPT_START, VIDEO_THINKING_LEVEL, FORM_PICTURE_RESOLUTION,
  FORM_CHECK_MAX_OUTPUT_TOKENS,
};
