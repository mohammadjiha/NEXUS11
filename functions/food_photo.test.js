// node --test functions/food_photo.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const f = require("./food_photo");

test("an item keeps Gemini's own macros and grams", () => {
  const r = f.parseAnalysis(JSON.stringify({
    is_food: true,
    items: [{ name_en: "Mansaf", name_ar: "منسف", grams: 420, grams_low: 350, grams_high: 500,
      confidence: 0.9, per_100g: { calories: 197, protein_g: 10.7, carbs_g: 16.6, fat_g: 9.5 } }],
  }));
  assert.equal(r.isFood, true);
  assert.equal(r.items[0].source, "ai");
  assert.equal(r.items[0].per100.calories, 197);
  assert.equal(r.items[0].grams, 420);
  assert.equal(r.items[0].gramsLow, 350);
  assert.equal(r.items[0].nameAr, "منسف");
});

test("calories that disagree with the macros are recomputed", () => {
  const m = f.saneMacros({ calories: 900, protein_g: 10, carbs_g: 20, fat_g: 5 });
  assert.equal(m.calories, 165);
  const ok = f.saneMacros({ calories: 170, protein_g: 10, carbs_g: 20, fat_g: 5 });
  assert.equal(ok.calories, 170);
});

test("grams are clamped, a bad range dropped, junk items dropped", () => {
  const r = f.parseAnalysis(JSON.stringify({ items: [
    { name_en: "Rice", grams: 99999 },
    { name_en: "Bread", grams: 100, grams_low: 300 },
    { name_en: "Nothing", grams: "abc" },
    { grams: 50 },
  ] }));
  assert.equal(r.items.length, 2);
  assert.equal(r.items[0].grams, 2500);
  assert.equal(r.items[1].gramsLow, null);
});

test("not food, or broken JSON, is no items", () => {
  assert.equal(f.parseAnalysis('{"is_food": false, "items": []}').isFood, false);
  assert.equal(f.parseAnalysis("not json").isFood, false);
  assert.equal(f.parseAnalysis("```json\n{\"items\":[{\"name_en\":\"Egg\",\"grams\":50}]}\n```").items.length, 1);
});

test("the prompt carries the user's hint, and no hint means no hint line", () => {
  assert.match(f.buildPrompt({ lang: "ar", hint: "منسف دجاج" }), /THE USER SAYS[\s\S]*منسف دجاج/);
  assert.doesNotMatch(f.buildPrompt({ lang: "en" }), /THE USER SAYS/);
});
