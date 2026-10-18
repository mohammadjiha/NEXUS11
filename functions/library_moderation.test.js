// node --test functions/library_moderation.test.js
const test = require("node:test");
const assert = require("node:assert/strict");
const m = require("./library_moderation");

const goodExercise = () => ({
  Name: "Cable Crossover Low To High",
  NameAr: "تجميع كيبل من الأسفل للأعلى",
  TargetMuscleGroup: "Chest",
  ExerciseType: "Strength",
  EquipmentRequired: "Cable",
  Mechanics: "Isolation",
  ForceType: "Push (Bilateral)",
  ExperienceLevel: "Beginner",
  SecondaryMuscles: ["Shoulders", "Chest"],
  VideoLink: "https://youtu.be/dGqI0Z5ul4k?si=abc",
  Steps: ["Set the pulleys low.", "Bring the handles up and together, 3 x 10-12."],
  StepsAr: ["ثبّت البكرات بالأسفل.", "اسحب المقابض للأعلى مع الشد."],
  Warnings: "",
});

const goodFood = () => ({
  name: "Grilled chicken breast",
  nameAr: "صدر دجاج مشوي",
  servingGrams: 100,
  calories: 165,
  protein: 31,
  carbs: 0,
  fat: 3.6,
  fiber: 0,
  emoji: "🍗",
});

test("a well-formed exercise comes out in the library's own shape", () => {
  const e = m.validateExercise(goodExercise());
  assert.equal(e.Name, "Cable Crossover Low To High");
  assert.equal(e.MuscleGroup, "Chest");
  assert.equal(e.TargetMuscleGroupAr, "صدر");
  assert.equal(e.VideoLink, "https://www.youtube.com/embed/dGqI0Z5ul4k?rel=0");
  // The target muscle is not repeated as its own secondary.
  assert.equal(e.SecondaryMuscles, "Shoulders");
  assert.equal(e.Warnings, "None");
  assert.equal(e.Steps.length, 2);
});

test("legs muscles file under Legs, back muscles under Back", () => {
  assert.equal(m.validateExercise({ ...goodExercise(), TargetMuscleGroup: "Quads" }).MuscleGroup, "Legs");
  assert.equal(m.validateExercise({ ...goodExercise(), TargetMuscleGroup: "Lats" }).MuscleGroup, "Back");
});

test("the video is required and must be YouTube", () => {
  for (const v of ["", "https://vimeo.com/123", "https://evil.com/watch?v=dGqI0Z5ul4k",
    "javascript:alert(1)", "https://user:pw@youtube.com/watch?v=dGqI0Z5ul4k",
    "https://www.youtube.com/watch?v=short"]) {
    assert.throws(() => m.validateExercise({ ...goodExercise(), VideoLink: v }), m.ValidationError, v);
  }
  for (const v of ["https://www.youtube.com/watch?v=dGqI0Z5ul4k&t=3",
    "https://m.youtube.com/shorts/dGqI0Z5ul4k", "https://www.youtube.com/embed/dGqI0Z5ul4k?rel=0"]) {
    assert.equal(m.youtubeId(v), "dGqI0Z5ul4k", v);
  }
});

test("category fields only take the library's values", () => {
  assert.throws(() => m.validateExercise({ ...goodExercise(), EquipmentRequired: "Rocket" }), m.ValidationError);
  assert.throws(() => m.validateExercise({ ...goodExercise(), ExperienceLevel: "<b>Pro</b>" }), m.ValidationError);
  assert.throws(() => m.validateExercise({ ...goodExercise(), SecondaryMuscles: ["Tongue"] }), m.ValidationError);
});

test("an Arabic-only name is accepted on submit but not on publish", () => {
  const raw = { ...goodExercise(), Name: "" };
  assert.equal(m.validateExercise(raw).Name, raw.NameAr);
  assert.throws(() => m.validateExercise(raw, { forPublish: true }), m.ValidationError);
  assert.throws(() => m.validateExercise({ ...goodExercise(), Name: "بنش" }), m.ValidationError);
});

test("blocked words are caught through spelling tricks", () => {
  for (const bad of ["شَرْمُوطة", "شرموطه", "ش ر م و ط ة", "يا كلب", "f*ck this", "sh1t", "FUCK",
    "كس امك", "منيوكين"]) {
    assert.ok(m.textProblem(bad, "x"), bad);
  }
});

test("ordinary words that contain a blocked fragment pass", () => {
  for (const ok of ["كسرة خبز", "زبدة فول سوداني", "بروتين حيواني", "Shiitake mushrooms",
    "Classic push up", "Assisted pull up", "حمص بالطحينة", "Dickson squat",
    "3 sets of 10-12 reps", "warm up 100 120 140 kg", "Cocktail sauce"]) {
    assert.equal(m.textProblem(ok, "x"), null, ok);
  }
});

test("the super admin's own words are blocked too", () => {
  assert.ok(m.textProblem("منتج بيبسي", "x", ["بيبسي"]));
  assert.equal(m.textProblem("منتج بيبسي", "x", []), null);
});

test("links, emails, phone numbers and markup are refused", () => {
  for (const bad of ["see www.site.com", "https://x.io", "t.me/channel", "me@mail.com",
    "call 0791234567", "+962 79 123 4567", "079 123 4567", "<script>", "{{x}}", "aaaaaaaa",
    "٠٧٩١٢٣٤٥٦٧"]) {
    assert.ok(m.textProblem(bad, "x"), bad);
  }
});

test("invisible and direction characters are stripped", () => {
  assert.equal(m.clean("Bench‮ Press​"), "Bench Press");
  assert.equal(m.nameKey("أُومليت  بالجبنة!"), m.nameKey("اومليت بالجبنه"));
});

test("a well-formed food passes and gets a gym score", () => {
  const f = m.validateFood(goodFood());
  assert.equal(f.servingSize, "100g");
  assert.equal(f.calories, 165);
  assert.ok(f.gymScore > 7);
  const withLabel = m.validateFood({ ...goodFood(), servingLabel: "قطعة", servingGrams: "١٥٠" });
  assert.equal(withLabel.servingSize, "قطعة (150g)");
});

test("food numbers have to make sense", () => {
  assert.throws(() => m.validateFood({ ...goodFood(), calories: 900 }), m.ValidationError);
  assert.throws(() => m.validateFood({ ...goodFood(), protein: 120 }), m.ValidationError);
  assert.throws(() => m.validateFood({ ...goodFood(), fat: -1 }), m.ValidationError);
  assert.throws(() => m.validateFood({ ...goodFood(), calories: "lots" }), m.ValidationError);
  // A zero-calorie drink is real.
  assert.equal(m.validateFood({ ...goodFood(), name: "Diet soda", nameAr: "", calories: 0, protein: 0, fat: 0, servingGrams: 330 }).calories, 0);
});

test("search prefixes match barcode_food_service.dart", () => {
  assert.deepEqual(m.enPrefixes("Oat Bar"), ["ba", "bar", "oa", "oat"]);
  assert.ok(m.arPrefixes("صدر دجاج").includes("دجا"));
});
