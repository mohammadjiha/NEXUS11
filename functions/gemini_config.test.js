// node --test functions/gemini_config.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const g = require("./gemini_config");

test("a form check video thinks at low on Gemini 3", () => {
  const c = g.generateConfig({
    model: "gemini-3.8-flash", mimeType: "video/mp4", hasFile: true, jsonOnly: true,
  });
  assert.deepEqual(c, {
    responseMimeType: "application/json",
    thinkingConfig: { thinkingLevel: "LOW" },
    maxOutputTokens: 2048,
  });
  const mov = g.generateConfig({ model: "gemini-3-pro", mimeType: "video/quicktime", hasFile: true });
  assert.deepEqual(mov, { thinkingConfig: { thinkingLevel: "LOW" }, maxOutputTokens: 2048 });
});

test("photos and text keep Gemini's default thinking", () => {
  assert.deepEqual(
    g.generateConfig({ model: "gemini-3.8-flash", mimeType: "image/jpeg", hasFile: true, jsonOnly: true }),
    { responseMimeType: "application/json" });
  assert.equal(g.generateConfig({ model: "gemini-3.8-flash", hasFile: false }), null);
  // A video mime type without the file is not a video call.
  assert.equal(g.generateConfig({ model: "gemini-3.8-flash", mimeType: "video/mp4", hasFile: false }), null);
});

test("older models never get thinkingLevel, which they reject", () => {
  assert.equal(g.supportsThinkingLevel("gemini-2.5-flash"), false);
  assert.equal(g.supportsThinkingLevel("gemini-1.5-pro"), false);
  assert.equal(g.supportsThinkingLevel(""), false);
  assert.equal(g.supportsThinkingLevel("gemini-3.8-flash"), true);
  assert.equal(g.supportsThinkingLevel("gemini-10-flash"), true);
  // The output cap still applies; it exists on every model.
  assert.deepEqual(
    g.generateConfig({ model: "gemini-2.5-flash", mimeType: "video/mp4", hasFile: true }),
    { maxOutputTokens: 2048 });
});

test("the text form check (pose angles) also thinks at low", () => {
  const prompt = "\n  You are NEXUS Form Coach, an expert coach. MEASUREMENTS: ...";
  assert.deepEqual(
    g.generateConfig({ model: "gemini-3.8-flash", hasFile: false, jsonOnly: true, prompt }),
    { responseMimeType: "application/json", thinkingConfig: { thinkingLevel: "LOW" },
      maxOutputTokens: 2048 });
  // Other text prompts keep the default.
  assert.deepEqual(
    g.generateConfig({ model: "gemini-3.8-flash", hasFile: false, jsonOnly: true,
      prompt: "You are an elite, highly critical AI personal trainer" }),
    { responseMimeType: "application/json" });
});

test("the form check prompt is not routed to NEXUS's own model", () => {
  const nexusLlm = require("./nexus_llm");
  const trainingLog = require("./training_log");
  const prompt = "  " + g.FORM_CHECK_PROMPT_START + ", an expert coach.";
  assert.equal(nexusLlm.taskOfPrompt(prompt), null);
  assert.equal(trainingLog.taskForLog(prompt), null);
});

test("the form check picture is read at low resolution, other photos are not", () => {
  const prompt = "You are NEXUS Form Coach, an expert coach.";
  assert.deepEqual(
    g.generateConfig({ model: "gemini-3.8-flash", mimeType: "image/jpeg", hasFile: true,
      jsonOnly: true, prompt }),
    {
      responseMimeType: "application/json",
      thinkingConfig: { thinkingLevel: "LOW" },
      mediaResolution: "MEDIA_RESOLUTION_LOW",
      maxOutputTokens: 2048,
    });
  // A food or InBody photo keeps every default.
  assert.deepEqual(
    g.generateConfig({ model: "gemini-3.8-flash", mimeType: "image/jpeg", hasFile: true,
      jsonOnly: true, prompt: "Read this InBody sheet" }),
    { responseMimeType: "application/json" });
  // A video keeps its own sampling.
  assert.equal(
    g.generateConfig({ model: "gemini-3.8-flash", mimeType: "video/mp4", hasFile: true, prompt })
      .mediaResolution, undefined);
});

test("GEMINI_FORM_MODEL takes the form check only", () => {
  const env = { GEMINI_FORM_MODEL: "gemini-3.8-flash-lite" };
  const form = "You are NEXUS Form Coach, an expert coach.";
  const pick = (o) => g.formCheckModel({ defaultModel: "gemini-3.8-flash", env, ...o });
  assert.equal(pick({ prompt: form, hasFile: false }), "gemini-3.8-flash-lite");
  assert.equal(pick({ prompt: form, hasFile: true, mimeType: "image/jpeg" }), "gemini-3.8-flash-lite");
  assert.equal(pick({ prompt: "x", hasFile: true, mimeType: "video/mp4" }), "gemini-3.8-flash-lite");
  // Everything else, and a model the app asked for, are left alone.
  assert.equal(pick({ prompt: "Read this InBody sheet", hasFile: true, mimeType: "image/jpeg" }),
    "gemini-3.8-flash");
  assert.equal(pick({ prompt: form, requestedModel: "gemini-3.8-pro" }), "gemini-3.8-pro");
  // Unset: the default.
  assert.equal(g.formCheckModel({ defaultModel: "gemini-3.8-flash", env: {}, prompt: form }),
    "gemini-3.8-flash");
});
