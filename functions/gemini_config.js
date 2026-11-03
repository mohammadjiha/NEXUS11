// generationConfig for geminiGenerate (index.js), kept here so it can be
// tested without the Firebase runtime.
//
// Form check videos (the player films a set, ai_coach_service.dart) ask
// Gemini for a fixed JSON report. Left alone, Gemini 3 thinks at its default
// (high) level before answering, and those thinking tokens are billed at the
// output price: on a 5 second clip they cost more than the video and the
// prompt together. Low keeps the report the same for a fraction of that.
//
// thinkingLevel exists on Gemini 3 only. Older models (GEMINI_MODEL set to a
// 2.x one) take thinkingBudget instead and reject thinkingLevel, so they are
// left as they were.

// The enum's canonical spelling, which Vertex and the API key route both take.
const VIDEO_THINKING_LEVEL = "LOW";

function supportsThinkingLevel(model) {
  const m = String(model || "").match(/^gemini-(\d+)/);
  return !!m && Number(m[1]) >= 3;
}

function isVideo(mimeType) {
  return /^video\//i.test(String(mimeType || "").trim());
}

// Returns the generationConfig for one geminiGenerate call, or null when the
// call needs none (Gemini's defaults).
function generateConfig({ model, mimeType, hasFile, jsonOnly }) {
  const cfg = {};
  if (jsonOnly) cfg.responseMimeType = "application/json";
  if (hasFile && isVideo(mimeType) && supportsThinkingLevel(model)) {
    cfg.thinkingConfig = { thinkingLevel: VIDEO_THINKING_LEVEL };
  }
  return Object.keys(cfg).length ? cfg : null;
}

module.exports = { generateConfig, supportsThinkingLevel, isVideo, VIDEO_THINKING_LEVEL };
