// node --test ai.test.js
// The AI calls: request translation, error codes, prompts and sign-in guards.
const test = require("node:test");
const assert = require("node:assert/strict");
const { triggersOf, refuses, signedIn } = require("./test_support/endpoints");
const mod = require("./ai");
const t = mod._internals;

test("deploys the same functions, on the same triggers", () => {
  assert.deepEqual(triggersOf(mod), {
    aiTrainingText: "callable",
    analyzeFoodPhoto: "callable",
    extractMenuDraft: "callable",
    geminiChat: "callable",
    geminiGenerate: "callable",
    warmNexusLlm: "callable",
  });
});

test("Gemini's snake_case image parts are rewritten for Vertex", () => {
  const body = {
    contents: [{ role: "user", parts: [{ text: "hi" }, { inline_data: { mime_type: "image/jpeg", data: "AAA" } }] }],
    systemInstruction: { parts: [{ text: "sys" }] },
    generationConfig: { temperature: 0 },
  };
  const out = t._toVertexBody(body);
  assert.deepEqual(out.contents[0].parts[1], { inlineData: { mimeType: "image/jpeg", data: "AAA" } });
  assert.deepEqual(out.contents[0].parts[0], { text: "hi" });
  assert.deepEqual(out.systemInstruction.parts, [{ text: "sys" }]);
  assert.deepEqual(out.generationConfig, { temperature: 0 });
  assert.ok(body.contents[0].parts[1].inline_data, "the input is not changed");
});

test("upstream HTTP statuses map to codes the app explains", () => {
  const code = (s) => [t._aiHttpsError(s).code, t._aiHttpsError(s).message];
  assert.deepEqual(code(429), ["resource-exhausted", "AI_QUOTA_EXCEEDED"]);
  assert.deepEqual(code(402), ["resource-exhausted", "AI_QUOTA_EXCEEDED"]);
  assert.deepEqual(code(403), ["permission-denied", "AI_NOT_AUTHORIZED"]);
  assert.deepEqual(code(401), ["permission-denied", "AI_NOT_AUTHORIZED"]);
  assert.deepEqual(code(400), ["failed-precondition", "AI_BAD_REQUEST"]);
  assert.deepEqual(code(404), ["failed-precondition", "AI_BAD_REQUEST"]);
  assert.deepEqual(code(503), ["unavailable", "AI_UPSTREAM_DOWN"]);
  assert.deepEqual(code(418), ["unknown", "AI_ERROR_418"]);
});

test("the provider setting accepts vertex, studio or auto", () => {
  const before = process.env.GEMINI_PROVIDER;
  try {
    for (const [v, want] of [["vertex", "vertex"], [" Studio ", "studio"], ["other", "auto"], ["", "auto"]]) {
      process.env.GEMINI_PROVIDER = v;
      assert.equal(t._geminiProvider(), want);
    }
  } finally {
    if (before === undefined) delete process.env.GEMINI_PROVIDER;
    else process.env.GEMINI_PROVIDER = before;
  }
  assert.equal(t._projectId(), process.env.GCLOUD_PROJECT);
});

test("AI Studio is refused clearly when no key is configured", async () => {
  const before = process.env.GEMINI_API_KEY;
  delete process.env.GEMINI_API_KEY;
  try {
    await assert.rejects(t._callStudio("m", {}), { code: "failed-precondition" });
  } finally {
    if (before !== undefined) process.env.GEMINI_API_KEY = before;
  }
});

test("training prompts carry the facts and the right language", () => {
  const facts = { exercise: "Squat" };
  const json = JSON.stringify(facts);
  for (const kind of ["why", "month"]) {
    for (const lang of ["ar", "en"]) {
      assert.ok(t._aiTrainingPrompt(kind, lang, facts).endsWith(json), `${kind}/${lang}`);
    }
  }
  assert.match(t._aiTrainingPrompt("why", "en", facts), /why this exercise/);
  assert.match(t._aiTrainingPrompt("month", "en", facts), /month/);
  assert.match(t.AI_TRAINING_SYSTEM.en, /ONLY the facts/);
  assert.ok(t.AI_TRAINING_SYSTEM.ar.length > 0);
});

test("AI calls are rate limited per user", () => {
  assert.equal(t.GEMINI_RATE_WINDOW_MS, 60 * 1000);
  assert.equal(t.GEMINI_RATE_MAX_CALLS, 20);
});

test("every AI call refuses a signed-out caller, and empty input", async () => {
  for (const name of ["geminiGenerate", "analyzeFoodPhoto", "aiTrainingText", "extractMenuDraft", "warmNexusLlm", "geminiChat"]) {
    await refuses(mod[name], {}, {}, "unauthenticated");
  }
  await refuses(mod.analyzeFoodPhoto, {}, signedIn(), "invalid-argument");
  await refuses(mod.aiTrainingText, { kind: "poem" }, signedIn(), "invalid-argument");
});

test("daily AI limits fall back to safe defaults and accept the admin's numbers", () => {
  assert.deepEqual(t._aiCaps(null), {
    perUser: t.AI_DAILY_PER_USER_DEFAULT,
    global: t.AI_DAILY_GLOBAL_DEFAULT,
  });
  assert.deepEqual(t._aiCaps({ aiDailyPerUser: 40, aiDailyGlobalCap: "900" }), { perUser: 40, global: 900 });
  // Nonsense never turns the ceiling off.
  assert.deepEqual(t._aiCaps({ aiDailyPerUser: 0, aiDailyGlobalCap: "abc" }), {
    perUser: t.AI_DAILY_PER_USER_DEFAULT,
    global: t.AI_DAILY_GLOBAL_DEFAULT,
  });
});

test("the AI day rolls over at Amman midnight, not UTC midnight", () => {
  // 22:30 UTC on Jan 1 is 01:30 on Jan 2 in Amman (UTC+3).
  assert.equal(t._aiDayKey(Date.UTC(2026, 0, 1, 22, 30)), "2026-01-02");
  assert.equal(t._aiDayKey(Date.UTC(2026, 0, 1, 20, 59)), "2026-01-01");
});
