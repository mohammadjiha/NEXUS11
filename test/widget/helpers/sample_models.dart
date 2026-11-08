// One of each model the screens show, filled in enough to render.

import 'package:nexus/src/features/coaching/domain/models/ai_coach_report.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/machines/models/machine_models.dart';
import 'package:nexus/src/features/meal_vendors/domain/models/meal_vendor_models.dart';
import 'package:nexus/src/features/nutrition/domain/models/diet_template_model.dart';
import 'package:nexus/src/features/nutrition/domain/models/food_model.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/user/models/user_model.dart';

import 'test_helpers.dart';

final UserModel samplePlayer = fakeUser(gymId: 'g1');

final sampleReport = AICoachReport.fromJson(const {
  'formScore': 78,
  'totalReps': 10,
  'correctReps': 8,
  'exerciseName': 'Squat',
  'coachFeedback': 'Keep your chest up.',
  'issues': <Object?>[],
  'goodPoints': <Object?>[],
});

final sampleExercise = ExerciseModel.fromJson(const {
  'Name': 'Squat',
  'TargetMuscleGroup': 'Legs',
  'ExerciseType': 'Strength',
});

const sampleMachine = GymMachine(
  id: 'm1',
  typeId: 'leg_press',
  name: 'Leg Press 2',
  code: 'LP-02',
  qrToken: 'token',
  exercises: ['Leg Press'],
);

final sampleVendor = MealVendor.fromMap('v1', const {'name': 'Green Kitchen', 'isActive': true});

final sampleProduct = VendorProduct.fromMap('p1', const {
  'vendorId': 'v1',
  'name': 'Chicken bowl',
  'kind': 'meal',
  'price': 4.5,
  'calories': 600,
});

final sampleFood = FoodModel.fromMap('f1', const {
  'name': 'Rice',
  'calories': 130,
  'protein': 2.7,
  'carbs': 28,
  'fat': 0.3,
});

final sampleTemplate = DietTemplateModel.fromJson(const {
  'id': 't1',
  'title': 'Lean bulk',
  'goal': 'bulk',
  'bodyType': 'mesomorph',
  'totalCalories': 2600,
  'numberOfMeals': 0,
});

final sampleRoutine = RoutineModel.fromJson(const {
  'id': 'r1',
  'category': 'Push',
  'routineName': 'Push day',
  'exercises': [
    {'name': 'Bench Press', 'sets': 3, 'reps': '8-12'},
  ],
});
