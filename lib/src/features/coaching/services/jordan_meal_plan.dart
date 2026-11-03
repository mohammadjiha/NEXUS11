import 'dart:math';

import '../../smart_workout/services/workout_plan_engine.dart';
import '../domain/models/ai_coach_plan.dart';

/// A food the AI meal plan may use: sold in any Jordanian supermarket or souq
/// at a price a middle-income player pays every week. Macros are per 100 g as
/// eaten (cooked where it is cooked); [jod] is a rough Amman retail price for
/// the same 100 g. Prices are estimates: change them here when they move.
class BasketFood {
  const BasketFood(
    this.id,
    this.en,
    this.ar,
    this.emoji, {
    required this.kcal,
    required this.p,
    required this.c,
    required this.f,
    required this.jod,
    required this.maxPerMeal,
    this.pieceGrams,
  });

  final String id;
  final String en;
  final String ar;
  final String emoji;
  final double kcal;
  final double p;
  final double c;
  final double f;
  final double jod;

  /// The most of it that makes sense in one meal, in grams.
  final int maxPerMeal;

  /// Grams in one piece (an egg, a loaf, a banana), for foods counted that way.
  final int? pieceGrams;
}

const jordanBasket = <BasketFood>[
  // Protein
  BasketFood(
    'egg',
    'Eggs',
    'بيض',
    '🥚',
    kcal: 143,
    p: 12.6,
    c: 0.7,
    f: 9.5,
    jod: 0.22,
    maxPerMeal: 250,
    pieceGrams: 50,
  ),
  BasketFood(
    'chicken_breast',
    'Chicken breast',
    'صدر دجاج',
    '🍗',
    kcal: 165,
    p: 31,
    c: 0,
    f: 3.6,
    jod: 0.65,
    maxPerMeal: 250,
  ),
  BasketFood(
    'chicken_thigh',
    'Boneless chicken thigh',
    'فخذ دجاج بدون عظم',
    '🍗',
    kcal: 209,
    p: 26,
    c: 0,
    f: 10.9,
    jod: 0.45,
    maxPerMeal: 250,
  ),
  BasketFood(
    'ground_beef',
    'Ground beef',
    'لحمة مفرومة',
    '🥩',
    kcal: 250,
    p: 26,
    c: 0,
    f: 15,
    jod: 1.1,
    maxPerMeal: 150,
  ),
  BasketFood(
    'tuna',
    'Canned tuna in water',
    'تونا بالماء',
    '🐟',
    kcal: 116,
    p: 26,
    c: 0,
    f: 1,
    jod: 0.85,
    maxPerMeal: 160,
    pieceGrams: 120,
  ),
  BasketFood(
    'sardines',
    'Canned sardines',
    'سردين معلّب',
    '🐟',
    kcal: 208,
    p: 24.6,
    c: 0,
    f: 11.5,
    jod: 0.4,
    maxPerMeal: 125,
  ),
  BasketFood(
    'tilapia',
    'Tilapia (frozen)',
    'سمك بلطي',
    '🐟',
    kcal: 128,
    p: 26,
    c: 0,
    f: 2.7,
    jod: 0.45,
    maxPerMeal: 250,
  ),
  BasketFood(
    'lentils',
    'Cooked lentils',
    'عدس مطبوخ',
    '🫘',
    kcal: 116,
    p: 9,
    c: 20,
    f: 0.4,
    jod: 0.05,
    maxPerMeal: 300,
  ),
  BasketFood(
    'foul',
    'Foul (fava beans)',
    'فول مدمّس',
    '🫘',
    kcal: 110,
    p: 7.6,
    c: 19.6,
    f: 0.4,
    jod: 0.12,
    maxPerMeal: 300,
  ),
  BasketFood(
    'hummus',
    'Hummus',
    'حمّص',
    '🥣',
    kcal: 166,
    p: 7.9,
    c: 14.3,
    f: 9.6,
    jod: 0.25,
    maxPerMeal: 150,
  ),
  BasketFood(
    'chickpeas',
    'Cooked chickpeas',
    'حمّص حب مسلوق',
    '🫘',
    kcal: 164,
    p: 8.9,
    c: 27.4,
    f: 2.6,
    jod: 0.07,
    maxPerMeal: 250,
  ),
  BasketFood(
    'laban',
    'Plain yogurt (laban)',
    'لبن رايب',
    '🥛',
    kcal: 61,
    p: 3.5,
    c: 4.7,
    f: 3.3,
    jod: 0.12,
    maxPerMeal: 400,
  ),
  BasketFood(
    'milk',
    'Milk',
    'حليب',
    '🥛',
    kcal: 61,
    p: 3.2,
    c: 4.8,
    f: 3.3,
    jod: 0.11,
    maxPerMeal: 400,
  ),
  BasketFood(
    'labneh',
    'Labneh',
    'لبنة',
    '🥣',
    kcal: 170,
    p: 7.5,
    c: 4.5,
    f: 13.5,
    jod: 0.3,
    maxPerMeal: 100,
  ),
  BasketFood(
    'white_cheese',
    'White cheese (Nabulsi/Akkawi)',
    'جبنة بيضاء (نابلسية/عكاوي)',
    '🧀',
    kcal: 270,
    p: 19,
    c: 2,
    f: 21,
    jod: 0.5,
    maxPerMeal: 80,
  ),
  // Carbs
  BasketFood(
    'bread',
    'Arabic bread',
    'خبز عربي (كماج)',
    '🫓',
    kcal: 275,
    p: 9,
    c: 55,
    f: 1.2,
    jod: 0.04,
    maxPerMeal: 240,
    pieceGrams: 80,
  ),
  BasketFood(
    'rice',
    'Cooked rice',
    'رز مطبوخ',
    '🍚',
    kcal: 130,
    p: 2.7,
    c: 28,
    f: 0.3,
    jod: 0.05,
    maxPerMeal: 350,
  ),
  BasketFood(
    'bulgur',
    'Cooked bulgur',
    'برغل مطبوخ',
    '🍚',
    kcal: 83,
    p: 3.1,
    c: 18.6,
    f: 0.2,
    jod: 0.05,
    maxPerMeal: 350,
  ),
  BasketFood(
    'pasta',
    'Cooked pasta',
    'معكرونة مطبوخة',
    '🍝',
    kcal: 158,
    p: 5.8,
    c: 31,
    f: 0.9,
    jod: 0.05,
    maxPerMeal: 350,
  ),
  BasketFood(
    'oats',
    'Oats (dry)',
    'شوفان',
    '🥣',
    kcal: 379,
    p: 13,
    c: 67,
    f: 6.5,
    jod: 0.25,
    maxPerMeal: 100,
  ),
  BasketFood(
    'potato',
    'Boiled or baked potato',
    'بطاطا مسلوقة أو بالفرن',
    '🥔',
    kcal: 87,
    p: 1.9,
    c: 20,
    f: 0.1,
    jod: 0.05,
    maxPerMeal: 400,
  ),
  BasketFood(
    'sweet_potato',
    'Baked sweet potato',
    'بطاطا حلوة بالفرن',
    '🍠',
    kcal: 90,
    p: 2,
    c: 20.7,
    f: 0.2,
    jod: 0.13,
    maxPerMeal: 300,
  ),
  // Vegetables and fruit
  BasketFood(
    'salad',
    'Arabic salad (tomato, cucumber, lettuce)',
    'سلطة عربية',
    '🥗',
    kcal: 20,
    p: 0.9,
    c: 4,
    f: 0.2,
    jod: 0.07,
    maxPerMeal: 300,
  ),
  BasketFood(
    'cooked_veg',
    'Cooked vegetables (zucchini, green beans, spinach)',
    'خضار مطبوخة (كوسا، فاصوليا، سبانخ)',
    '🥦',
    kcal: 35,
    p: 1.8,
    c: 7,
    f: 0.3,
    jod: 0.09,
    maxPerMeal: 300,
  ),
  BasketFood(
    'banana',
    'Banana',
    'موز',
    '🍌',
    kcal: 89,
    p: 1.1,
    c: 22.8,
    f: 0.3,
    jod: 0.1,
    maxPerMeal: 240,
    pieceGrams: 120,
  ),
  BasketFood(
    'apple',
    'Apple',
    'تفاح',
    '🍎',
    kcal: 52,
    p: 0.3,
    c: 13.8,
    f: 0.2,
    jod: 0.12,
    maxPerMeal: 360,
    pieceGrams: 180,
  ),
  BasketFood(
    'orange',
    'Orange',
    'برتقال',
    '🍊',
    kcal: 47,
    p: 0.9,
    c: 11.8,
    f: 0.1,
    jod: 0.07,
    maxPerMeal: 300,
    pieceGrams: 150,
  ),
  BasketFood(
    'dates',
    'Dates',
    'تمر',
    '🌴',
    kcal: 282,
    p: 2.5,
    c: 75,
    f: 0.4,
    jod: 0.25,
    maxPerMeal: 60,
    pieceGrams: 8,
  ),
  // Fats
  BasketFood(
    'olive_oil',
    'Olive oil',
    'زيت زيتون',
    '🫒',
    kcal: 884,
    p: 0,
    c: 0,
    f: 100,
    jod: 0.55,
    maxPerMeal: 20,
  ),
  BasketFood(
    'tahini',
    'Tahini',
    'طحينية',
    '🥣',
    kcal: 595,
    p: 17,
    c: 21,
    f: 54,
    jod: 0.35,
    maxPerMeal: 30,
  ),
  BasketFood(
    'peanuts',
    'Roasted peanuts',
    'فستق عبيد محمّص',
    '🥜',
    kcal: 585,
    p: 24,
    c: 21,
    f: 50,
    jod: 0.35,
    maxPerMeal: 40,
  ),
  BasketFood(
    'peanut_butter',
    'Peanut butter',
    'زبدة فستق',
    '🥜',
    kcal: 588,
    p: 25,
    c: 20,
    f: 50,
    jod: 0.75,
    maxPerMeal: 32,
  ),
  BasketFood(
    'almonds',
    'Almonds',
    'لوز',
    '🌰',
    kcal: 579,
    p: 21,
    c: 22,
    f: 50,
    jod: 0.9,
    maxPerMeal: 30,
  ),
];

final _byId = {for (final f in jordanBasket) f.id: f};

/// The day's targets, worked out here rather than left to the AI: the
/// calories the goal needs and the protein and fat a gym player needs.
class MealTargets {
  const MealTargets({
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.maintenance,
    required this.budgetJod,
  });

  final int kcal;
  final int protein;
  final int carbs;
  final int fat;

  /// Calories that keep the weight where it is, for a player training 3-5
  /// days a week.
  final int maintenance;

  /// The most the day's food may cost, for a middle-income player.
  final double budgetJod;
}

double _num(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

/// [MealTargets] from the nutrition plan's user data (see
/// ai_coach_plan_provider.dart).
MealTargets mealTargetsFor(Map<String, dynamic> user) {
  final weight = _num(user['weight']) > 0 ? _num(user['weight']) : 75.0;
  final height = _num(user['height']);
  final age = _num(user['age']);
  final bodyFat = _num(user['bodyFat']);
  final gender = '${user['gender'] ?? ''}';
  final female = gender.toLowerCase().startsWith('f') || gender.contains('أنث');
  final goal = TrainingProfile(
    goal: '${user['goal'] ?? ''}',
    bodyFat: bodyFat,
    gender: gender,
  ).normalizedGoal;

  var bmr = _num(user['bmr']);
  if (bmr <= 0) {
    bmr = height > 0 && age > 0
        ? 10 * weight + 6.25 * height - 5 * age + (female ? -161 : 5)
        : 22 * weight;
  }
  final maintenance = bmr * 1.5;
  final kcal = max(female ? 1300.0 : 1500.0, switch (goal) {
    'fat_loss' => maintenance - (maintenance * 0.18).clamp(300, 600),
    'muscle_gain' => maintenance + 250,
    'strength' || 'power' => maintenance + 150,
    _ => maintenance,
  });

  // Protein by lean mass when there is a lot of fat to carry, so a 120 kg
  // player isn't told to eat 240 g.
  final highFat = bodyFat >= (female ? 32 : 25);
  final protein = highFat
      ? 2.2 * weight * (1 - bodyFat / 100)
      : (goal == 'fat_loss' ? 2.0 : 1.8) * weight;
  final fat = max(0.8 * weight, 0.25 * kcal / 9).clamp(0, 0.35 * kcal / 9);
  final carbs = max(50.0, (kcal - 4 * protein - 9 * fat) / 4);
  return MealTargets(
    kcal: kcal.round(),
    protein: protein.round(),
    carbs: carbs.round(),
    fat: fat.round(),
    maintenance: maintenance.round(),
    budgetJod: kcal <= 2500 ? 3.5 : (kcal <= 3200 ? 4.0 : 4.5),
  );
}

String _g(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

/// The prompt for the AI nutrition plan. It keeps the plan prompt's first
/// line, which the function uses to route it (functions/nexus_llm.js).
/// [feedback] is what was wrong with the last answer, for the one retry.
String buildNutritionPrompt(
  Map<String, dynamic> user,
  MealTargets t, {
  String feedback = '',
}) {
  final b = StringBuffer()
    ..writeln(
      'You are an elite, highly critical AI personal trainer and '
      'nutritionist. Create a personalized daily nutrition plan for a gym '
      'player in Jordan, based on the following detailed user data:',
    )
    ..writeln('User Data:');
  for (final (label, key, unit) in const [
    ('Age', 'age', ' years'),
    ('Gender', 'gender', ''),
    ('Weight', 'weight', ' kg'),
    ('Height', 'height', ' cm'),
    ('Body Fat', 'bodyFat', '%'),
    ('Muscle Mass', 'muscleMass', ' kg'),
    ('Goal', 'goal', ''),
    ('Fitness Level', 'fitnessLevel', ''),
    ('Training Mode', 'trainingMode', ''),
  ]) {
    final v = user[key];
    if (v == null || '$v'.isEmpty || (v is num && v <= 0)) continue;
    b.writeln('- $label: $v$unit');
  }
  b
    ..writeln()
    ..writeln(
      'DAILY TARGETS (already worked out: hit them, do not change '
      'them):',
    )
    ..writeln(
      '- Calories: ${t.kcal} kcal (maintenance is about '
      '${t.maintenance} kcal)',
    )
    ..writeln(
      '- Protein: ${t.protein} g · Carbs: ${t.carbs} g · Fat: '
      '${t.fat} g',
    )
    ..writeln()
    ..writeln(
      'BUDGET: the player has a middle income. The whole day\'s food '
      'must cost at most ${t.budgetJod.toStringAsFixed(1)} JOD at the prices '
      'below. The cheap ways to reach protein in Jordan are eggs, lentils, '
      'foul, chickpeas, laban, chicken thigh and sardines. Chicken breast '
      'and tuna are fine in normal amounts. Ground beef and almonds cost '
      'the most: keep them small or leave them out.',
    )
    ..writeln()
    ..writeln(
      'FOODS: use ONLY these, by id. Each is in any Jordanian '
      'supermarket or souq. Per 100 g as eaten; price in JOD per 100 g:',
    );
  for (final f in jordanBasket) {
    b.writeln(
      '- ${f.id}: ${f.en} — ${_g(f.kcal)} kcal, P ${_g(f.p)}, '
      'C ${_g(f.c)}, F ${_g(f.f)} — ${f.jod} JOD'
      '${f.pieceGrams != null ? ' — 1 piece = ${f.pieceGrams} g' : ''}'
      ' — max ${f.maxPerMeal} g a meal',
    );
  }
  b
    ..writeln()
    ..writeln('MEALS:')
    ..writeln(
      '- 4 to 6 meals (Breakfast, Snack, Lunch, Pre-Workout, '
      'Post-Workout, Dinner...) at realistic times, e.g. "08:00 AM".',
    )
    ..writeln(
      '- Meals a Jordanian family really eats: foul or eggs with bread '
      'and salad for breakfast; rice or bulgur with chicken and cooked '
      'vegetables for lunch; labneh, white cheese or laban with bread for '
      'dinner. 2 to 4 foods a meal.',
    )
    ..writeln(
      '- Never more than a food\'s max in one meal, and no food more '
      'than twice a day. Round grams (multiples of 10, or whole pieces).',
    )
    ..writeln('- Vary the combinations each time.')
    ..writeln()
    ..writeln('Return ONLY valid JSON, EXACTLY:')
    ..writeln(
      '{"summary": "2 short lines: the strategy and why", '
      '"caloriesBurned": 450, "waterLiters": 3.0, "workoutFocus": "Push", '
      '"meals": [{"name": "Breakfast", "icon": "🌅", "time": "08:00 AM", '
      '"foods": [{"id": "foul", "grams": 250}, {"id": "bread", "grams": 80}, '
      '{"id": "salad", "grams": 150}]}]}',
    )
    ..writeln(
      'The app works out each food\'s calories, macros and cost from '
      'the list, so give only the id and grams.',
    );
  if (feedback.isNotEmpty) {
    b
      ..writeln()
      ..writeln('YOUR LAST ANSWER WAS OFF: $feedback Fix it.');
  }
  return b.toString();
}

/// How far over [MealTargets.budgetJod] a day may come before it counts as
/// a problem: the prompt asks for the budget, the check lets a day that
/// needs a little more for its calories and protein through.
const budgetSlack = 1.2;

/// An answer read against the list: the plan to show, what it costs, and
/// what is wrong with it (empty when it is fine).
class BasketPlan {
  const BasketPlan(this.plan, this.costJod, this.problems);
  final AICoachPlan plan;
  final double costJod;
  final List<String> problems;
}

// What each food is there for, when the app sets the amounts.
const _proteinFoods = {
  'egg', 'chicken_breast', 'chicken_thigh', 'ground_beef', 'tuna',
  'sardines', 'tilapia', 'lentils', 'foul', 'hummus', 'chickpeas', 'laban',
  'milk', 'labneh', 'white_cheese',
};
const _fatFoods = {'olive_oil', 'tahini', 'peanuts', 'peanut_butter', 'almonds'};
const _vegFoods = {'salad', 'cooked_veg'};

/// [answer] with its grams set by the app: protein foods scaled to the
/// protein target, fat foods to the fat, the rest (bread, rice, fruit...) to
/// the calories; vegetables kept. Each food stays within its max a meal and
/// in round grams or whole pieces. The AI picks the foods and the meals;
/// a small model can't add up grams, so the app does the sums.
Map<String, dynamic> fitPortions(Map<String, dynamic> answer, MealTargets t) {
  final grams = <List<double>>[];
  final ids = <List<BasketFood?>>[];
  final meals = [
    for (final m in answer['meals'] as List? ?? const [])
      if (m is Map) Map<String, dynamic>.from(m),
  ];
  for (final m in meals) {
    final foods = [
      for (final x in m['foods'] as List? ?? const [])
        if (x is Map) Map<String, dynamic>.from(x),
    ];
    m['foods'] = foods;
    ids.add([for (final x in foods) basketFood(x['id'])]);
    grams.add([for (final x in foods) _num(x['grams'])]);
  }

  int fit(BasketFood f, double g) {
    final step = f.pieceGrams ?? 10;
    final most = f.maxPerMeal ~/ step * step;
    return min(most, max(1, (g / step).round()) * step);
  }

  double sum(double Function(BasketFood) v, bool Function(String) which) {
    var s = 0.0;
    for (var i = 0; i < ids.length; i++) {
      for (var j = 0; j < ids[i].length; j++) {
        final f = ids[i][j];
        if (f != null && which(f.id)) s += grams[i][j] / 100 * v(f);
      }
    }
    return s;
  }

  void scale(bool Function(String) which, double want, double Function(BasketFood) v) {
    final have = sum(v, which);
    if (have <= 0) return;
    final factor = ((want - sum(v, (id) => !which(id))) / have).clamp(0.3, 3.0);
    for (var i = 0; i < ids.length; i++) {
      for (var j = 0; j < ids[i].length; j++) {
        final f = ids[i][j];
        if (f != null && which(f.id)) {
          grams[i][j] = fit(f, grams[i][j] * factor).toDouble();
        }
      }
    }
  }

  bool isProtein(String id) => _proteinFoods.contains(id);
  bool isFat(String id) => _fatFoods.contains(id);
  bool isFill(String id) =>
      !isProtein(id) && !isFat(id) && !_vegFoods.contains(id);
  for (var k = 0; k < 10; k++) {
    scale(isProtein, t.protein * 1.03, (f) => f.p);
    scale(isFat, t.fat.toDouble(), (f) => f.f);
    scale(isFill, t.kcal.toDouble(), (f) => f.kcal);
  }
  // Still short of the calories when the fill foods hit their max a meal:
  // every food but the vegetables grows, then a piece of bread joins the
  // meals without one, then a little olive oil. A day a bit over the
  // budget beats a hungry one.
  bool notVeg(String id) => !_vegFoods.contains(id);
  bool short() => sum((f) => f.kcal, (_) => true) < t.kcal * 0.97;
  for (var k = 0; k < 4 && short(); k++) {
    scale(notVeg, t.kcal.toDouble(), (f) => f.kcal);
  }
  for (final (id, grows) in [('bread', isFill), ('olive_oil', isFat)]) {
    final extra = basketFood(id)!;
    for (var i = 0; i < meals.length && short(); i++) {
      if (ids[i].any((f) => f?.id == id) || ids[i].every((f) => f == null)) {
        continue;
      }
      final g = extra.pieceGrams ?? 10;
      (meals[i]['foods'] as List<Map<String, dynamic>>)
          .add({'id': id, 'grams': g});
      ids[i].add(extra);
      grams[i].add(g.toDouble());
    }
    for (var k = 0; k < 4 && short(); k++) {
      scale(grows, t.kcal.toDouble(), (f) => f.kcal);
    }
  }
  for (var i = 0; i < meals.length; i++) {
    final foods = meals[i]['foods'] as List<Map<String, dynamic>>;
    for (var j = 0; j < foods.length; j++) {
      final f = ids[i][j];
      if (f != null) foods[j]['grams'] = fit(f, grams[i][j]);
    }
  }
  return {...answer, 'meals': meals};
}

// What a model may write for a food on the list.
const _aliases = {
  'eggs': 'egg',
  'boiled_egg': 'egg',
  'chicken': 'chicken_thigh',
  'beef': 'ground_beef',
  'minced_meat': 'ground_beef',
  'fish': 'tilapia',
  'lentil': 'lentils',
  'fava_beans': 'foul',
  'ful': 'foul',
  'yogurt': 'laban',
  'yoghurt': 'laban',
  'cheese': 'white_cheese',
  'arabic_bread': 'bread',
  'pita': 'bread',
  'khubz': 'bread',
  'potatoes': 'potato',
  'vegetables': 'cooked_veg',
  'veg': 'cooked_veg',
  'oil': 'olive_oil',
  'peanut': 'peanuts',
  'date': 'dates',
  'almond': 'almonds',
};

int _distance(String a, String b) {
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = [i, ...List.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      cur[j] = min(
        min(cur[j - 1] + 1, prev[j] + 1),
        prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
    }
    prev = cur;
  }
  return prev[b.length];
}

/// The list's food for the id a model wrote, forgiving what a small model
/// gets wrong: case and spaces, plurals and common names ("eggs",
/// "yogurt"), a cut-off id ("humm") and a typo ("gound_beef"). Null for
/// anything else ("water", "butter"): it is left out of the plan.
BasketFood? basketFood(Object? raw) {
  final id = '${raw ?? ''}'.trim().toLowerCase().replaceAll(
    RegExp(r'[\s-]+'),
    '_',
  );
  if (id.isEmpty) return null;
  final hit = _byId[id] ?? _byId[_aliases[id]];
  if (hit != null) return hit;
  if (id.length >= 4) {
    final starts = [
      for (final f in jordanBasket)
        if (f.id.startsWith(id)) f,
    ];
    if (starts.length == 1) return starts.single;
  }
  // One wrong letter, two in a long id: "water" is not "dates".
  if (id.length >= 6) {
    final near = [
      for (final f in jordanBasket)
        if (_distance(id, f.id) <= (id.length >= 8 ? 2 : 1)) f,
    ];
    if (near.length == 1) return near.single;
  }
  return null;
}

/// Reads the AI's answer to [buildNutritionPrompt]. Every number comes from
/// the list, not from the AI. Null when the answer names none of the list's
/// foods (an answer in the old shape): the caller then reads it as before.
BasketPlan? readBasketAnswer(
  Map<String, dynamic> json,
  MealTargets t, {
  String languageCode = 'en',
}) {
  final ar = languageCode == 'ar';
  final unknown = <String>{};
  var named = 0;
  final meals = <AIPlanMeal>[];
  var cost = 0.0;
  var any = false;
  for (final m in json['meals'] as List? ?? const []) {
    if (m is! Map) continue;
    final foods = <AIPlanFood>[];
    for (final x in m['foods'] as List? ?? const []) {
      if (x is! Map) continue;
      named++;
      final f = basketFood(x['id']);
      if (f == null) {
        if (x['id'] != null) unknown.add('${x['id']}');
        continue;
      }
      any = true;
      final grams = _num(x['grams']).clamp(0, f.maxPerMeal.toDouble()).round();
      if (grams == 0) continue;
      final r = grams / 100;
      cost += r * f.jod;
      final pieces = f.pieceGrams == null ? 0 : (grams / f.pieceGrams!).round();
      foods.add(
        AIPlanFood(
          emoji: f.emoji,
          name: ar ? f.ar : f.en,
          amount: pieces > 0
              ? (ar ? '$pieces حبة (${grams}g)' : '$pieces pcs (${grams}g)')
              : '${grams}g',
          protein: (r * f.p).round(),
          carbs: (r * f.c).round(),
          fat: (r * f.f).round(),
          calories: (r * f.kcal).round(),
        ),
      );
    }
    if (foods.isEmpty) continue;
    int sum(int Function(AIPlanFood) v) => foods.fold(0, (a, e) => a + v(e));
    meals.add(
      AIPlanMeal(
        icon: '${m['icon'] ?? '🍽️'}',
        name: '${m['name'] ?? ''}',
        time: '${m['time'] ?? ''}',
        totalCalories: sum((e) => e.calories),
        protein: sum((e) => e.protein),
        carbs: sum((e) => e.carbs),
        fat: sum((e) => e.fat),
        foods: foods,
      ),
    );
  }
  if (!any) return null;

  int day(int Function(AIPlanMeal) v) => meals.fold(0, (a, e) => a + v(e));
  final kcal = day((m) => m.totalCalories);
  final protein = day((m) => m.protein);
  final problems = [
    // A stray one ("water", "butter") is just left out of the plan; a
    // third or more off the list means the answer ignored the list.
    if (unknown.length * 3 >= named)
      'used foods not on the list (${unknown.join(', ')}).',
    if (meals.length < 4) 'only ${meals.length} meals; give 4 to 6.',
    if ((kcal - t.kcal).abs() > t.kcal * 0.1)
      'the day came to $kcal kcal, not ${t.kcal}.',
    if (protein < t.protein * 0.9)
      'protein came to $protein g, under ${t.protein} g.',
    // The budget is the aim; up to a fifth over is fine when the day needs
    // it to reach its calories and protein.
    if (cost > t.budgetJod * budgetSlack)
      'the day costs ${cost.toStringAsFixed(2)} JOD, over '
          '${t.budgetJod.toStringAsFixed(1)} JOD: swap to cheaper protein.',
  ];
  final costLine = ar
      ? '💰 تكلفة أكل اليوم تقريباً ${cost.toStringAsFixed(1)} دينار'
      : '💰 About ${cost.toStringAsFixed(1)} JOD of food for the day';
  final summary = '${json['summary'] ?? ''}'.trim();
  return BasketPlan(
    AICoachPlan(
      summary: summary.isEmpty ? costLine : '$summary\n$costLine',
      totalCalories: kcal,
      caloriesBurned: _num(json['caloriesBurned']).round(),
      calorieDeficit: kcal - t.maintenance,
      waterLiters: _num(json['waterLiters']) > 0
          ? _num(json['waterLiters'])
          : 3.0,
      workoutFocus: '${json['workoutFocus'] ?? ''}',
      protein: AIMacroTarget(target: protein, current: 0),
      carbs: AIMacroTarget(target: day((m) => m.carbs), current: 0),
      fat: AIMacroTarget(target: day((m) => m.fat), current: 0),
      meals: meals,
    ),
    cost,
    problems,
  );
}

/// The food rule for the AI tracking meal schedule, which writes its meals
/// as free text: the same list and budget, by name.
String basketRuleLine() =>
    '- Every food must come from this list of everyday foods sold in any '
    'Jordanian supermarket at middle-income prices: '
    '${jordanBasket.map((f) => f.en).join(', ')}. The whole day must stay '
    'cheap (about 3.5 to 4.5 JOD): reach protein mostly with eggs, lentils, '
    'foul, chickpeas, laban, chicken and sardines. NO salmon, quinoa, '
    'avocado, berries, protein powder or any imported or specialty item.';
