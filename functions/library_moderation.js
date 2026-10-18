// ─── Library submissions: what a player or coach may suggest ─────────────────
//
// A player or coach can suggest an exercise or a food that the shared library
// lacks. Nothing they send reaches `exercises` or `foods` until a super admin
// approves it (index.js → submitLibraryItem / reviewLibrarySubmission). This
// file is the gate in front of that queue: it decides what a submission is
// allowed to contain, and it is the ONLY copy of that decision the server
// trusts. lib/src/features/library_submissions/domain/library_rules.dart
// mirrors it so the form can say what is wrong before sending, but a client
// can be modified — this cannot.
//
// Kept apart from index.js so it is pure (no Firebase) and can be exercised
// with plain node: `node functions/library_moderation.test.js`.
//
// THE SHAPE IS THE LIBRARY'S OWN
// ──────────────────────────────
// An approved exercise is written with exactly the keys of
// assets/data/all_exercises.json (Name, TargetMuscleGroup, … Steps) plus their
// …Ar twins, and every category field may only hold a value that already
// occurs in that file. Free typing in a category would be the easiest way to
// get rubbish — or abuse — into a filter chip every player sees.

// ── Category values (from assets/data/all_exercises.json) ────────────────────

// Target muscle → the muscle group the library files it under, and its
// Arabic label.
const TARGET_MUSCLES = {
  Chest: { group: "Chest", ar: "صدر" },
  "Upper Back": { group: "Back", ar: "أعلى الظهر" },
  Lats: { group: "Back", ar: "المجنص (الظهر العريض)" },
  "Lower Back": { group: "Back", ar: "أسفل الظهر" },
  Shoulders: { group: "Shoulders", ar: "أكتاف" },
  Quads: { group: "Legs", ar: "أمامية الفخذ" },
  Hamstrings: { group: "Legs", ar: "خلفية الفخذ" },
  Glutes: { group: "Legs", ar: "المؤخرة (الأرداف)" },
  Calves: { group: "Legs", ar: "السمانة" },
  Traps: { group: "Traps", ar: "ترابيس" },
  Triceps: { group: "Triceps", ar: "ترايسبس" },
  Biceps: { group: "Biceps", ar: "بايسبس" },
  Abs: { group: "Abs", ar: "بطن" },
  Obliques: { group: "Abs", ar: "الخواصر" },
  Forearms: { group: "Forearms", ar: "الساعد" },
};

const MUSCLE_GROUPS_AR = {
  Chest: "صدر", Back: "ظهر", Shoulders: "أكتاف", Legs: "أرجل", Traps: "ترابيس",
  Triceps: "ترايسبس", Biceps: "بايسبس", Abs: "بطن", Forearms: "الساعد",
};

// Secondary muscles: every target muscle, plus the four the library only
// ever lists as secondary.
const SECONDARY_MUSCLES = {
  ...Object.fromEntries(Object.entries(TARGET_MUSCLES).map(([k, v]) => [k, v.ar])),
  "Middle Back": "منتصف الظهر",
  Adductors: "العضلة الضامّة",
  Abductors: "العضلة المبعّدة",
  "Hip Flexors": "عضلات ثني الورك",
};

const EXERCISE_TYPES = {
  Strength: "قوة", Warmup: "إحماء", Conditioning: "لياقة",
  "Olympic Weightlifting": "رفع أثقال أولمبي", Plyometrics: "بليومترك (قفز)",
  SMR: "تحرير عضلي ذاتي", Powerlifting: "باورلفتنغ", Activation: "تنشيط",
  Stretching: "إطالة", Strongman: "سترونغمان",
};

const EQUIPMENT = {
  Dumbbell: "دمبل", Bodyweight: "وزن الجسم", Barbell: "بار", Cable: "كيبل",
  Machine: "جهاز", "Kettle Bells": "كيتل بل", Bands: "حبال مطاطية",
  "Exercise Ball": "كرة تمارين", "Medicine Ball": "كرة طبية", Rope: "حبل",
  Sled: "زلاجة", "EZ Bar": "بار EZ", Landmine: "لاندماين", Box: "صندوق",
  "Foam Roll": "فوم رولر", "Trap Bar": "تراب بار", "Jump Rope": "حبل قفز",
  Chains: "سلاسل", "Lacrosse Ball": "كرة لاكروس", Bench: "بنش", Rings: "حلقات",
  "Tiger Tail": "تايغر تيل", Valslide: "فالسلايد", "Hip Thruster": "جهاز هيب ثرست",
  "Fat Bar": "بار سميك", "Safety Bar": "سيفتي بار", Tire: "إطار", Other: "أخرى",
};

const MECHANICS = { Compound: "مركّب", Isolation: "عزل" };

const FORCE_TYPES = {
  Push: "دفع", "Push (Bilateral)": "دفع (بالطرفين)", "Push (Unilateral)": "دفع (طرف واحد)",
  Pull: "سحب", "Pull (Bilateral)": "سحب (بالطرفين)", "Pull (Unilateral)": "سحب (طرف واحد)",
  "Hinge (Bilateral)": "ثني الورك (بالطرفين)", "Hinge (Unilateral)": "ثني الورك (طرف واحد)",
  Isometric: "ثبات (أيزومتري)", Static: "ثابت", Compression: "ضغط",
  "Dynamic Stretching": "إطالة حركية", "Static Stretching": "إطالة ثابتة", "N/A": "لا ينطبق",
};

const LEVELS = { Beginner: "مبتدئ", Intermediate: "متوسط", Advanced: "متقدم" };

const FOOD_EMOJIS = [
  "🍽️", "🍗", "🥩", "🐟", "🥚", "🥛", "🧀", "🍚", "🍞", "🥔", "🍝", "🥗",
  "🥦", "🍎", "🍌", "🥜", "🫘", "🥤", "☕", "🍫", "🍰", "🥣", "🌯", "🍔",
];

// ── Limits ───────────────────────────────────────────────────────────────────

const LIMITS = {
  name: 80,
  step: 300,
  steps: 12,
  warnings: 600,
  servingLabel: 30,
  reason: 300,
  maxPendingPerUser: 5,
  maxPerDay: 10,
};

// ── Blocked words ────────────────────────────────────────────────────────────
//
// A floor, not the whole list: the super admin adds to it at runtime in
// config/libraryModeration.blockedWords, read by index.js on every
// submission, so a new word needs no deploy. Matched after normalize(), so
// «شَرْمُوطة», «شرموطه» and «ش ر م و ط ة» are the same word.
const BUILTIN_BLOCKED = [
  // English — profanity, sexual, slurs, drugs.
  "fuck", "fucking", "fucker", "motherfucker", "shit", "bullshit", "bitch",
  "bastard", "asshole", "dick", "dickhead", "cock", "pussy", "cunt", "whore",
  "slut", "porn", "porno", "nude", "nudes", "sex", "sexy", "xxx", "nigger",
  "nigga", "faggot", "retard", "cocaine", "heroin", "meth", "weed", "hashish",
  "viagra", "casino", "betting",
  // Arabic — insults and sexual terms common in the Levant and Gulf.
  "شرموط", "شرموطه", "شراميط", "قحبه", "قحاب", "منيوك", "منيك", "نيك", "نيكه",
  "انيك", "ينيك", "متناك", "كس", "كسمك", "كساختك", "طيز", "زب", "زبي",
  "عرص", "معرص", "خول", "لوطي", "شاذ", "ابن الكلب", "يلعن", "يلعن ابوك",
  "يا كلب", "يا حمار", "يا حيوان", "حقير", "منيوكه", "سكس", "اباحي",
  "اباحيه", "حشيش", "مخدرات", "كوكايين", "قمار", "مراهنات",
];

// Short Arabic words that are ALSO parts of ordinary words ("كس" in
// «كسرة», «زب» in «زبدة»): only ever matched as a whole word.
const WHOLE_WORD_ONLY_MAX = 4;

// ── Normalisation ────────────────────────────────────────────────────────────

const ARABIC_DIGITS = /[٠-٩۰-۹]/g;

function foldDigits(s) {
  return s.replace(ARABIC_DIGITS, (d) => {
    const c = d.charCodeAt(0);
    return String(c >= 0x06f0 ? c - 0x06f0 : c - 0x0660);
  });
}

/// Lower-cased, Arabic-folded (أ/إ/آ → ا, ة → ه, ى → ي, ؤ → و, ئ → ي),
/// harakat and tatweel stripped, digits folded to ASCII. The duplicate key
/// and the blocked-word matcher both start from this — it is never stored as
/// the text itself.
function fold(input) {
  return foldDigits(String(input || ""))
    .toLowerCase()
    .replace(/[\u064B-\u065F\u0670\u06D6-\u06ED]/g, "") // harakat
    .replace(/\u0640/g, "") // tatweel
    .replace(/[أإآٱ]/g, "ا")
    .replace(/ة/g, "ه")
    .replace(/ى/g, "ي")
    .replace(/ؤ/g, "و")
    .replace(/ئ/g, "ي");
}

/// [fold] plus the leetspeak that survives into English profanity (f*ck,
/// sh1t, @ss). Blocked-word matching only: in a duplicate key it would make
/// "Bar 30g" and "Bar eog" the same food.
function normalize(input) {
  return fold(input)
    .replace(/[@4]/g, "a").replace(/[1!|]/g, "i").replace(/0/g, "o")
    .replace(/\$/g, "s").replace(/3/g, "e").replace(/\*/g, "u");
}

/// The duplicate key for a name: normalized, letters and digits only.
function nameKey(name) {
  return fold(name).replace(/[^a-z0-9ء-ي]+/g, "");
}

// Invisible and direction-changing characters. A name carrying U+202E reads
// one way on screen and another in storage, and zero-width joiners split a
// blocked word so no list can see it.
const INVISIBLE = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u200B-\u200F\u202A-\u202E\u2060-\u2069\uFEFF]/g;

/// Trimmed, invisible characters removed, runs of spaces collapsed. Newlines
/// are kept only where [multiline] — steps and warnings.
function clean(input, { multiline = false } = {}) {
  let s = String(input == null ? "" : input).replace(INVISIBLE, "");
  s = multiline
    ? s.replace(/\r\n?/g, "\n").replace(/[ \t]+/g, " ").replace(/\n{3,}/g, "\n\n")
    : s.replace(/\s+/g, " ");
  return s.trim();
}

// ── Text checks ──────────────────────────────────────────────────────────────

const URL_LIKE = /(https?:\/\/|www\.|\b[a-z0-9-]+\.(com|net|org|io|me|co|ly|app|link|xyz|info|biz|ru|tk|gg)\b|t\.me\/|wa\.me\/|bit\.ly)/i;
const EMAIL_LIKE = /[^\s@]+@[^\s@]+\.[a-z]{2,}/i;
const MARKUP = /[<>{}`\\]|&#|javascript:|data:/i;
const REPEATED = /(.)\1{5,}/u;
const PHONE_LIKE = /\d{8,}|(?:\+|\b00)\d[\d\s\-.]{7,}\d|\b0\d{2}[\s\-.]?\d{3}[\s\-.]?\d{4}\b/;

/// The first blocked word [text] contains, or null.
function findBlocked(text, extra = []) {
  const norm = normalize(text);
  const words = norm.split(/[^a-z0-9ء-ي]+/).filter(Boolean);
  const wordSet = new Set(words);
  // The text with every separator removed: catches «ش ر م و ط ة» and
  // "f.u.c.k". Only consulted for longer words, where a hit by accident across
  // a word boundary is implausible.
  const squashed = words.join("");
  for (const raw of [...BUILTIN_BLOCKED, ...extra]) {
    const w = normalize(raw).trim();
    if (!w) continue;
    if (w.includes(" ")) {
      if (` ${words.join(" ")} `.includes(` ${w} `)) return raw;
      continue;
    }
    if (wordSet.has(w)) return raw;
    // Arabic carries prefixes (ال، و، ب، ل) and suffixes (ه، ك، ين…) on the
    // same word, so a longer blocked word is also matched inside a word.
    if (w.length > WHOLE_WORD_ONLY_MAX) {
      if (words.some((x) => x.includes(w))) return raw;
      if (squashed.includes(w)) return raw;
    }
  }
  return null;
}

/// Why [text] may not be stored, or null if it may. [field] names the field
/// in the message.
function textProblem(text, field, extraBlocked = []) {
  if (MARKUP.test(text)) return `${field}: رموز غير مسموحة (< > { } \` \\)`;
  if (URL_LIKE.test(text)) return `${field}: الروابط غير مسموحة هنا`;
  if (EMAIL_LIKE.test(text)) return `${field}: الإيميلات غير مسموحة`;
  // A phone number, written the ways people write one: 8+ digits in a row,
  // an international prefix, or a local 0XX XXX XXXX. Rep schemes and
  // weights ("3 x 10-12", "100 120 140") are none of these.
  if (PHONE_LIKE.test(foldDigits(text))) {
    return `${field}: أرقام الهواتف غير مسموحة`;
  }
  if (REPEATED.test(text)) return `${field}: تكرار حروف بدون معنى`;
  const bad = findBlocked(text, extraBlocked);
  if (bad) return `${field}: يحتوي كلمة غير مسموحة`;
  return null;
}

/// A display name: letters (Arabic or Latin), digits, spaces and a little
/// punctuation. Nothing else is needed to name an exercise or a food.
const NAME_CHARS = /^[\p{L}\p{M}\p{N} ()\-'’.,/&+%]+$/u;

function nameProblem(name, field, extraBlocked, { latinOnly = false } = {}) {
  if (!name) return null;
  if (name.length < 2) return `${field}: قصير جداً`;
  if (name.length > LIMITS.name) return `${field}: أطول من ${LIMITS.name} حرف`;
  if (!NAME_CHARS.test(name)) return `${field}: فيه رموز غير مسموحة`;
  if (latinOnly && /[^\x20-\x7E’]/.test(name)) {
    return `${field}: بالأحرف الإنجليزية فقط`;
  }
  if (!/\p{L}/u.test(name)) return `${field}: لازم يحتوي حروف`;
  return textProblem(name, field, extraBlocked);
}

// ── YouTube ──────────────────────────────────────────────────────────────────

const YT_ID = /^[A-Za-z0-9_-]{11}$/;

/// The 11-character video id of a YouTube link, or null. Accepts the forms
/// people paste (watch?v=, youtu.be/, shorts/, embed/, live/, m. and
/// music. hosts) and nothing else — no other host, no credentials in the URL,
/// no odd port.
function youtubeId(input) {
  let u;
  try {
    u = new URL(String(input || "").trim());
  } catch (_) {
    return null;
  }
  if (u.protocol !== "https:" && u.protocol !== "http:") return null;
  if (u.username || u.password || u.port) return null;
  const host = u.hostname.toLowerCase();
  let id = null;
  if (host === "youtu.be") {
    id = u.pathname.slice(1).split("/")[0];
  } else if (["youtube.com", "www.youtube.com", "m.youtube.com",
    "music.youtube.com", "www.youtube-nocookie.com", "youtube-nocookie.com"].includes(host)) {
    const parts = u.pathname.split("/").filter(Boolean);
    if (parts[0] === "watch") id = u.searchParams.get("v");
    else if (["shorts", "embed", "live", "v"].includes(parts[0])) id = parts[1];
  }
  return id && YT_ID.test(id) ? id : null;
}

/// The library's own form for a video: every VideoLink in all_exercises.json
/// is an embed URL with rel=0.
function youtubeEmbed(id) {
  return `https://www.youtube.com/embed/${id}?rel=0`;
}

// ── Validation ───────────────────────────────────────────────────────────────

class ValidationError extends Error {}

function fail(msg) {
  throw new ValidationError(msg);
}

function pick(map, value, field) {
  const v = clean(value);
  if (!Object.prototype.hasOwnProperty.call(map, v)) fail(`${field}: اختيار غير صالح`);
  return v;
}

function cleanList(value, field, extraBlocked) {
  if (value == null) return [];
  if (!Array.isArray(value)) fail(`${field}: صيغة غير صالحة`);
  const out = value.map((x) => clean(x, { multiline: false })).filter(Boolean);
  if (out.length > LIMITS.steps) fail(`${field}: أكثر من ${LIMITS.steps} خطوة`);
  out.forEach((s, i) => {
    if (s.length > LIMITS.step) fail(`${field} ${i + 1}: أطول من ${LIMITS.step} حرف`);
    const p = textProblem(s, `${field} ${i + 1}`, extraBlocked);
    if (p) fail(p);
  });
  return out;
}

function optionalText(value, field, max, extraBlocked) {
  const s = clean(value, { multiline: true });
  if (!s) return "";
  if (s.length > max) fail(`${field}: أطول من ${max} حرف`);
  const p = textProblem(s, field, extraBlocked);
  if (p) fail(p);
  return s;
}

/// A submitted exercise, checked and reduced to the library's keys.
///
/// [forPublish] is the stricter bar a super admin's approval must clear: the
/// English name is required then, because it is the key every favourite,
/// routine and video lookup joins on. A player may submit with only the
/// Arabic one; the super admin adds the English at review.
function validateExercise(raw, { extraBlocked = [], forPublish = false } = {}) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) fail("بيانات غير صالحة");

  const name = clean(raw.Name);
  const nameAr = clean(raw.NameAr);
  if (!name && !nameAr) fail("اسم التمرين مطلوب");
  if (forPublish && !name) fail("الاسم بالإنجليزي مطلوب قبل النشر");
  for (const p of [
    nameProblem(name, "الاسم بالإنجليزي", extraBlocked, { latinOnly: true }),
    nameProblem(nameAr, "الاسم بالعربي", extraBlocked),
  ]) if (p) fail(p);

  const target = pick(TARGET_MUSCLES, raw.TargetMuscleGroup, "العضلة المستهدفة");
  const type = pick(EXERCISE_TYPES, raw.ExerciseType, "نوع التمرين");
  const equipment = pick(EQUIPMENT, raw.EquipmentRequired, "المعدّات");
  const mechanics = pick(MECHANICS, raw.Mechanics, "الميكانيكا");
  const force = pick(FORCE_TYPES, raw.ForceType, "نوع القوة");
  const level = pick(LEVELS, raw.ExperienceLevel, "المستوى");

  // Secondary muscles arrive as a list of keys and are stored as the
  // library stores them: one comma-separated string, "None" when empty.
  const secondaryIn = Array.isArray(raw.SecondaryMuscles) ? raw.SecondaryMuscles
    : String(raw.SecondaryMuscles || "").split(",");
  const secondary = [...new Set(secondaryIn.map((x) => clean(x)).filter((x) => x && x !== "None"))];
  if (secondary.length > 6) fail("العضلات الثانوية: 6 كحد أقصى");
  secondary.forEach((m) => pick(SECONDARY_MUSCLES, m, "العضلات الثانوية"));
  const secondaryClean = secondary.filter((m) => m !== target);

  const id = youtubeId(raw.VideoLink);
  if (!id) fail("رابط الفيديو مطلوب، ولازم يكون من YouTube");

  const steps = cleanList(raw.Steps, "الخطوة", extraBlocked);
  const stepsAr = cleanList(raw.StepsAr, "الخطوة", extraBlocked);
  if (!steps.length && !stepsAr.length) fail("اكتب خطوة واحدة على الأقل لطريقة الأداء");

  const warnings = optionalText(raw.Warnings, "التحذيرات", LIMITS.warnings, extraBlocked);
  const warningsAr = optionalText(raw.WarningsAr, "التحذيرات", LIMITS.warnings, extraBlocked);

  const group = TARGET_MUSCLES[target].group;
  return {
    // Arabic-only until the super admin names it in English. The name is
    // still unique and stable, so the player's private copy joins correctly.
    Name: name || nameAr,
    NameAr: nameAr || null,
    TargetMuscleGroup: target,
    TargetMuscleGroupAr: TARGET_MUSCLES[target].ar,
    MuscleGroup: group,
    MuscleGroupAr: MUSCLE_GROUPS_AR[group],
    ExerciseType: type,
    ExerciseTypeAr: EXERCISE_TYPES[type],
    EquipmentRequired: equipment,
    EquipmentRequiredAr: EQUIPMENT[equipment],
    Mechanics: mechanics,
    MechanicsAr: MECHANICS[mechanics],
    ForceType: force,
    ForceTypeAr: FORCE_TYPES[force],
    ExperienceLevel: level,
    ExperienceLevelAr: LEVELS[level],
    SecondaryMuscles: secondaryClean.length ? secondaryClean.join(", ") : "None",
    SecondaryMusclesAr: secondaryClean.length
      ? secondaryClean.map((m) => SECONDARY_MUSCLES[m]).join("، ") : null,
    VideoLink: youtubeEmbed(id),
    Warnings: warnings || "None",
    WarningsAr: warningsAr || null,
    Steps: steps,
    StepsAr: stepsAr,
  };
}

function num(value, field, min, max) {
  const n = typeof value === "string" ? Number(foldDigits(value.trim())) : value;
  if (typeof n !== "number" || !Number.isFinite(n)) fail(`${field}: لازم يكون رقم`);
  if (n < min || n > max) fail(`${field}: بين ${min} و ${max}`);
  return Math.round(n * 10) / 10;
}

/// A submitted food, checked and reduced to the keys `foods` documents carry.
/// Values are per ONE serving of [servingGrams] grams, as FoodModel reads them.
function validateFood(raw, { extraBlocked = [] } = {}) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) fail("بيانات غير صالحة");

  const name = clean(raw.name);
  const nameAr = clean(raw.nameAr);
  if (!name && !nameAr) fail("اسم الطعام مطلوب");
  for (const p of [
    nameProblem(name, "الاسم بالإنجليزي", extraBlocked, { latinOnly: true }),
    nameProblem(nameAr, "الاسم بالعربي", extraBlocked),
  ]) if (p) fail(p);

  const grams = num(raw.servingGrams, "وزن الحصة (غرام)", 1, 2000);
  const label = clean(raw.servingLabel);
  if (label) {
    if (label.length > LIMITS.servingLabel) fail(`وصف الحصة: أطول من ${LIMITS.servingLabel} حرف`);
    const p = nameProblem(label, "وصف الحصة", extraBlocked);
    if (p) fail(p);
  }

  const calories = num(raw.calories, "السعرات", 0, 3000);
  const protein = num(raw.protein, "البروتين", 0, 500);
  const carbs = num(raw.carbs, "الكربوهيدرات", 0, 500);
  const fat = num(raw.fat, "الدهون", 0, 300);
  const fiber = num(raw.fiber == null || raw.fiber === "" ? 0 : raw.fiber, "الألياف", 0, 200);

  // A serving cannot hold more nutrients than it weighs (5 % slack for
  // rounding on labels).
  if (protein + carbs + fat + fiber > grams * 1.05) {
    fail("مجموع البروتين والكارب والدهون والألياف أكثر من وزن الحصة");
  }
  // Calories must agree with the macros: 4 / 4 / 9 kcal per gram. Labels
  // round, fibre counts for ~2, and alcohol is not modelled, so the band is
  // wide — it exists to catch invented numbers, not to audit a label.
  const expected = protein * 4 + carbs * 4 + fat * 9;
  const tolerance = Math.max(30, expected * 0.25);
  if (Math.abs(calories - expected) > tolerance) {
    fail(`السعرات (${calories}) ما بتتطابق مع الماكروز (المتوقع تقريباً ${Math.round(expected)})`);
  }

  const emoji = FOOD_EMOJIS.includes(raw.emoji) ? raw.emoji : "🍽️";

  // Same proxy barcode_food_service.dart uses for scanned products.
  let gymScore = 5.0;
  if (calories > 0) gymScore = Math.min(9.5, Math.max(1.0, 3 + (protein * 4 / calories) * 12));

  return {
    name: name || nameAr,
    nameAr: nameAr || null,
    emoji,
    servingSize: label ? `${label} (${grams}g)` : `${grams}g`,
    calories, protein, carbs, fat, fiber,
    gymScore: Math.round(gymScore * 10) / 10,
  };
}

// ── Search prefixes (same as barcode_food_service.dart) ──────────────────────

function prefixesFrom(words) {
  const out = new Set();
  for (const w of words) {
    if (w.length < 2) continue;
    for (let i = 2; i <= w.length; i++) out.add(w.substring(0, i));
  }
  return [...out].sort();
}

function enPrefixes(name, tags = []) {
  const words = [name, ...tags].join(" ").toLowerCase().match(/[a-z]+/g) || [];
  return prefixesFrom(words);
}

function arPrefixes(nameAr, tags = []) {
  const words = [nameAr || "", ...tags].join(" ").match(/[\u0600-ۿ]+/g) || [];
  return prefixesFrom(words);
}

/// What a rejection reason may say: the super admin's own words, but still
/// through the same filter, since the player reads it.
function cleanReason(value) {
  const s = clean(value, { multiline: true });
  if (s.length > LIMITS.reason) fail(`السبب: أطول من ${LIMITS.reason} حرف`);
  return s;
}

module.exports = {
  TARGET_MUSCLES, MUSCLE_GROUPS_AR, SECONDARY_MUSCLES, EXERCISE_TYPES, EQUIPMENT,
  MECHANICS, FORCE_TYPES, LEVELS, FOOD_EMOJIS, LIMITS, BUILTIN_BLOCKED,
  ValidationError, fold, normalize, nameKey, clean, findBlocked, textProblem,
  youtubeId, youtubeEmbed, validateExercise, validateFood, enPrefixes,
  arPrefixes, cleanReason,
};
