import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/nutrition/data/daily_meal_tracking_repository.dart';

void main() {
  test('completion and undo persist matching monitor totals without erasing water', () async {
    final db = FakeFirebaseFirestore();
    final repo = DailyMealTrackingRepository(firestore: db);
    final user = db.collection('users').doc('p1');
    await user.set({'uid': 'p1'});
    final date = DateTime.now().toIso8601String().split('T').first;
    final day = user.collection('daily_nutrition').doc(date);
    await day.set({'waterMl': 750});
    await user.collection('coachNutritionPlan').doc('current').set({
      'updatedAt': Timestamp.fromMillisecondsSinceEpoch(1000),
      'meals': [{'name': 'Lunch', 'foods': [
        {'name': 'Food', 'calories': 321, 'protein': 12.5, 'carbs': 20.0, 'fat': 4.0},
      ]}],
    });
    await repo.toggleMeal(playerUid: 'p1', mealIdx: 0, mealNames: ['Lunch']);
    var data = (await day.get()).data()!;
    expect(data['caloriesCurrent'], 321);
    expect(data['proteinCurrent'], 12.5);
    expect(data['waterMl'], 750);
    await repo.toggleMeal(playerUid: 'p1', mealIdx: 0, mealNames: ['Lunch']);
    data = (await day.get()).data()!;
    expect(data['caloriesCurrent'], 0);
    expect(data['totalCaloriesTarget'], 321);
    await expectLater(repo.toggleMeal(playerUid: 'p1', mealIdx: 0, mealNames: ['Old meal']),
      throwsStateError);
    expect((await day.get()).data()!['caloriesCurrent'], 0);
  });
}
