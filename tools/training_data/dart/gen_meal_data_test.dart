// Builds v6 meal-plan training rows with the app's OWN code: the prompt is
// buildNutritionPrompt + languageDirective, exactly what the app sends, and
// every answer passes readBasketAnswer with no problem (calories within 10%,
// protein, budget, 4-6 meals, foods from the Jordan list).
// tools/training_data/generate_with_gemini.py copies it into test/, runs it
// and removes it; by hand:
//   MEALS_OUT=/path/meal_rows.jsonl MEALS_N=900 MEALS_SEED=61 flutter test test/gen_meal_data_test.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coaching/services/ai_coach_service.dart';
import 'package:nexus/src/features/coaching/services/jordan_meal_plan.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

T pick<T>(Random r, List<T> xs) => xs[r.nextInt(xs.length)];

final food = {for (final f in jordanBasket) f.id: f};

const protein = {
  'egg',
  'chicken_breast',
  'chicken_thigh',
  'ground_beef',
  'tuna',
  'sardines',
  'tilapia',
  'lentils',
  'foul',
  'hummus',
  'chickpeas',
  'laban',
  'milk',
  'labneh',
  'white_cheese',
};
const fat = {'olive_oil', 'tahini', 'peanuts', 'peanut_butter', 'almonds'};
const fixed = {'salad', 'cooked_veg'};
// Everything else fills the calories: bread, rice, bulgur, pasta, oats,
// potatoes, fruit, dates.

const start = {
  'egg': 100,
  'chicken_breast': 150,
  'chicken_thigh': 150,
  'ground_beef': 100,
  'tuna': 120,
  'sardines': 100,
  'tilapia': 150,
  'lentils': 200,
  'foul': 200,
  'hummus': 100,
  'chickpeas': 150,
  'laban': 200,
  'milk': 250,
  'labneh': 60,
  'white_cheese': 50,
  'bread': 80,
  'rice': 200,
  'bulgur': 200,
  'pasta': 200,
  'oats': 60,
  'potato': 200,
  'sweet_potato': 150,
  'salad': 150,
  'cooked_veg': 150,
  'banana': 120,
  'apple': 180,
  'orange': 150,
  'dates': 40,
  'olive_oil': 10,
  'tahini': 15,
  'peanuts': 30,
  'peanut_butter': 20,
  'almonds': 20,
};

// Meals a Jordanian family eats, by slot. Cheaper ones are listed twice.
const meals = <String, List<List<String>>>{
  'Breakfast': [
    ['foul', 'bread', 'salad', 'olive_oil'],
    ['foul', 'bread', 'salad', 'olive_oil'],
    ['egg', 'bread', 'salad'],
    ['egg', 'bread', 'salad'],
    ['egg', 'labneh', 'bread'],
    ['oats', 'milk', 'banana'],
    ['hummus', 'egg', 'bread'],
    ['white_cheese', 'egg', 'bread', 'salad'],
    ['labneh', 'bread', 'olive_oil', 'salad'],
  ],
  'Snack': [
    ['laban', 'dates'],
    ['laban', 'dates'],
    ['banana', 'peanuts'],
    ['apple', 'peanut_butter'],
    ['milk', 'dates'],
    ['orange', 'almonds'],
    ['laban', 'oats', 'banana'],
  ],
  'Lunch': [
    ['chicken_thigh', 'rice', 'salad'],
    ['chicken_thigh', 'rice', 'salad'],
    ['chicken_breast', 'rice', 'cooked_veg'],
    ['lentils', 'rice', 'salad', 'olive_oil'],
    ['lentils', 'bulgur', 'salad', 'olive_oil'],
    ['chicken_thigh', 'bulgur', 'cooked_veg'],
    ['chicken_breast', 'pasta', 'cooked_veg'],
    ['ground_beef', 'potato', 'salad'],
    ['tilapia', 'rice', 'salad', 'tahini'],
    ['chickpeas', 'bulgur', 'cooked_veg', 'olive_oil'],
  ],
  'Pre-Workout': [
    ['banana', 'dates'],
    ['bread', 'labneh'],
    ['oats', 'milk'],
    ['banana', 'peanut_butter'],
  ],
  'Post-Workout': [
    ['tuna', 'bread', 'salad'],
    ['egg', 'potato', 'salad'],
    ['chicken_breast', 'sweet_potato'],
    ['laban', 'banana', 'oats'],
    ['chicken_thigh', 'potato', 'cooked_veg'],
  ],
  'Dinner': [
    ['labneh', 'bread', 'salad', 'olive_oil'],
    ['egg', 'bread', 'cooked_veg'],
    ['white_cheese', 'bread', 'salad'],
    ['tuna', 'potato', 'salad'],
    ['sardines', 'bread', 'salad'],
    ['hummus', 'egg', 'bread'],
    ['laban', 'egg', 'bread'],
  ],
};

const slotAr = {
  'Breakfast': ('فطور', '🌅'),
  'Snack': ('سناك', '🍎'),
  'Lunch': ('غدا', '🍽️'),
  'Pre-Workout': ('قبل التمرين', '⚡'),
  'Post-Workout': ('بعد التمرين', '💪'),
  'Dinner': ('عشا', '🌙'),
};

const times = {
  'Breakfast': ['07:30 AM', '08:00 AM', '09:00 AM'],
  'Snack': ['11:00 AM', '11:30 AM', '05:00 PM'],
  'Lunch': ['01:30 PM', '02:00 PM', '02:30 PM'],
  'Pre-Workout': ['04:30 PM', '05:00 PM'],
  'Post-Workout': ['07:00 PM', '07:30 PM'],
  'Dinner': ['09:00 PM', '09:30 PM'],
};

int roundTo(BasketFood f, double g) {
  final step = f.pieceGrams ?? 10;
  final n = max(1, (g / step).round());
  return min(n * step, f.maxPerMeal ~/ step * step);
}

/// Grams for [day] (meal -> ids) that hit [t]: protein foods for protein,
/// fat foods for fat, the rest for calories.
List<List<int>> solve(List<List<String>> day, MealTargets t) {
  final g = [
    for (final m in day) [for (final id in m) start[id]!.toDouble()],
  ];
  double total(double Function(BasketFood) v, bool Function(String) which) {
    var s = 0.0;
    for (var i = 0; i < day.length; i++) {
      for (var j = 0; j < day[i].length; j++) {
        if (which(day[i][j])) s += g[i][j] / 100 * v(food[day[i][j]]!);
      }
    }
    return s;
  }

  void scale(bool Function(String) which, double factor) {
    for (var i = 0; i < day.length; i++) {
      for (var j = 0; j < day[i].length; j++) {
        if (which(day[i][j])) {
          final f = food[day[i][j]]!;
          g[i][j] = roundTo(f, g[i][j] * factor.clamp(0.3, 3)).toDouble();
        }
      }
    }
  }

  bool isP(String id) => protein.contains(id);
  bool isF(String id) => fat.contains(id);
  bool isC(String id) => !isP(id) && !isF(id) && !fixed.contains(id);
  bool all(String _) => true;
  for (var k = 0; k < 10; k++) {
    final p = total((f) => f.p, isP);
    if (p > 0)
      scale(isP, (t.protein * 1.03 - total((f) => f.p, (id) => !isP(id))) / p);
    final f = total((f) => f.f, isF);
    if (f > 0) scale(isF, (t.fat - total((f) => f.f, (id) => !isF(id))) / f);
    final c = total((f) => f.kcal, isC);
    if (c > 0)
      scale(isC, (t.kcal - total((f) => f.kcal, (id) => !isC(id))) / c);
  }
  total((f) => f.kcal, all);
  return [
    for (final m in g) [for (final x in m) x.round()],
  ];
}

Map<String, dynamic> player(Random r) {
  final female = r.nextInt(10) < 3;
  final age = 16 + r.nextInt(35);
  final height = (female ? 155 + r.nextInt(20) : 165 + r.nextInt(25))
      .toDouble();
  final bmi = 19 + r.nextDouble() * 15;
  final weight = (bmi * pow(height / 100, 2) * 10).round() / 10;
  final hasInBody = r.nextInt(10) < 6;
  final bf = hasInBody
      ? ((female ? 18 : 10) + (bmi - 19) * 1.3 + r.nextDouble() * 4)
            .clamp(6, 48)
            .roundToDouble()
      : 0.0;
  final goal = bmi > 28
      ? pick(r, ['lose_fat', 'lose_fat', 'recomp'])
      : bmi < 22
      ? pick(r, ['build_muscle', 'build_muscle', 'strength', 'recomp'])
      : pick(r, ['build_muscle', 'lose_fat', 'recomp', 'strength', 'power']);
  return {
    'weight': weight,
    'height': height,
    'bodyFat': bf,
    'muscleMass': hasInBody
        ? (weight * (1 - bf / 100) * 0.55 * 10).round() / 10
        : 0.0,
    'fatFreeMass': 0.0,
    'bodyWater': 0.0,
    'bmr': hasInBody
        ? (370 + 21.6 * weight * (1 - bf / 100)).roundToDouble()
        : 0.0,
    'metabolicAge': 0,
    'age': age,
    'gender': female ? 'female' : 'male',
    'goal': goal,
    'fitnessLevel': pick(r, [
      'beginner',
      'beginner',
      'intermediate',
      'advanced',
    ]),
    'trainingMode': pick(r, ['gym_only', 'gym_only', 'gym_only', 'hybrid']),
  };
}

String summary(
  Random r,
  String goal,
  BasketPlan read,
  MealTargets t,
  List<String> ids,
  bool ar,
) {
  final k = read.plan.totalCalories;
  final p = read.plan.protein.target;
  final c = read.plan.carbs.target;
  final d = (k - t.maintenance).abs();
  const cheap = [
    'egg',
    'lentils',
    'foul',
    'laban',
    'chicken_thigh',
    'sardines',
    'chickpeas',
  ];
  final used = [
    for (final id in cheap)
      if (ids.contains(id)) food[id]!,
  ];
  final names = used
      .take(3)
      .map((f) => ar ? f.ar : f.en.toLowerCase())
      .toList();
  final g = TrainingProfile(goal: goal).normalizedGoal;
  final first = ar
      ? switch (g) {
          'fat_loss' => pick(r, [
            'هدفك تنزيل دهون: حطيتلك $k سعرة، أقل من حاجتك بحوالي $d، وبروتين $pغ عشان تحافظ على عضلك 🔥',
            'خطة تنشيف: $k سعرة يعني عجز حوالي $d سعرة، والبروتين عالي ($pغ) عشان العضل ما يروح 🔥',
          ]),
          'muscle_gain' => pick(r, [
            'هدفك تبني عضل: $k سعرة، فوق حاجتك بحوالي $d عشان تزيد بدون دهون كثير، وبروتين $pغ 💪',
            'خطة تضخيم نظيف: $k سعرة وبروتين $pغ، زيادة خفيفة ($d سعرة) عشان العضل يكبر 💪',
          ]),
          'strength' || 'power' =>
            'هدفك قوة: $k سعرة وبروتين $pغ، وكربوهيدرات $cغ عشان طاقة التمرين الثقيل 🏋️',
          _ =>
            'هدفك تحافظ وتتحسن: $k سعرة قريبة من حاجتك، وبروتين $pغ يساعدك تبني عضل وتنزل دهون مع بعض 💪',
        }
      : switch (g) {
          'fat_loss' =>
            'Fat loss: $k kcal, about $d under your maintenance, with $p g protein to keep your muscle 🔥',
          'muscle_gain' =>
            'Muscle gain: $k kcal, about $d over maintenance for a lean bulk, with $p g protein 💪',
          'strength' || 'power' =>
            'Strength: $k kcal and $p g protein, with $c g carbs to fuel heavy training 🏋️',
          _ =>
            'Recomp: $k kcal, close to maintenance, with $p g protein to build muscle and lose fat together 💪',
        };
  if (names.isEmpty) return first;
  final list = ar ? names.join('، ') : names.join(', ');
  final second = ar
      ? pick(r, [
          'البروتين معظمه من $list لأنهم من أرخص مصادر البروتين بالأردن.',
          'اعتمدت على $list عشان الخطة تضل رخيصة ومتوفرة بأي سوبرماركت.',
        ])
      : 'Most protein comes from $list, some of the cheapest protein in Jordan.';
  return '$first\n$second';
}

void main() {
  test('generate', () async {
    final out = Platform.environment['MEALS_OUT'] ?? 'meal_rows.jsonl';
    final n = int.parse(Platform.environment['MEALS_N'] ?? '900');
    // A new seed gives new players (61 made the v6/v7 rows).
    final r = Random(int.parse(Platform.environment['MEALS_SEED'] ?? '61'));
    final sink = File(out).openWrite();
    var made = 0;
    var tries = 0;
    while (made < n && tries < n * 20) {
      tries++;
      final user = player(r);
      final t = mealTargetsFor(user);
      final lang = r.nextInt(10) < 8 ? 'ar' : 'en';
      final ar = lang == 'ar';
      final count = t.kcal < 2000
          ? pick(r, [4, 5])
          : (t.kcal < 2800 ? 5 : pick(r, [5, 6]));
      final slots = switch (count) {
        4 => ['Breakfast', 'Lunch', 'Snack', 'Dinner'],
        5 => [
          'Breakfast',
          'Snack',
          'Lunch',
          pick(r, ['Pre-Workout', 'Post-Workout']),
          'Dinner',
        ],
        _ => [
          'Breakfast',
          'Snack',
          'Lunch',
          'Pre-Workout',
          'Post-Workout',
          'Dinner',
        ],
      };
      BasketPlan? read;
      Map<String, dynamic>? answer;
      List<String> ids = [];
      for (var attempt = 0; attempt < 30 && read == null; attempt++) {
        final day = [for (final s in slots) pick(r, meals[s]!)];
        ids = [for (final m in day) ...m];
        final seen = <String, int>{};
        if (ids.any((id) => (seen[id] = (seen[id] ?? 0) + 1) > 2)) continue;
        final grams = solve(day, t);
        final a = <String, dynamic>{
          'summary': '',
          'caloriesBurned': 300 + 50 * r.nextInt(5),
          'waterLiters':
              ((user['weight'] as double) * 0.035 + 0.5).clamp(2, 5) *
              2 ~/
              1 /
              2,
          'workoutFocus': ar ? 'يوم تمرين' : 'Training day',
          'meals': [
            for (var i = 0; i < slots.length; i++)
              {
                'name': ar ? slotAr[slots[i]]!.$1 : slots[i],
                'icon': slotAr[slots[i]]!.$2,
                'time': slots[i] == 'Snack' && count == 4
                    ? '05:00 PM'
                    : pick(
                        r,
                        times[slots[i]]!
                            .where((x) => count == 4 || x != '05:00 PM')
                            .toList(),
                      ),
                'foods': [
                  for (var j = 0; j < day[i].length; j++)
                    {'id': day[i][j], 'grams': grams[i][j]},
                ],
              },
          ],
        };
        final got = readBasketAnswer(a, t, languageCode: lang);
        if (got == null || got.problems.isNotEmpty) continue;
        // Tighter than the app's own check, so the model learns to aim well.
        if ((got.plan.totalCalories - t.kcal).abs() > t.kcal * 0.06) continue;
        final f = got.plan.fat.target;
        if ((f - t.fat).abs() > t.fat * 0.25) continue;
        read = got;
        answer = a;
      }
      if (read == null || answer == null) continue;
      answer['summary'] = summary(r, user['goal'] as String, read, t, ids, ar);
      final prompt =
          buildNutritionPrompt(user, t) +
          AICoachService.languageDirective(lang);
      sink.writeln(
        jsonEncode({
          'id': 'm${made.toString().padLeft(5, '0')}',
          'lang': lang,
          'prompt': prompt,
          'answer': jsonEncode(answer),
          'kcal': read.plan.totalCalories,
          'target': t.kcal,
          'cost': double.parse(read.costJod.toStringAsFixed(2)),
          'budget': t.budgetJod,
        }),
      );
      made++;
    }
    await sink.close();
    // ignore: avoid_print
    print('$made rows from $tries players -> $out');
    expect(made, n);
  });
}
