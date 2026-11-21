// Cloud Functions: ai. Loaded by index.js.

const functions = require("firebase-functions");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const nexusLlm = require("./nexus_llm");
const trainingLog = require("./training_log");
const geminiConfig = require("./gemini_config");
const foodPhoto = require("./food_photo");
const {
  _assertCanManageGym,
} = require("./shared");


// ════════════════════════════════════════════════════════════════════════════
// Gemini AI proxy — the app never holds a key; every AI call comes here.
//
// Two ways to reach Gemini, tried in this order:
//  1. Vertex AI (Google Cloud), as this project's own service account — no API
//     key at all, billed on the project's normal monthly Cloud bill. Needs the
//     "Vertex AI API" enabled on the project.
//  2. The Gemini Developer API (AI Studio) with GEMINI_API_KEY (Secret
//     Manager) — the fallback. Since 2026 it runs on PREPAID credits: when the
//     balance hits $0 every key stops at once (HTTP 402 / 429 "prepayment
//     credits are depleted") until someone tops it up. That is what stopped
//     every AI feature, and why it is no longer the only way in.
//
// GEMINI_PROVIDER (functions/.env, optional): "auto" (default: Vertex, then
// the key), "vertex" (Vertex only) or "studio" (the key only).
// VERTEX_LOCATION (optional): the Vertex location, default "global". Newer
// Gemini models are served on "global" and the us/eu multi-regions, not on
// single regions like us-central1.
// GEMINI_MODEL (optional): the model, default "gemini-3.8-flash". Gemini 2.5
// was shut down on Vertex on 2026-10-20 and answered 404 from then on.
// GEMINI_FORM_MODEL (optional): a cheaper model for the form check only, e.g.
// a Flash-Lite one (gemini_config.js). Unset = GEMINI_MODEL. If it fails the
// request, that check is answered by GEMINI_MODEL instead.
// ════════════════════════════════════════════════════════════════════════════

const GEMINI_DEFAULT_MODEL = String(process.env.GEMINI_MODEL || "gemini-3.8-flash").trim();

function _geminiProvider() {
  const p = String(process.env.GEMINI_PROVIDER || "auto").trim().toLowerCase();
  return p === "vertex" || p === "studio" ? p : "auto";
}

function _projectId() {
  if (process.env.GCLOUD_PROJECT) return process.env.GCLOUD_PROJECT;
  if (process.env.GCP_PROJECT) return process.env.GCP_PROJECT;
  try {
    return JSON.parse(process.env.FIREBASE_CONFIG || "{}").projectId || "";
  } catch (_) {
    return "";
  }
}

// The service account's OAuth token for Vertex, reused until a minute before
// it expires (the metadata server hands out ~1 h tokens).
let _vertexToken = null;
let _vertexTokenExp = 0;
async function _vertexAccessToken() {
  if (_vertexToken && Date.now() < _vertexTokenExp) return _vertexToken;
  const { applicationDefault } = require("firebase-admin/app");
  const t = await applicationDefault().getAccessToken();
  _vertexToken = t.access_token;
  _vertexTokenExp = Date.now() + Math.max(0, (t.expires_in || 0) - 60) * 1000;
  return _vertexToken;
}

// Vertex reads the camelCase JSON names; the bodies below were written with
// the Developer API's snake_case inline_data / mime_type. Same request.
function _toVertexBody(body) {
  const fixPart = (p) => {
    if (!p || !p.inline_data) return p;
    const d = p.inline_data;
    return { inlineData: { mimeType: d.mime_type || d.mimeType, data: d.data } };
  };
  const out = Object.assign({}, body);
  out.contents = (body.contents || []).map((c) =>
    Object.assign({}, c, { parts: (c.parts || []).map(fixPart) }));
  if (body.systemInstruction) {
    out.systemInstruction = Object.assign({}, body.systemInstruction, {
      parts: (body.systemInstruction.parts || []).map(fixPart),
    });
  }
  return out;
}

// Turns an upstream failure into a Callable error whose code survives the
// trip to the app with its message intact (an "internal" code would be
// replaced by a bare "INTERNAL") and tells the app whether retrying helps.
// The app maps these sentinels to its own wording (gemini_proxy_service.dart).
function _aiHttpsError(status) {
  if (status === 429 || status === 402) {
    // Quota exhausted, or (402 / 429 "depleted") the prepaid credits ran
    // out — retrying won't help until quota resets / the account is topped up.
    return new functions.https.HttpsError("resource-exhausted", "AI_QUOTA_EXCEEDED");
  }
  if (status === 403 || status === 401) {
    // Key rejected, API disabled, or billing not enabled on the project.
    return new functions.https.HttpsError("permission-denied", "AI_NOT_AUTHORIZED");
  }
  if (status === 400 || status === 404) {
    // Malformed request, an invalid key value, or a model the region lacks.
    return new functions.https.HttpsError("failed-precondition", "AI_BAD_REQUEST");
  }
  if (status >= 500) {
    // Gemini itself is down — this one IS worth retrying.
    return new functions.https.HttpsError("unavailable", "AI_UPSTREAM_DOWN");
  }
  return new functions.https.HttpsError("unknown", "AI_ERROR_" + status);
}

// One POST to a generateContent URL → the plain text, or a thrown HttpsError.
// [label] tags the log line with the route that failed.
async function _postGemini(label, url, headers, body) {
  let resp;
  try {
    resp = await fetch(url, {
      method: "POST",
      headers: Object.assign({ "Content-Type": "application/json" }, headers),
      body: JSON.stringify(body),
    });
  } catch (e) {
    console.error("[gemini:" + label + "] request failed: " + e.message);
    throw new functions.https.HttpsError("unavailable", "AI request failed: " + e.message);
  }

  if (!resp.ok) {
    const errText = await resp.text().catch(() => "");
    // ALWAYS log the real upstream reason — the app only ever sees the
    // sentinel, so without this line the cause (e.g. "prepayment credits
    // are depleted", "Vertex AI API has not been used in project …") would
    // be visible nowhere.
    console.error(
      "[gemini:" + label + "] upstream " + resp.status + ": " + errText.slice(0, 800)
    );
    throw _aiHttpsError(resp.status);
  }

  const json = await resp.json();
  const parts = json &&
    json.candidates &&
    json.candidates[0] &&
    json.candidates[0].content &&
    json.candidates[0].content.parts;
  return Array.isArray(parts)
    ? parts.map((p) => (p && p.text ? p.text : "")).join("")
    : "";
}

async function _callVertex(model, body) {
  const project = _projectId();
  if (!project) {
    throw new functions.https.HttpsError("failed-precondition", "AI_NOT_CONFIGURED");
  }
  const location = String(process.env.VERTEX_LOCATION || "global").trim();
  const host = location === "global"
    ? "aiplatform.googleapis.com"
    : location + "-aiplatform.googleapis.com";
  const url =
    "https://" + host + "/v1/projects/" + encodeURIComponent(project) +
    "/locations/" + encodeURIComponent(location) +
    "/publishers/google/models/" + encodeURIComponent(model) +
    ":generateContent";
  let token;
  try {
    token = await _vertexAccessToken();
  } catch (e) {
    console.error("[gemini:vertex] no access token: " + e.message);
    throw new functions.https.HttpsError("permission-denied", "AI_NOT_AUTHORIZED");
  }
  return _postGemini("vertex", url, { Authorization: "Bearer " + token },
    _toVertexBody(body));
}

async function _callStudio(model, body) {
  const key = String(process.env.GEMINI_API_KEY || "").trim();
  if (!key) {
    throw new functions.https.HttpsError(
      "failed-precondition",
      "AI is not configured on the server (missing GEMINI_API_KEY)."
    );
  }
  const url =
    "https://generativelanguage.googleapis.com/v1beta/models/" +
    encodeURIComponent(model) + ":generateContent";
  // The key goes in a header, not the URL, so it can't end up in a log line.
  return _postGemini("studio", url, { "x-goog-api-key": key }, body);
}

// Calls Gemini (see the routes above) and returns the plain text.
async function _callGemini(model, body) {
  const m = model || GEMINI_DEFAULT_MODEL;
  const provider = _geminiProvider();
  if (provider === "studio") return _callStudio(m, body);
  if (provider === "vertex") return _callVertex(m, body);

  try {
    return await _callVertex(m, body);
  } catch (vertexErr) {
    // Vertex not set up yet (API off, no permission) or failing: the key is
    // the fallback. When there is no key either, report Vertex's own error.
    if (!String(process.env.GEMINI_API_KEY || "").trim()) throw vertexErr;
    console.warn("[gemini] Vertex failed (" + (vertexErr.message || vertexErr) +
      ") — falling back to the API key.");
    return _callStudio(m, body);
  }
}

// ─── Gemini per-user rate limiting ────────────────────────────────────────────
// geminiGenerate/geminiChat proxy every AI call through the server (so the API
// key never reaches the client), but until now neither one capped how often a
// single signed-in user could call them. Since each call spends real Gemini
// API quota/cost, an abusive or just-buggy client (a retry loop, a scripted
// caller reusing a stolen ID token, etc.) could hammer either endpoint with no
// server-side limit at all — this is the same class of gap the
// checkLoginLock/recordLoginResult brute-force lockout above already closes
// for login attempts, just never extended to these two functions.
//
// Tracked in /geminiRateLimits/{uid} — Admin SDK only, firestore.rules denies
// all client access to this collection (same pattern as /loginAttempts).
const GEMINI_RATE_WINDOW_MS = 60 * 1000; // 1 minute rolling window
const GEMINI_RATE_MAX_CALLS = 20; // per user, per window — generous for normal
// chat/food-photo/inbody-scan usage, but caps a runaway loop's blast radius.

// Throws HttpsError("resource-exhausted", ...) if this uid has already made
// GEMINI_RATE_MAX_CALLS calls (across geminiGenerate + geminiChat combined —
// they hit the same GEMINI_API_KEY quota either way) within the current
// window; otherwise records this call and returns normally.
// The super admin's two AI switches: config/app.aiEnabled (the whole
// platform) and users/{uid}.aiDisabled (one person who abuses it). Cached for
// a minute, like the blocked words, so it costs no extra read per call.
let _aiSwitchCache = { at: 0, on: true, caps: null };

// ─── AI spend limits ──────────────────────────────────────────────────────────
// The per-minute window above stops a runaway loop, but on its own it still
// lets one account make 20 × 60 × 24 calls a day, and nothing caps the whole
// platform. Two daily ceilings close that, both editable by the super admin in
// config/app without a deploy:
//   aiDailyPerUser   — calls one person may make per day (Amman day).
//   aiDailyGlobalCap — calls the whole platform may make per day; past it
//                      every AI feature pauses until midnight, so a bug or an
//                      attack can never run the bill past a known amount.
// Counted in /aiUsage/{day} (Admin SDK only, closed in firestore.rules).
const AI_DAILY_PER_USER_DEFAULT = 150;
const AI_DAILY_GLOBAL_DEFAULT = 5000;

function _positiveInt(v, fallback) {
  const n = Number(v);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : fallback;
}

// The two daily ceilings, read from the config/app document's data.
function _aiCaps(cfg) {
  const d = cfg || {};
  return {
    perUser: _positiveInt(d.aiDailyPerUser, AI_DAILY_PER_USER_DEFAULT),
    global: _positiveInt(d.aiDailyGlobalCap, AI_DAILY_GLOBAL_DEFAULT),
  };
}

// "YYYY-MM-DD" in Amman time, so the daily limits reset at the users' midnight.
function _aiDayKey(ms) {
  return new Date(ms + 3 * 3600 * 1000).toISOString().slice(0, 10);
}

async function _assertAiAllowed(db, uid) {
  if (Date.now() - _aiSwitchCache.at > 60 * 1000) {
    let on = true;
    let cfgData = null;
    try {
      const cfg = await db.collection("config").doc("app").get();
      cfgData = cfg.exists ? cfg.data() : null;
      on = !(cfgData && cfgData.aiEnabled === false);
    } catch (_) {}
    _aiSwitchCache = { at: Date.now(), on, caps: _aiCaps(cfgData) };
  }
  if (!_aiSwitchCache.on) {
    throw new functions.https.HttpsError("unavailable", "AI_DISABLED_GLOBAL");
  }
  const me = await db.collection("users").doc(uid).get();
  if (me.exists && me.data().aiDisabled === true) {
    throw new functions.https.HttpsError("permission-denied", "AI_DISABLED_USER");
  }
  return _aiSwitchCache.caps || _aiCaps(null);
}

async function _enforceGeminiRateLimit(uid, kind = "other") {
  const db = getFirestore();
  const caps = await _assertAiAllowed(db, uid);
  const ref = db.collection("geminiRateLimits").doc(uid);
  const now = Date.now();
  const month = new Date(now).toISOString().slice(0, 7);
  const day = _aiDayKey(now);
  const globalRef = db.collection("aiUsage").doc(day);

  await db.runTransaction(async (tx) => {
    const [snap, globalSnap] = await Promise.all([tx.get(ref), tx.get(globalRef)]);
    const d = snap.exists ? snap.data() : {};

    // Platform-wide daily budget first: past it nobody gets a call today.
    const globalCalls = globalSnap.exists ? (globalSnap.data().calls || 0) : 0;
    if (globalCalls >= caps.global) {
      throw new functions.https.HttpsError("resource-exhausted", "AI_BUDGET_REACHED");
    }
    // Then this person's daily allowance.
    const dayCalls = d.day === day ? (d.dayCalls || 0) : 0;
    if (dayCalls >= caps.perUser) {
      throw new functions.https.HttpsError("resource-exhausted", "AI_DAILY_LIMIT");
    }
    const windowStartMs = d.windowStart ? d.windowStart.toMillis() : 0;
    const windowExpired = now - windowStartMs > GEMINI_RATE_WINDOW_MS;

    const count = windowExpired ? 0 : (d.count || 0);
    if (count >= GEMINI_RATE_MAX_CALLS) {
      const retryAfterMs = GEMINI_RATE_WINDOW_MS - (now - windowStartMs);
      // Sentinel + seconds. This shares the "resource-exhausted" code with the
      // upstream credit/quota failure in _callGemini, so the two MUST stay
      // distinguishable by message — otherwise a user who simply clicked too
      // fast is told the account is out of credit.
      throw new functions.https.HttpsError(
        "resource-exhausted",
        "AI_RATE_LIMITED:" + Math.max(1, Math.ceil(retryAfterMs / 1000))
      );
    }

    // Usage, for the super admin's AI screen: all-time, this month (reset
    // when the month changes), and per feature.
    const sameMonth = d.month === month;
    tx.set(
      ref,
      {
        count: count + 1,
        windowStart: windowExpired ? new Date(now) : (d.windowStart || new Date(now)),
        updatedAt: FieldValue.serverTimestamp(),
        totalCalls: FieldValue.increment(1),
        month,
        monthCalls: sameMonth ? FieldValue.increment(1) : 1,
        byKind: sameMonth
          ? { [kind]: FieldValue.increment(1) }
          : { [kind]: 1 },
        lastCallAt: FieldValue.serverTimestamp(),
        day,
        dayCalls: dayCalls + 1,
      },
      sameMonth ? { merge: true } : { mergeFields: [
        "count", "windowStart", "updatedAt", "totalCalls", "month",
        "monthCalls", "byKind", "lastCallAt", "day", "dayCalls",
      ] }
    );
    tx.set(
      globalRef,
      { calls: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() },
      { merge: true }
    );
  });
}

// ─── geminiGenerate ───────────────────────────────────────────────────────────
// One-shot generation. Input: { model?, prompt, fileBase64?, mimeType?, jsonOnly? }
exports.geminiGenerate = functions
  .runWith({
    timeoutSeconds: 120,
    memory: "1GB",
    secrets: ["GEMINI_API_KEY"],
    // App Check: kept false because the app intentionally skips App Check in
    // debug builds. Set to true for production once you register an App Check
    // debug token in the Firebase console (otherwise debug calls are rejected).
    enforceAppCheck: false,
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "generate");

    const prompt = data && data.prompt ? String(data.prompt) : "";
    const fileBase64 = data && data.fileBase64 ? String(data.fileBase64) : "";
    const mimeType = data && data.mimeType ? String(data.mimeType) : "";
    if (geminiConfig.overLimit({ prompt, fileBase64 })) {
      throw new functions.https.HttpsError("invalid-argument", "Request too large.");
    }
    // The form check may run on its own, cheaper model (GEMINI_FORM_MODEL).
    const model = geminiConfig.formCheckModel({
      requestedModel: data && data.model ? String(data.model) : "",
      defaultModel: GEMINI_DEFAULT_MODEL,
      prompt,
      mimeType,
      hasFile: !!fileBase64,
    });

    const parts = [];
    if (prompt) parts.push({ text: prompt });
    if (fileBase64 && mimeType) {
      parts.push({ inline_data: { mime_type: mimeType, data: fileBase64 } });
    }
    if (parts.length === 0) {
      throw new functions.https.HttpsError("invalid-argument", "Nothing to generate.");
    }

    // NEXUS's own model first for the text tasks it was trained on.
    // A plan may wait 75 s for it (a cold start is most of that): the
    // function and the app give the call 120 s, and Gemini needs well under
    // the 45 s left when it has to answer instead.
    if (!fileBase64) {
      const task = nexusLlm.taskOfPrompt(prompt);
      const own = await nexusLlm.tryComplete(
        task,
        nexusLlm.toMessages({ message: prompt }),
        {
          jsonOnly: !!(data && data.jsonOnly),
          timeoutMs: task === "nutrition_plan" || task === "workout_plan" ? 75000 : 0,
        }
      );
      if (own) return { text: own };
    }

    const body = { contents: [{ role: "user", parts }] };
    // JSON when asked; the form check also thinks at low (gemini_config.js).
    const generationConfig = geminiConfig.generateConfig({
      model,
      mimeType,
      hasFile: !!fileBase64,
      jsonOnly: !!(data && data.jsonOnly),
      prompt,
    });
    if (generationConfig) body.generationConfig = generationConfig;

    let text;
    try {
      text = await _callGemini(model, body);
    } catch (err) {
      // A model that turns the form check down (a GEMINI_FORM_MODEL the
      // region lacks, or a setting it rejects; a 400/404, not billed) gets
      // one more try on the default model with Gemini's defaults, so a form
      // check never breaks over them.
      const g = body.generationConfig || {};
      const formCheck = geminiConfig.isFormCheck({ prompt, mimeType, hasFile: !!fileBase64 });
      if (!formCheck || !err || err.message !== "AI_BAD_REQUEST") throw err;
      console.warn("[gemini] form check on " + model + " rejected — retrying on " +
        GEMINI_DEFAULT_MODEL + " with defaults.");
      delete g.thinkingConfig;
      delete g.mediaResolution;
      text = await _callGemini(GEMINI_DEFAULT_MODEL, body);
    }
    // Kept as training data for NEXUS's own model when logging is on and the
    // player opted in (training_log.js). Text tasks only, never a photo.
    if (!fileBase64) {
      await trainingLog.maybeLog(getFirestore(), context.auth.uid, trainingLog.taskForLog(prompt),
        nexusLlm.toMessages({ message: prompt }), text);
    }
    return { text };
  });

exports.analyzeFoodPhoto = functions
  .runWith({
    timeoutSeconds: 60,
    memory: "1GB",
    secrets: ["GEMINI_API_KEY"],
    enforceAppCheck: false,
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const imageBase64 = data && data.imageBase64 ? String(data.imageBase64) : "";
    const mimeType = data && data.mimeType ? String(data.mimeType) : "image/jpeg";
    if (!imageBase64 || !/^image\/(jpeg|png|webp|heic|heif)$/.test(mimeType)) {
      throw new functions.https.HttpsError("invalid-argument", "An image is required.");
    }
    // ~6 MB of base64. The app sends ~1280 px JPEGs, well under this.
    if (imageBase64.length > 8 * 1024 * 1024) {
      throw new functions.https.HttpsError("invalid-argument", "Image too large.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "food_photo");

    const prompt = foodPhoto.buildPrompt({
      lang: data && data.lang === "ar" ? "ar" : "en",
      hint: data && data.hint ? String(data.hint) : "",
    });
    const body = {
      contents: [{
        role: "user",
        parts: [
          { inline_data: { mime_type: mimeType, data: imageBase64 } },
          { text: prompt },
        ],
      }],
      // Same photo, same answer: no sampling noise in the grams.
      generationConfig: { responseMimeType: "application/json", temperature: 0 },
    };
    const text = await _callGemini(GEMINI_DEFAULT_MODEL, body);
    const result = foodPhoto.parseAnalysis(text);
    return { isFood: result.isFood, items: result.items };
  });

// ─── aiTrainingText ───────────────────────────────────────────────────────────
// The AI only EXPLAINS and SUMMARIZES training — it never decides it.
//   kind "why"     — why an exercise is in the plan, from the facts the app
//                    sends (exercise, muscle, main lift or not, goal, level,
//                    sets/reps/reps-in-reserve, joint actions);
//   kind "monthly" — a short summary of a month from the progress report's
//                    numbers.
// The model sees only those facts and is told not to diagnose, treat,
// prescribe, give nutrition numbers, change the plan or invent numbers.
// Cached in users/{uid}/aiNotes/{key} by the facts' hash, so the same
// question is answered once. The player, or staff of their gym, may ask.
const AI_TRAINING_SYSTEM = {
  ar: [
    "إنت مساعد داخل تطبيق نادي رياضي. شغلك بس تشرح أو تلخّص، معتمد على الحقائق اللي بالـ JSON وبس.",
    "ممنوع: أي تشخيص طبي، علاج أو تأهيل، أدوية أو مكمّلات، أرقام سعرات أو خطط أكل، تغيير الخطة أو اقتراح أوزان أو عدّات أو تمارين جديدة، أو أي رقم مش موجود بالحقائق.",
    "إذا بالحقائق ألم أو إصابة: جملة وحدة بتنصحه يحكي مع مدربه أو دكتور، بدون تفاصيل.",
    "الأسلوب: لهجة أردنية بسيطة ومشجّعة، جمل قصيرة، بدون عناوين ولا نقاط ولا إيموجي.",
  ].join("\n"),
  en: [
    "You are an assistant inside a gym app. Your only job is to explain or summarize, using ONLY the facts in the JSON.",
    "Never: diagnose anything, suggest treatment or rehab, medication or supplements, calorie or meal numbers, change the plan or suggest new weights, reps or exercises, or state any number that is not in the facts.",
    "If the facts mention pain or injury: one sentence advising them to talk to their coach or a doctor, nothing more.",
    "Style: plain, encouraging, short sentences, no headings, no bullet points, no emoji.",
  ].join("\n"),
};

function _aiTrainingPrompt(kind, lang, facts) {
  const json = JSON.stringify(facts);
  if (kind === "why") {
    return lang === "ar"
      ? `اشرح للاعب بـ 2 إلى 3 جمل ليش هاد التمرين موجود بخطته وعلى شو يركّز وهو بيعمله، من هالحقائق:\n${json}`
      : `In 2 to 3 sentences, explain to the player why this exercise is in their plan and what to focus on while doing it, from these facts:\n${json}`;
  }
  return lang === "ar"
    ? `لخّص للاعب شهره بـ 3 إلى 5 جمل من هالأرقام: شو منيح، وشو ممكن يتحسّن بالالتزام أو النوم أو التمرين المنتظم. ما تقترح تغيير بالخطة:\n${json}`
    : `Summarize the player's month in 3 to 5 sentences from these numbers: what went well, and what could improve in consistency, sleep or regular training. Do not suggest plan changes:\n${json}`;
}

exports.aiTrainingText = functions
  .runWith({ timeoutSeconds: 60, memory: "512MB", secrets: ["GEMINI_API_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const kind = String((data && data.kind) || "");
    if (kind !== "why" && kind !== "monthly") {
      throw new functions.https.HttpsError("invalid-argument", "Unknown kind.");
    }
    const lang = data && data.lang === "en" ? "en" : "ar";
    const facts = data && typeof data.facts === "object" && data.facts ? data.facts : null;
    const factsJson = facts ? JSON.stringify(facts) : "";
    if (!facts || factsJson.length > 4000) {
      throw new functions.https.HttpsError("invalid-argument", "Facts missing or too long.");
    }

    const db = getFirestore();
    const caller = context.auth.uid;
    const uid = data && data.uid ? String(data.uid) : caller;
    if (uid !== caller) {
      const player = await db.collection("users").doc(uid).get();
      if (!player.exists) {
        throw new functions.https.HttpsError("not-found", "Player not found.");
      }
      await _assertCanManageGym(db, caller, player.data().gymId || "");
    }

    const crypto = require("crypto");
    const hash = crypto.createHash("sha1").update(`${kind}|${lang}|${factsJson}`).digest("hex").slice(0, 20);
    const key = kind === "monthly"
      ? `monthly_${String(data.key || "").replace(/[^0-9-]/g, "").slice(0, 7) || "x"}_${lang}`
      : `why_${hash}`;
    const ref = db.collection("users").doc(uid).collection("aiNotes").doc(key);
    const cached = await ref.get();
    if (cached.exists && cached.data().hash === hash && cached.data().text) {
      return { text: cached.data().text, cached: true };
    }

    await _enforceGeminiRateLimit(caller, "trainingText");
    const body = {
      systemInstruction: { parts: [{ text: AI_TRAINING_SYSTEM[lang] }] },
      contents: [{ role: "user", parts: [{ text: _aiTrainingPrompt(kind, lang, facts) }] }],
      generationConfig: { temperature: 0.4, maxOutputTokens: 400 },
    };
    const text = String(await _callGemini(GEMINI_DEFAULT_MODEL, body) || "").trim().slice(0, 1500);
    if (!text) {
      throw new functions.https.HttpsError("unavailable", "AI_EMPTY");
    }
    await ref.set({
      kind, lang, hash, text,
      createdAt: FieldValue.serverTimestamp(),
    });
    return { text, cached: false };
  });

// ─── extractMenuDraft ─────────────────────────────────────────────────────────
// Kitchen menu import: a photo, a PDF, or text pasted from WhatsApp → a DRAFT
// list of { name, price, category, description }. Names and prices only, on
// purpose: the model is told NOT to guess calories, macros, ingredients or
// allergens — those must come from the kitchen. Nothing is written here; the
// app shows the draft for editing and saves it hidden (isDraft) until each
// dish is completed and confirmed.
exports.extractMenuDraft = functions
  .runWith({ timeoutSeconds: 120, memory: "1GB", secrets: ["GEMINI_API_KEY"] })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    const db = getFirestore();
    const me = await db.collection("users").doc(context.auth.uid).get();
    const role = String((me.exists && me.data().role) || "").toLowerCase();
    if (!["vendor", "super_admin", "superadmin", "dev"].includes(role)) {
      throw new functions.https.HttpsError("permission-denied", "Kitchens only.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "menuImport");

    const text = String((data && data.text) || "").slice(0, 20000);
    const fileBase64 = String((data && data.fileBase64) || "");
    const mimeType = String((data && data.mimeType) || "");
    const okMime = ["image/jpeg", "image/png", "image/webp", "image/heic", "application/pdf"];
    if (!text && !(fileBase64 && okMime.includes(mimeType))) {
      throw new functions.https.HttpsError("invalid-argument", "Send a photo, a PDF or text.");
    }
    if (fileBase64.length > 14 * 1024 * 1024) {
      throw new functions.https.HttpsError("invalid-argument", "FILE_TOO_BIG");
    }

    const prompt =
      "You read a restaurant / meal-prep kitchen menu (Arabic and/or English). " +
      "Return ONLY JSON: {\"items\":[{\"name\":string,\"price\":number|null," +
      "\"category\":string,\"description\":string}]}. " +
      "Rules: copy dish names exactly as written (keep Arabic as Arabic). " +
      "price = the number in JD/دينار if shown, else null; convert Arabic digits; " +
      "if several sizes, make one item per size with the size in the name. " +
      "category = the menu section heading if any, else \"\". " +
      "description = the short text printed under the dish if any, else \"\". " +
      "Do NOT invent or estimate calories, macros, ingredients or allergens. " +
      "Skip phone numbers, addresses, slogans and delivery fees. Max 150 items.";

    const parts = [{ text: prompt }];
    if (text) parts.push({ text: "MENU TEXT:\n" + text });
    if (fileBase64 && mimeType) parts.push({ inline_data: { mime_type: mimeType, data: fileBase64 } });

    const raw = await _callGemini(GEMINI_DEFAULT_MODEL, {
      contents: [{ role: "user", parts }],
      generationConfig: { responseMimeType: "application/json", temperature: 0 },
    });

    let items = [];
    try {
      const j = JSON.parse(raw);
      items = Array.isArray(j) ? j : (Array.isArray(j.items) ? j.items : []);
    } catch (_) {
      items = [];
    }
    const clean = items
      .map((it) => ({
        name: String((it && it.name) || "").trim().slice(0, 80),
        price: typeof (it && it.price) === "number" && it.price > 0 && it.price < 10000
          ? Math.round(it.price * 100) / 100 : null,
        category: String((it && it.category) || "").trim().slice(0, 40),
        description: String((it && it.description) || "").trim().slice(0, 200),
      }))
      .filter((it) => it.name.length > 0)
      .slice(0, 150);
    return { items: clean };
  });

// ─── warmNexusLlm ─────────────────────────────────────────────────────────────
// Called (without waiting) when the AI coach chat opens: wakes NEXUS's own
// model on Cloud Run so the player's first message doesn't also wait for its
// cold start. Does nothing when the model is off. Returns { warm: bool }.
exports.warmNexusLlm = functions
  .runWith({ timeoutSeconds: 60, memory: "256MB", enforceAppCheck: false })
  .https.onCall(async (_data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    return { warm: await nexusLlm.warm() };
  });

// ─── geminiChat ───────────────────────────────────────────────────────────────
// Multi-turn chat. Input: { model?, systemInstruction?, history?: [{role,text}], message }
// role must be "user" or "model".
exports.geminiChat = functions
  .runWith({
    timeoutSeconds: 60,
    memory: "512MB",
    secrets: ["GEMINI_API_KEY"],
    // See note above — enable in production after registering a debug token.
    enforceAppCheck: false,
  })
  .https.onCall(async (data, context) => {
    if (!context.auth) {
      throw new functions.https.HttpsError("unauthenticated", "Sign in required.");
    }
    await _enforceGeminiRateLimit(context.auth.uid, "chat");

    // Only the server's own model: a caller must not pick a pricier one.
    const model = GEMINI_DEFAULT_MODEL;
    const message = data && data.message ? String(data.message) : "";
    if (!message) {
      throw new functions.https.HttpsError("invalid-argument", "Empty message.");
    }

    const history = Array.isArray(data && data.history) ? data.history : [];
    if (geminiConfig.overLimit({
      message, history,
      systemInstruction: data && data.systemInstruction ? String(data.systemInstruction) : "",
    })) {
      throw new functions.https.HttpsError("invalid-argument", "Request too large.");
    }
    const contents = [];
    for (const h of history) {
      if (!h) continue;
      const role = h.role === "model" ? "model" : "user";
      const text = h.text ? String(h.text) : "";
      if (text) contents.push({ role, parts: [{ text }] });
    }
    contents.push({ role: "user", parts: [{ text: message }] });

    const body = {
      contents,
      generationConfig: { maxOutputTokens: geminiConfig.CHAT_MAX_OUTPUT_TOKENS },
    };
    const sys = data && data.systemInstruction ? String(data.systemInstruction) : "";
    if (sys) body.systemInstruction = { parts: [{ text: sys }] };

    // ownModelOnly: a short in-app tip (the plan setup's «المدرب الذكي»
    // card) that only NEXUS's own model writes. When the model is off or
    // fails the reply is empty and the app keeps its built-in text: no
    // Gemini call for a line the player may not even wait for.
    if (data && data.ownModelOnly === true) {
      const tip = await nexusLlm.tryOwn(
        nexusLlm.toMessages({ system: sys, history, message }),
        { maxTokens: 160, timeoutMs: 25000 }
      );
      return { text: tip || "", source: tip ? "nexus" : "none" };
    }

    const own = await nexusLlm.tryComplete(
      nexusLlm.taskOfChat(sys, message),
      nexusLlm.toMessages({ system: sys, history, message }),
      { maxTokens: 800 }
    );
    if (own) return { text: own };

    const text = await _callGemini(model, body);
    // The coach chats NEXUS's own model can take are kept as training data
    // (training_log.js), names swapped out.
    await trainingLog.maybeLog(getFirestore(), context.auth.uid, nexusLlm.taskOfChat(sys, message),
      nexusLlm.toMessages({ system: sys, history, message }), text);
    return { text };
  });

// For tests only: not enumerable, so index.js does not export it.
Object.defineProperty(exports, "_internals", {
  value: {
    GEMINI_DEFAULT_MODEL,
    _geminiProvider,
    _projectId,
    _vertexToken,
    _vertexTokenExp,
    _vertexAccessToken,
    _toVertexBody,
    _aiHttpsError,
    _postGemini,
    _callVertex,
    _callStudio,
    _callGemini,
    GEMINI_RATE_WINDOW_MS,
    GEMINI_RATE_MAX_CALLS,
    _aiSwitchCache,
    _assertAiAllowed,
    _aiCaps,
    _aiDayKey,
    AI_DAILY_PER_USER_DEFAULT,
    AI_DAILY_GLOBAL_DEFAULT,
    _enforceGeminiRateLimit,
    AI_TRAINING_SYSTEM,
    _aiTrainingPrompt,
  },
});
