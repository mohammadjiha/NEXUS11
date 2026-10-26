// node --test functions/nexus_llm.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const n = require("./nexus_llm");

const ON = { NEXUS_LLM_URL: "https://nexus-llm.run.app/", NEXUS_LLM_AUTH: "none" };

test("only the app's own text prompts are routed", () => {
  assert.equal(n.taskOfPrompt("You are an elite strength & conditioning coach. Design…"), "workout_plan");
  assert.equal(n.taskOfPrompt("  You are an elite, highly critical AI personal trainer and…"), "nutrition_plan");
  assert.equal(n.taskOfPrompt("Analyze this food image"), null);
  assert.equal(n.taskOfChat("You are NEXUS AI, a friendly…"), "chat");
  assert.equal(n.taskOfChat("Summarize this"), null);
});

test("off without a URL, workout plans by default, list honoured", () => {
  assert.deepEqual(n.enabledTasks({}), []);
  assert.deepEqual(n.enabledTasks(ON), ["workout_plan"]);
  assert.deepEqual(n.enabledTasks({ ...ON, NEXUS_LLM_TASKS: "nutrition_plan, bogus" }), ["nutrition_plan"]);
  assert.equal(n.isEnabledFor(null, ON), false);
});

test("Gemini history becomes OpenAI messages", () => {
  assert.deepEqual(
    n.toMessages({ system: "S", history: [{ role: "user", text: "hi" }, { role: "model", text: "yo" }, { role: "user" }], message: "q" }),
    [{ role: "system", content: "S" }, { role: "user", content: "hi" },
      { role: "assistant", content: "yo" }, { role: "user", content: "q" }]
  );
});

function withFetch(fn, impl) {
  const orig = global.fetch;
  global.fetch = impl;
  return fn().finally(() => { global.fetch = orig; });
}

const reply = (content, status = 200) => async () => ({
  ok: status === 200, status,
  json: async () => ({ choices: [{ message: { content } }] }),
  text: async () => "err",
});

test("a good reply is returned", () => withFetch(async () => {
  assert.equal(await n.tryComplete("chat", [{ role: "user", content: "q" }], {}, { ...ON, NEXUS_LLM_TASKS: "chat" }), "أهلا");
}, reply("أهلا")));

test("broken JSON, errors and disabled tasks fall back (null)", async () => {
  await withFetch(async () => {
    assert.equal(await n.tryComplete("workout_plan", [], { jsonOnly: true }, ON), null);
  }, reply("{\"days\":["));
  await withFetch(async () => {
    assert.equal(await n.tryComplete("workout_plan", [], {}, ON), null);
  }, reply("x", 503));
  assert.equal(await n.tryComplete("nutrition_plan", [], {}, ON), null);
});
