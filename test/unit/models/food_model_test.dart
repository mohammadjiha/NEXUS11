// test/unit/models/food_model_test.dart
//
// FoodModel's variant / portion / recipe fields, checked against the real
// food database that gets uploaded to Firestore (tool/foods_db.json).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:nexus/src/features/nutrition/domain/food_categories.dart';
import 'package:nexus/src/features/nutrition/domain/models/food_model.dart';

void main() {
  final raw = jsonDecode(File('tool/foods_db.json').readAsStringSync()) as List;
  final foods = {
    for (final m in raw.cast<Map<String, dynamic>>())
      m['id'] as String: FoodModel.fromMap(m['id'] as String, m),
  };

  test('every food in the database parses with a positive serving', () {
    expect(foods.length, greaterThan(1000));
    for (final f in foods.values) {
      expect(f.nameAr, isNotNull, reason: f.id);
      expect(f.baseGrams, greaterThan(0), reason: f.id);
    }
  });

  test('a recipe dish carries the sum of its ingredients', () {
    final dishes = foods.values.where((f) => f.recipe.isNotEmpty).toList();
    expect(dishes.length, greaterThanOrEqualTo(13));
    for (final d in dishes) {
      final grams = d.recipe.fold(0.0, (a, i) => a + i.grams);
      final kcal = d.recipe.fold(0.0, (a, i) => a + i.totalCalories);
      expect(d.baseGrams, closeTo(grams, 0.5), reason: d.id);
      expect(d.calories, closeTo(kcal, 1), reason: d.id);
    }
  });

  test('look-alike foods are split, not one generic entry', () {
    List<String> group(String g) => foods.values
        .where((f) => f.variantGroup == g)
        .map((f) => f.nameAr!)
        .toList();
    expect(group('rice'), containsAll(['رز أبيض نيء', 'رز أبيض مطبوخ بالزيت']));
    expect(group('chicken_breast'), contains('صدر دجاج مقلي بالزيت بدون طحين'));
    expect(group('shawarma_chicken'), contains('شاورما دجاج صاج عادي'));
    expect(group('mansaf').length, greaterThanOrEqualTo(2));
  });

  test('editing a dish by ingredients rebuilds its macros', () {
    final mansaf = foods['mansaf_with_lamb_jameed']!;
    expect(mansaf.needsSetup, isTrue);

    // Double the meat, drop the bread.
    final mine = mansaf.fromIngredients([
      for (final i in mansaf.recipe)
        i.nameAr.contains('لحم')
            ? i.withGrams(i.grams * 2)
            : i.nameAr.contains('شراك')
            ? i.withGrams(0)
            : i,
    ]);

    final meat = mansaf.recipe.firstWhere((i) => i.nameAr.contains('لحم'));
    final bread = mansaf.recipe.firstWhere((i) => i.nameAr.contains('شراك'));
    expect(
      mine.calories,
      closeTo(mansaf.calories + meat.totalCalories - bread.totalCalories, 1),
    );
    expect(mine.recipe.length, mansaf.recipe.length - 1);
    expect(mine.baseGrams, closeTo(mansaf.baseGrams + meat.grams - 30, 1));
    expect(mine.id, isNot(mansaf.id));
  });

  test('a plate size scales the logged macros by weight', () {
    final mansaf = foods['mansaf_with_lamb_jameed']!;
    final large = mansaf.portions.last;
    final logged = mansaf.copyWith(servings: large.grams / mansaf.baseGrams);
    expect(logged.grams, closeTo(large.grams, 0.01));
    expect(
      logged.totalCalories,
      closeTo(mansaf.calories * large.grams / mansaf.baseGrams, 0.01),
    );
  });

  test('variant, portions and recipe survive a save and reload', () {
    final dish = foods['musakhan_rolls']!.copyWith(servings: 3);
    final back = FoodModel.fromJson(dish.toJson());
    expect(back.variantGroup, dish.variantGroup);
    expect(back.portions.length, dish.portions.length);
    expect(back.recipe.length, dish.recipe.length);
    expect(back.totalCalories, closeTo(dish.totalCalories, 0.01));
  });

  test('every food sits in one of the 16 categories with known tags', () {
    final keys = FoodCategories.all.map((c) => c.key).toSet();
    final known = {
      for (final g in FoodCategories.groups) ...g.options.map((o) => o.tag),
    };
    expect(keys.length, 16);
    for (final f in foods.values) {
      expect(keys, contains(f.category), reason: f.id);
      expect(f.subcategoryAr, isNotNull, reason: f.id);
      expect(known, containsAll(f.filterTags), reason: f.id);
    }
    for (final k in keys) {
      expect(foods.values.where((f) => f.category == k), isNotEmpty, reason: k);
    }
  });

  test('a food can carry several properties at once', () {
    final hummus = foods['hummus_tahini_dip']!;
    expect(hummus.category, 'legumes');
    expect(hummus.filterTags, containsAll(['trait:vegan', 'allergen:sesame']));
    final mansaf = foods['mansaf_with_lamb_jameed']!;
    expect(mansaf.filterTags, containsAll(['allergen:dairy', 'source:home']));
    expect(mansaf.filterTags, isNot(contains('trait:vegetarian')));
  });

  test('filters: OR inside a group, AND across groups, allergens exclude', () {
    final all = foods.values.toList();

    final grains = const FoodFilter(category: 'grains').apply(all);
    expect(grains.every((f) => f.category == 'grains'), isTrue);

    final rawOrBoiled = const FoodFilter(
      category: 'grains',
      tags: {'prep:raw', 'prep:boiled'},
    ).apply(all);
    expect(rawOrBoiled, isNotEmpty);
    expect(
      rawOrBoiled.every(
        (f) =>
            f.filterTags.contains('prep:raw') ||
            f.filterTags.contains('prep:boiled'),
      ),
      isTrue,
    );

    final noDairy = const FoodFilter(
      category: 'sweets',
      tags: {'allergen:dairy'},
    ).apply(all);
    expect(noDairy, isNotEmpty);
    expect(
      noDairy.any((f) => f.filterTags.contains('allergen:dairy')),
      isFalse,
    );

    final shelf = const FoodFilter(
      category: 'grains',
      subcategory: 'Rice',
    ).apply(all);
    expect(shelf.length, greaterThanOrEqualTo(10));
  });
}
