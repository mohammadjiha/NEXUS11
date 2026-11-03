// test/unit/models/meal_scan_test.dart
//
// The food-photo scanner's plate math: item totals, the plate as one
// loggable food, and parsing what analyzeFoodPhoto returns.
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/nutrition/domain/models/food_model.dart';
import 'package:nexus/src/features/nutrition/domain/models/meal_scan.dart';

void main() {
  const rice = ScannedFoodItem(
    foodId: 'rice',
    source: ScanSource.db,
    nameEn: 'Rice',
    nameAr: 'رز',
    seenAs: 'رز',
    emoji: '🍚',
    grams: 200,
    per100: Per100(calories: 130, protein: 2.7, carbs: 28, fat: 0.3),
  );
  const chicken = ScannedFoodItem(
    foodId: null,
    source: ScanSource.ai,
    nameEn: 'Grilled chicken',
    nameAr: 'دجاج مشوي',
    seenAs: 'دجاج مشوي',
    emoji: '🍽️',
    grams: 150,
    per100: Per100(calories: 165, protein: 31, carbs: 0, fat: 3.6),
  );

  group('MealScan', () {
    test('totals scale each item by its grams', () {
      const scan = MealScan([rice, chicken]);
      expect(scan.grams, 350);
      expect(scan.calories, closeTo(260 + 247.5, 0.01));
      expect(scan.protein, closeTo(5.4 + 46.5, 0.01));
    });

    test('the logged food equals the plate, and grams still scale it', () {
      const scan = MealScan([rice, chicken]);
      final food = scan.toFoodModel('ar', fallbackName: 'x');
      expect(food.servingSize, '100g');
      expect(food.servings, closeTo(3.5, 1e-9));
      expect(food.totalCalories, closeTo(scan.calories, 0.01));
      expect(food.grams, closeTo(350, 1e-9));
      expect(food.nameAr, 'رز + دجاج مشوي');
    });

    test('changing grams changes the calories', () {
      expect(rice.withGrams(100).calories, closeTo(130, 0.01));
      expect(rice.withGrams(0).grams, 1);
    });
  });

  test('the server answer is parsed', () {
    final item = ScannedFoodItem.fromMap({
      'foodId': 'mansaf',
      'source': 'db',
      'nameEn': 'Mansaf',
      'nameAr': 'منسف',
      'grams': 420,
      'confidence': 0.9,
      'per100': {'calories': 197, 'protein': 10.7, 'carbs': 16.6, 'fat': 9.5},
      'portions': [
        {'label': 'Small plate', 'labelAr': 'صحن صغير', 'grams': 350},
      ],
    });
    expect(item.source, ScanSource.db);
    expect(item.calories, closeTo(827.4, 0.01));
    expect(item.portions.single.grams, 350);
  });

  test('a database food is converted to per 100 g', () {
    const f = FoodModel(
      id: 'm',
      name: 'Mansaf',
      emoji: '🍛',
      servingSize: '1 plate (500g)',
      calories: 985,
      protein: 53.3,
      carbs: 83.1,
      fat: 47.6,
      fiber: 2.4,
      gymScore: 6,
      tags: [],
    );
    expect(Per100.ofFood(f).calories, closeTo(197, 0.01));
    expect(scanBaseGrams('1 cup (240ml)'), 240);
    expect(scanBaseGrams('1 piece'), 100);
  });
}
