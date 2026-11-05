// node --test functions/nexus_llm.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const n = require("./nexus_llm");

const ON = { NEXUS_LLM_URL: "https://nexus-llm.run.app/", NEXUS_LLM_AUTH: "none" };

test("only the app's own text prompts are routed", () => {
  assert.equal(n.taskOfPrompt("You are an elite strength & conditioning coach. Design…"), "workout_plan");
  assert.equal(n.taskOfPrompt("  You are an elite, highly critical AI personal trainer and…"), "nutrition_plan");
  assert.equal(n.taskOfPrompt("Analyze this food image"), null);
  assert.equal(n.taskOfChat("You are NEXUS AI, a friendly…", "كيف أنام أحسن بالليل؟"), "chat");
  assert.equal(n.taskOfChat("Summarize this"), null);
});

test("chat about exercises or food amounts stays on Gemini", () => {
  const sys = "You are NEXUS AI, a friendly…";
  for (const q of ["قديش لازم آكل بروتين باليوم؟", "كم يوم أتمرن بالأسبوع؟", "مين ربح كاس العالم؟",
    "كم مي لازم أشرب؟", "How much protein do I need?"]) {
    assert.equal(n.taskOfChat(sys, q), "chat", q);
  }
  for (const q of ["شو بديل للبنش برس إذا ما في بار؟", "تمرين Barbell Squat لأي عضلة؟",
    "قديش سعرات 150 غرام رز؟", "كم بروتين في 100غ تونة؟", "What muscles does the deadlift work?",
    "How many calories in 200g of chicken?", "شو أفضل تمرين للصدر؟",
    "عضلات رجلي بتوجعني بعد التمرين", "عندي ألم بالركبة شو أعمل؟", "My knee hurts after running",
    "مرحبا", "التغذية", "تقدّمي", "إصابة أو ألم", "Hi coach"]) {
    assert.equal(n.taskOfChat(sys, q), null, q);
  }
});

test("with the player file, greetings, chips and questions about the player go to the model", () => {
  const sys = "You are NEXUS AI, a friendly…\n\nHere is the user's current data:\nUser Name: ريم\n\nFULL PLAYER FILE (from the app; …):\n[BODY]";
  for (const q of ["مرحبا", "📋 تمرين اليوم", "🍗 التغذية", "📊 التقدّم", "Hi coach", "قديش باقي على اشتراكي؟",
    "شو ضايل علي تمارين هالأسبوع؟", "كم سعرة ضايلي اليوم؟", "How many calories have I eaten today?",
    "شو بتنصحني آكل قبل التمرين؟", "غير هيك كيف حالك؟"]) {
    assert.equal(n.taskOfChat(sys, q), "chat", q);
  }
  for (const q of ["شو بديل للبنش برس إذا ما في بار؟", "تمرين Barbell Squat لأي عضلة؟", "قديش سعرات 150 غرام رز؟",
    "What muscles does the deadlift work?", "How many calories in a banana?", "عندي ألم بالركبة شو أعمل؟",
    "My knee hurts after running", "إصابة أو ألم",
    // the reply ends with an action line for the app (chat_actions.dart)
    "شو أفضل تمرين للصدر؟", "بدي تمرين مفيد للظهر", "What's a good exercise for my back?",
    "غيّر تمرين الليغ برس", "عدّل الجدول", "اعطيني جدول امشي عليه هالأسبوع", "بدي خطة جديدة",
    "Change my plan please", "Can you make me a new program?"]) {
    assert.equal(n.taskOfChat(sys, q), null, q);
  }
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
  const busy = { role: "model", text: "الخادم مشغول حالياً. انتظر ثواني وحاول مرة أخرى." };
  const long = [1, 2, 3, 4, 5, 6].map((i) => ({ role: i % 2 ? "user" : "model", text: "m" + i }));
  assert.deepEqual(n.toMessages({ history: [...long, busy], message: "q" }).map((m) => m.content),
    ["m3", "m4", "m5", "m6", "q"]);
  assert.deepEqual(n.toMessages({ system: "a\r\nb", message: "c\rd" }),
    [{ role: "system", content: "a\nb" }, { role: "user", content: "c\nd" }]);
  assert.deepEqual(
    n.toMessages({ system: "You are NEXUS AI\n\n[APP ACTIONS]\nThe app can act…\n- Push A: Leg Press\n[/APP ACTIONS]", message: "q" })[0],
    { role: "system", content: "You are NEXUS AI" });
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

test("warm: off without a URL, GETs /health, false on failure", async () => {
  assert.equal(await n.warm({}), false);
  const realFetch = global.fetch;
  try {
    let url;
    global.fetch = async (u) => { url = u; return { ok: true }; };
    assert.equal(await n.warm(ON), true);
    assert.equal(url, "https://nexus-llm.run.app/health");
    global.fetch = async () => { throw new Error("down"); };
    assert.equal(await n.warm(ON), false);
  } finally {
    global.fetch = realFetch;
  }
});

test("tryOwn: off without a URL, null on failure, text on success", async () => {
  assert.equal(await n.tryOwn([{ role: "user", content: "q" }], {}, {}), null);
  const realFetch = global.fetch;
  try {
    global.fetch = async () => ({ ok: false, status: 503, text: async () => "down" });
    assert.equal(await n.tryOwn([{ role: "user", content: "q" }], {}, ON), null);
    let sent;
    global.fetch = async (_url, init) => {
      sent = JSON.parse(init.body);
      return { ok: true, json: async () => ({ choices: [{ message: { content: "4 أيام" } }] }) };
    };
    // On even when NEXUS_LLM_TASKS leaves chat out.
    assert.equal(await n.tryOwn([{ role: "user", content: "q" }], { maxTokens: 160 },
      { ...ON, NEXUS_LLM_TASKS: "workout_plan" }), "4 أيام");
    assert.equal(sent.max_tokens, 160);
  } finally {
    global.fetch = realFetch;
  }
});
