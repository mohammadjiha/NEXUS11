// Food-photo analysis: the pure parts (prompt, parsing, macro checks), kept
// out of index.js so they can be tested without Firebase.
//
// Gemini does all of it: it names each item on the plate, estimates its
// grams and its calories/macros per 100 g. Accuracy comes from the prompt
// (scale references, hidden oil, how Jordanian dishes are made), temperature
// 0 (the same photo gives the same answer), a 4/4/9 kcal-per-gram check on
// every item, and the player confirming the grams in the app.

const MAX_ITEMS = 8;
const MIN_GRAMS = 1;
const MAX_GRAMS = 2500;

function num(v, fallback = 0) {
  const n = typeof v === "number" ? v : parseFloat(v);
  return Number.isFinite(n) ? n : fallback;
}

function round1(n) {
  return Math.round(n * 10) / 10;
}

function buildPrompt({ lang = "en", hint = "" } = {}) {
  const ar = lang === "ar";
  const cleanHint = String(hint || "").replace(/\s+/g, " ").trim().slice(0, 200);
  return [
    "You are a registered dietitian who logs meals from photos for a fitness app in Jordan.",
    "Most meals are Levantine/Jordanian home food, street food, or restaurant food.",
    "",
    "Work through it carefully:",
    "1. List every separate food or drink visible (rice, meat, salad, bread, sauce, drink...).",
    "   A composed dish that is normally eaten as one thing (mansaf, maqluba, shawarma sandwich, burger) is ONE item.",
    "   Name the preparation exactly: grilled vs fried, with vs without skin, white vs brown, with sauce or dry.",
    "2. Estimate the EDIBLE weight in grams actually on the plate (not bones, peels, the plate).",
    "   Use scale references: dinner plate ~26 cm, side plate ~20 cm, fork ~19 cm, spoon ~15 cm,",
    "   a hand, a phone, a can (330 ml), an Arabic bread loaf ~22 cm. Judge depth/height, not only area.",
    "   Typical weights: cooked rice ~160 g per cup; one Arabic pita 60-90 g; one falafel ball ~17 g;",
    "   one egg ~50 g; a home plate of mansaf or maqluba 350-550 g; a shawarma sandwich 200-300 g.",
    "3. Give calories, protein, carbs and fat PER 100 g for the item AS COOKED AND SERVED.",
    "   Count the oil, ghee, butter, tahini or dressing that home and restaurant cooking uses:",
    "   fried and Levantine home dishes carry more fat than plain versions; do not use raw-ingredient values.",
    "   calories must agree with 4*protein + 4*carbs + 9*fat.",
    "",
    "Return STRICT JSON only:",
    "{",
    '  "is_food": true,',
    '  "items": [',
    "    {",
    '      "name_en": "Grilled chicken breast",',
    '      "name_ar": "صدر دجاج مشوي",',
    '      "grams": 150,',
    '      "grams_low": 120,',
    '      "grams_high": 180,',
    '      "confidence": 0.8,',
    '      "per_100g": { "calories": 165, "protein_g": 31, "carbs_g": 0, "fat_g": 3.6, "fiber_g": 0 }',
    "    }",
    "  ]",
    "}",
    'If the photo shows no food, return {"is_food": false, "items": []}.',
    "confidence is 0..1: how sure you are of BOTH the food and the grams.",
    "name_ar must be natural Arabic; name_en natural English.",
    ar ? "The user reads Arabic." : null,
    cleanHint
      ? "\nTHE USER SAYS THE PHOTO CONTAINS: \"" + cleanHint + "\". Trust this for WHAT the food is; still estimate the grams from the photo."
      : null,
  ].filter((l) => l !== null).join("\n");
}

// Atwater check. When the stated calories disagree with protein/carbs/fat by
// more than 25 %, the macros are usually the better half of the guess, so the
// calories are recomputed from them. (Alcohol and fibre are ignored: rare on
// a plate photo, and the error stays small.)
function saneMacros(p) {
  const out = {
    calories: Math.max(0, num(p && p.calories)),
    protein: Math.max(0, num(p && (p.protein_g ?? p.protein))),
    carbs: Math.max(0, num(p && (p.carbs_g ?? p.carbs))),
    fat: Math.max(0, num(p && (p.fat_g ?? p.fat))),
    fiber: Math.max(0, num(p && (p.fiber_g ?? p.fiber))),
  };
  // Nothing in food is denser than pure fat (~900 kcal / 100 g).
  out.protein = Math.min(out.protein, 100);
  out.carbs = Math.min(out.carbs, 100);
  out.fat = Math.min(out.fat, 100);
  const fromMacros = 4 * out.protein + 4 * out.carbs + 9 * out.fat;
  if (fromMacros > 0) {
    const off = Math.abs(out.calories - fromMacros) / fromMacros;
    if (out.calories <= 0 || off > 0.25) out.calories = fromMacros;
  }
  out.calories = Math.min(out.calories, 900);
  return {
    calories: round1(out.calories),
    protein: round1(out.protein),
    carbs: round1(out.carbs),
    fat: round1(out.fat),
    fiber: round1(out.fiber),
  };
}

function clampGrams(g) {
  const n = num(g, NaN);
  if (!Number.isFinite(n)) return null;
  return Math.round(Math.min(MAX_GRAMS, Math.max(MIN_GRAMS, n)));
}

function stripFences(text) {
  return String(text || "").replace(/```json/gi, "").replace(/```/g, "").trim();
}

// Turns the model's JSON into the items the app shows.
function parseAnalysis(text) {
  let raw;
  try {
    raw = JSON.parse(stripFences(text));
  } catch (_) {
    return { isFood: false, items: [], error: "bad_json" };
  }
  if (Array.isArray(raw)) raw = { items: raw };
  if (!raw || typeof raw !== "object") return { isFood: false, items: [], error: "bad_json" };
  if (raw.error) return { isFood: false, items: [] };

  const list = Array.isArray(raw.items) ? raw.items.slice(0, MAX_ITEMS) : [];
  const items = [];
  for (const it of list) {
    if (!it || typeof it !== "object") continue;
    const grams = clampGrams(it.grams);
    if (grams == null) continue;
    const nameEn = String(it.name_en || "").trim();
    const nameAr = String(it.name_ar || "").trim();
    if (!nameEn && !nameAr) continue;
    const low = clampGrams(it.grams_low);
    const high = clampGrams(it.grams_high);
    const confidence = Math.max(0, Math.min(1, num(it.confidence, 0.5)));
    items.push({
      foodId: null,
      source: "ai",
      nameEn,
      nameAr,
      seenAs: nameAr || nameEn,
      emoji: "🍽️",
      grams,
      gramsLow: low != null && low <= grams ? low : null,
      gramsHigh: high != null && high >= grams ? high : null,
      confidence: Math.round(confidence * 100) / 100,
      per100: saneMacros(it.per_100g),
      portions: [],
    });
  }
  return { isFood: items.length > 0, items };
}

module.exports = {
  buildPrompt,
  saneMacros,
  parseAnalysis,
  MAX_ITEMS,
};
