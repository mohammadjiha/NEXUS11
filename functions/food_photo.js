// Food-photo analysis: the pure parts (prompt, parsing, macro math), kept out
// of index.js so they can be tested without Firebase.
//
// Why it works this way: a vision model is good at saying WHAT is on the
// plate and roughly HOW MUCH, and bad at remembering how many calories 100 g
// of jameed sauce has. So Gemini only names the items, picks the matching
// food from NEXUS's own database (the curated `foods` collection) and
// estimates grams. The calories and macros then come from that database.
// Gemini's own per-100 g guess is used only for an item the database lacks,
// and even then it is checked against protein/carbs/fat (4/4/9 kcal per g).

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

// Grams in one base serving of a food doc, from servingSize strings like
// "100g", "1 plate (500g)", "1 cup (240ml)". ml is counted as g, which is what
// the app's own FoodModel.baseGrams does for g (and close enough for the
// drinks and soups the database lists in ml).
function baseGramsOf(servingSize) {
  const m = /(\d+(?:\.\d+)?)\s*(g|ml)\b/i.exec(String(servingSize || ""));
  const g = m ? parseFloat(m[1]) : NaN;
  return Number.isFinite(g) && g > 0 ? g : 100;
}

// A database food, reduced to what the analysis needs, with macros per 100 g.
function catalogEntry(id, d) {
  const base = baseGramsOf(d.servingSize);
  const k = 100 / base;
  return {
    id,
    name: String(d.name || ""),
    nameAr: String(d.nameAr || ""),
    emoji: String(d.emoji || "🍽️"),
    per100: {
      calories: round1(num(d.calories) * k),
      protein: round1(num(d.protein) * k),
      carbs: round1(num(d.carbs) * k),
      fat: round1(num(d.fat) * k),
      fiber: round1(num(d.fiber) * k),
    },
    portions: Array.isArray(d.portions)
      ? d.portions
        .map((p) => ({
          label: String((p && p.label) || ""),
          labelAr: String((p && p.labelAr) || ""),
          grams: num(p && p.grams),
        }))
        .filter((p) => p.grams > 0)
      : [],
  };
}

function buildPrompt(catalogIds, { lang = "en", hint = "" } = {}) {
  const ar = lang === "ar";
  const cleanHint = String(hint || "").replace(/\s+/g, " ").trim().slice(0, 200);
  return [
    "You are a registered dietitian who logs meals from photos for a fitness app in Jordan.",
    "Most meals are Levantine/Jordanian home food, street food, or restaurant food.",
    "",
    "TASK",
    "1. List every separate food or drink visible (rice, meat, salad, bread, sauce, drink...).",
    "   A composed dish that is normally eaten as one thing (mansaf, maqluba, shawarma sandwich, burger) is ONE item.",
    "   Include visible oil, butter, tahini or dressing as its own item when it is clearly a separate amount.",
    "2. For each item, pick food_id from the CATALOG below when the catalog has the SAME food with the SAME",
    "   preparation (grilled vs fried, cooked vs raw, with vs without skin). If nothing in the catalog is the",
    "   same food, use null. Never pick a merely similar food.",
    "3. Estimate the EDIBLE weight in grams that is actually on the plate (not bones, peels, the plate).",
    "   Use scale references: dinner plate ~26 cm, side plate ~20 cm, fork ~19 cm, spoon ~15 cm,",
    "   a hand, a phone, a can (330 ml), Arabic bread loaf ~22 cm. Think about depth/height, not only area.",
    "   Cooked rice ~ 160 g per cup; one Arabic pita ~ 60-90 g; one falafel ball ~ 17 g; one egg ~ 50 g.",
    "4. Also give your own per-100 g estimate for every item (used only if food_id is null).",
    "",
    "Return STRICT JSON only:",
    "{",
    '  "is_food": true,',
    '  "items": [',
    "    {",
    '      "name_en": "Grilled chicken breast",',
    '      "name_ar": "صدر دجاج مشوي",',
    '      "food_id": "chicken_breast_grilled_skinless",',
    '      "grams": 150,',
    '      "grams_low": 120,',
    '      "grams_high": 180,',
    '      "confidence": 0.8,',
    '      "per_100g": { "calories": 165, "protein_g": 31, "carbs_g": 0, "fat_g": 3.6 }',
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
    "",
    "CATALOG (food_id values, one per line):",
    catalogIds.join("\n"),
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

// Turns the model's JSON into the items the app shows. [catalog] maps
// food_id -> catalogEntry. Unknown ids are treated as null (the model made
// one up), so the item falls back to its own estimate instead of being
// silently matched to the wrong food.
function parseAnalysis(text, catalog) {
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
    const id = typeof it.food_id === "string" ? it.food_id.trim() : "";
    const hit = id && catalog.get(id);
    const low = clampGrams(it.grams_low);
    const high = clampGrams(it.grams_high);
    const confidence = Math.max(0, Math.min(1, num(it.confidence, 0.5)));
    const nameEn = String(it.name_en || (hit && hit.name) || "").trim();
    const nameAr = String(it.name_ar || (hit && hit.nameAr) || "").trim();
    if (!nameEn && !nameAr) continue;
    items.push({
      foodId: hit ? hit.id : null,
      source: hit ? "db" : "ai",
      nameEn: hit ? hit.name : nameEn,
      nameAr: hit && hit.nameAr ? hit.nameAr : nameAr,
      // What the model itself called it: shown under the database name so a
      // wrong match is easy to spot.
      seenAs: nameAr || nameEn,
      emoji: hit ? hit.emoji : "🍽️",
      grams,
      gramsLow: low != null && low <= grams ? low : null,
      gramsHigh: high != null && high >= grams ? high : null,
      confidence: round1(confidence * 100) / 100,
      per100: hit ? hit.per100 : saneMacros(it.per_100g),
      aiPer100: saneMacros(it.per_100g),
      portions: hit ? hit.portions : [],
    });
  }
  return { isFood: items.length > 0, items };
}

module.exports = {
  baseGramsOf,
  catalogEntry,
  buildPrompt,
  saneMacros,
  parseAnalysis,
  MAX_ITEMS,
};
