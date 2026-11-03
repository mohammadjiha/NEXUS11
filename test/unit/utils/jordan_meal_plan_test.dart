import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coaching/services/jordan_meal_plan.dart';

void main() {
  final user = {
    'age': 25,
    'gender': 'male',
    'weight': 80,
    'height': 178,
    'bodyFat': 18,
    'bmr': 0,
    'goal': 'lose_fat',
    'fitnessLevel': 'intermediate',
  };

  group('the day\'s targets', () {
    test('a cut sits under maintenance, with protein at 2 g a kilo', () {
      final t = mealTargetsFor(user);
      expect(t.kcal, lessThan(t.maintenance));
      expect(t.maintenance - t.kcal, inInclusiveRange(300, 600));
      expect(t.protein, 160);
      expect(t.fat, greaterThanOrEqualTo(64));
      expect(t.budgetJod, 3.5);
      expect(4 * t.protein + 4 * t.carbs + 9 * t.fat, closeTo(t.kcal, 10));
    });

    test('a bulk sits over maintenance', () {
      final t = mealTargetsFor({...user, 'goal': 'gain_muscle'});
      expect(t.kcal, greaterThan(t.maintenance));
    });

    test('a heavy player gets protein by lean mass, not by weight', () {
      final t = mealTargetsFor({...user, 'weight': 130, 'bodyFat': 35});
      expect(t.protein, lessThan(2 * 130));
      expect(t.protein, (2.2 * 130 * 0.65).round());
    });
  });

  group('the prompt', () {
    final t = mealTargetsFor(user);
    final p = buildNutritionPrompt(user, t);

    test('keeps the first line the function routes by', () {
      expect(
        p.startsWith('You are an elite, highly critical AI personal trainer'),
        isTrue,
      );
    });

    test('carries the targets, the budget and every food on the list', () {
      expect(p, contains('${t.kcal} kcal'));
      expect(p, contains('3.5 JOD'));
      for (final f in jordanBasket) {
        expect(p, contains('- ${f.id}: '), reason: f.id);
      }
      expect(p.toLowerCase(), isNot(contains('salmon')));
      expect(p.toLowerCase(), isNot(contains('quinoa')));
    });

    test('says what was wrong on the retry', () {
      expect(
        buildNutritionPrompt(user, t, feedback: 'too dear.'),
        contains('YOUR LAST ANSWER WAS OFF: too dear. Fix it.'),
      );
    });
  });

  group('reading the answer', () {
    final t = mealTargetsFor(user);

    Map<String, dynamic> meal(String name, List<(String, num)> foods) => {
      'name': name,
      'icon': '🍽️',
      'time': '08:00 AM',
      'foods': [
        for (final (id, g) in foods) {'id': id, 'grams': g},
      ],
    };

    test('numbers and cost come from the list, not the AI', () {
      final read = readBasketAnswer(
        {
          'summary': 'خطة تنشيف',
          'meals': [
            meal('فطور', [('egg', 200), ('bread', 80)]),
          ],
        },
        t,
        languageCode: 'ar',
      )!;
      final eggs = read.plan.meals.single.foods.first;
      expect(eggs.name, 'بيض');
      expect(eggs.amount, '4 حبة (200g)');
      expect(eggs.calories, 286);
      expect(eggs.protein, 25);
      expect(read.costJod, closeTo(2 * 0.22 + 0.8 * 0.04, 0.001));
      expect(read.plan.totalCalories, 286 + 220);
      expect(read.plan.summary, contains('دينار'));
      expect(read.problems, isNotEmpty); // one meal, far under the target
    });

    test('grams over a food\'s max are cut to the max', () {
      final read = readBasketAnswer({
        'meals': [
          meal('Lunch', [('olive_oil', 80)]),
        ],
      }, t)!;
      expect(read.plan.meals.single.foods.single.amount, '20g');
    });

    test('foods off the list are dropped and named as a problem', () {
      final read = readBasketAnswer({
        'meals': [
          meal('Lunch', [('salmon', 200), ('rice', 200)]),
        ],
      }, t)!;
      expect(read.plan.meals.single.foods.single.name, 'Cooked rice');
      expect(read.problems.first, contains('salmon'));
    });

    test('a day over the budget is a problem', () {
      final read = readBasketAnswer({
        'meals': [
          for (var i = 0; i < 4; i++)
            meal('M$i', [('ground_beef', 150), ('almonds', 30)]),
        ],
      }, t)!;
      expect(read.costJod, greaterThan(t.budgetJod));
      expect(read.problems.any((p) => p.contains('JOD')), isTrue);
    });

    test('an answer in the old shape is left to the old reader', () {
      expect(
        readBasketAnswer({
          'meals': [
            {
              'name': 'Breakfast',
              'foods': [
                {'name': 'Oats', 'amount': '80g', 'calories': 300},
              ],
            },
          ],
        }, t),
        isNull,
      );
    });
  });

  group('the app sets the grams', () {
    final t = mealTargetsFor(user);
    Map<String, dynamic> meal(List<(String, num)> foods) => {
          'name': 'M',
          'foods': [
            for (final (id, g) in foods) {'id': id, 'grams': g},
          ],
        };

    test('a day with the right foods but wrong grams comes out on target', () {
      final guessed = {
        'meals': [
          meal([('foul', 100), ('bread', 40), ('salad', 150), ('olive_oil', 5)]),
          meal([('laban', 100), ('dates', 16)]),
          meal([('chicken_thigh', 300), ('rice', 400), ('salad', 150)]),
          meal([('tuna', 60), ('egg', 50), ('bread', 240)]),
        ],
      };
      expect(readBasketAnswer(guessed, t)!.problems, isNotEmpty);
      final fitted = fitPortions(guessed, t);
      expect(readBasketAnswer(fitted, t)!.problems, isEmpty);
      final grams = [
        for (final m in fitted['meals'] as List)
          for (final f in (m as Map)['foods'] as List) (f as Map)['grams'] as int,
      ];
      expect(grams.every((g) => g % 10 == 0 || g % 8 == 0), isTrue);
    });

    test('a day whose fill foods hit their max still reaches its calories', () {
      final guessed = {
        'meals': [
          meal([('egg', 100), ('dates', 16)]),
          meal([('chicken_thigh', 150), ('salad', 150)]),
          meal([('laban', 200), ('dates', 16)]),
          meal([('tuna', 100), ('cooked_veg', 150)]),
        ],
      };
      final fitted = fitPortions(guessed, t);
      final read = readBasketAnswer(fitted, t)!;
      expect(read.problems, isEmpty);
      expect((read.plan.totalCalories - t.kcal).abs(), lessThanOrEqualTo(t.kcal * 0.1));
    });

    test('never over a food\'s max, and whole eggs', () {
      final fitted = fitPortions({
        'meals': [
          meal([('egg', 30), ('bread', 80)]),
        ],
      }, t);
      final foods = ((fitted['meals'] as List).single as Map)['foods'] as List;
      expect((foods[0] as Map)['grams'], lessThanOrEqualTo(250));
      expect(((foods[0] as Map)['grams'] as int) % 50, 0);
      expect((foods[1] as Map)['grams'], lessThanOrEqualTo(240));
    });
  });

  group('the ids a small model writes', () {
    test('typos, cut-off ids and common names find the list\'s food', () {
      expect(basketFood('gound_beef')?.id, 'ground_beef');
      expect(basketFood('humm')?.id, 'hummus');
      expect(basketFood('Eggs')?.id, 'egg');
      expect(basketFood('olive oil')?.id, 'olive_oil');
      expect(basketFood('yogurt')?.id, 'laban');
    });

    test('anything else is not a food on the list', () {
      for (final id in ['water', 'butter', 'bowl', 'honey', 'bun', 'gordon瘦肉丸']) {
        expect(basketFood(id), isNull, reason: id);
      }
    });

    test('a stray one is left out without failing the plan', () {
      final t = mealTargetsFor(user);
      final read = readBasketAnswer({
        'meals': [
          {
            'foods': [
              {'id': 'egg', 'grams': 100},
              {'id': 'bread', 'grams': 80},
              {'id': 'water', 'grams': 250},
              {'id': 'salad', 'grams': 150},
            ],
          },
        ],
      }, t)!;
      expect(read.plan.meals.single.foods.length, 3);
      expect(read.problems.any((p) => p.contains('water')), isFalse);
    });
  });
}
