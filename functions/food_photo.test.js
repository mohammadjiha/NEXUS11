// node --test functions/food_photo.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const f = require("./food_photo");

const mansaf = f.catalogEntry("mansaf_with_lamb_jameed", {
  name: "Mansaf (lamb, jameed, rice)", nameAr: "منسف باللحمة والجميد", emoji: "🍛",
  servingSize: "1 plate (500g)", calories: 985, protein: 53.3, carbs: 83.1, fat: 47.6, fiber: 2.4,
  portions: [{ label: "Small plate", labelAr: "صحن صغير", grams: 350 }],
});
const catalog = new Map([[mansaf.id, mansaf]]);

test("base grams come from the serving label", () => {
  assert.equal(f.baseGramsOf("100g"), 100);
  assert.equal(f.baseGramsOf("1 plate (500g)"), 500);
  assert.equal(f.baseGramsOf("1 cup (240ml)"), 240);
  assert.equal(f.baseGramsOf("1 piece"), 100);
});

test("a catalog entry is per 100 g", () => {
  assert.equal(mansaf.per100.calories, 197);
  assert.equal(mansaf.per100.protein, 10.7);
  assert.equal(mansaf.portions.length, 1);
});

test("a matched item takes the database macros, not the model's", () => {
  const r = f.parseAnalysis(JSON.stringify({
    is_food: true,
    items: [{ name_en: "Mansaf", name_ar: "منسف", food_id: "mansaf_with_lamb_jameed", grams: 420,
      confidence: 0.9, per_100g: { calories: 300, protein_g: 5, carbs_g: 5, fat_g: 5 } }],
  }), catalog);
  assert.equal(r.isFood, true);
  assert.equal(r.items[0].source, "db");
  assert.equal(r.items[0].per100.calories, 197);
  assert.equal(r.items[0].nameAr, "منسف باللحمة والجميد");
  assert.equal(r.items[0].grams, 420);
});

test("an invented food_id falls back to the model's own estimate", () => {
  const r = f.parseAnalysis(JSON.stringify({
    items: [{ name_en: "Kunafa", name_ar: "كنافة", food_id: "kunafa_made_up", grams: 150,
      per_100g: { calories: 330, protein_g: 6, carbs_g: 40, fat_g: 16 } }],
  }), catalog);
  assert.equal(r.items[0].source, "ai");
  assert.equal(r.items[0].foodId, null);
  assert.equal(r.items[0].per100.calories, 330);
});

test("calories that disagree with the macros are recomputed", () => {
  const m = f.saneMacros({ calories: 900, protein_g: 10, carbs_g: 20, fat_g: 5 });
  assert.equal(m.calories, 165);
  const ok = f.saneMacros({ calories: 170, protein_g: 10, carbs_g: 20, fat_g: 5 });
  assert.equal(ok.calories, 170);
});

test("grams are clamped and junk items dropped", () => {
  const r = f.parseAnalysis(JSON.stringify({ items: [
    { name_en: "Rice", grams: 99999 },
    { name_en: "Nothing", grams: "abc" },
    { grams: 50 },
  ] }), catalog);
  assert.equal(r.items.length, 1);
  assert.equal(r.items[0].grams, 2500);
});

test("not food, or broken JSON, is no items", () => {
  assert.equal(f.parseAnalysis('{"is_food": false, "items": []}', catalog).isFood, false);
  assert.equal(f.parseAnalysis("not json", catalog).isFood, false);
  assert.equal(f.parseAnalysis("```json\n{\"items\":[{\"name_en\":\"Egg\",\"grams\":50}]}\n```", catalog).items.length, 1);
});

test("the prompt carries the catalog and the user's hint", () => {
  const p = f.buildPrompt(["a_food", "b_food"], { lang: "ar", hint: "منسف" });
  assert.match(p, /CATALOG[\s\S]*a_food\nb_food$/);
  assert.match(p, /منسف/);
});
