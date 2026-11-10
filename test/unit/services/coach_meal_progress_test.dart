import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/nutrition/domain/models/coach_nutrition_plan.dart';

void main() {
  final plan = CoachNutritionPlan.fromMap({
    'meals': [
      {'name': 'Breakfast', 'foods': [
        {'name': 'Food A', 'calories': 123, 'protein': 10.5, 'carbs': 12.2, 'fat': 3.1},
      ]},
      {'name': 'Lunch', 'foods': [
        {'name': 'Food B', 'calories': 400, 'protein': 25.0, 'carbs': 45.0, 'fat': 10.0},
      ]},
    ],
  });
  test('completed meals share exact calories and fractional macros', () {
    final totals = coachMealProgress(plan, [
      {'completed': true}, {'completed': false},
    ]);
    expect(totals['caloriesCurrent'], 123);
    expect(totals['proteinCurrent'], 10.5);
    expect(totals['totalCaloriesTarget'], 523);
    expect(totals['proteinTarget'], 35.5);
  });
  test('undo and empty progress reset consumed values while keeping targets', () {
    final totals = coachMealProgress(plan, [{'completed': false}]);
    expect(totals['caloriesCurrent'], 0);
    expect(totals['proteinCurrent'], 0);
    expect(totals['totalCaloriesTarget'], 523);
  });
}
