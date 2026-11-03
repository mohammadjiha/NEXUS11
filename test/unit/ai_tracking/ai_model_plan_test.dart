import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/ai_tracking/services/ai_model_plan.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

void main() {
  group('missingAsks', () {
    test('asks for everything a new player has not told the app', () {
      final asks = missingAsks(
        setup: SplitSetupData(),
        setupDone: false,
        profile: TrainingProfile.none,
        saved: const AiPlanAnswers(),
      );
      expect(asks, AiPlanAsk.values);
    });

    test('asks nothing when the app already knows it', () {
      final asks = missingAsks(
        setup: SplitSetupData(experienceLevel: 'beginner'),
        setupDone: true,
        profile: const TrainingProfile(
            goal: 'Build Muscle', gender: 'male', age: 24, weight: 80),
        saved: const AiPlanAnswers(),
      );
      expect(asks, isEmpty);
    });

    test('answers given on the page are not asked again', () {
      final asks = missingAsks(
        setup: SplitSetupData(),
        setupDone: false,
        profile: const TrainingProfile(gender: 'female'),
        saved: const AiPlanAnswers(
            level: 'advanced', days: 4, goal: 'strength', age: 30),
      );
      expect(asks, [AiPlanAsk.weight]);
    });
  });

  test('answers round-trip and merge', () {
    const a = AiPlanAnswers(level: 'beginner', days: 3, weight: 70);
    expect(AiPlanAnswers.fromJson(a.toJson()).toJson(), a.toJson());
    final m = a.merge(const AiPlanAnswers(days: 5, goal: 'fat_loss'));
    expect(m.level, 'beginner');
    expect(m.days, 5);
    expect(m.goal, 'fat_loss');
    expect(m.weight, 70);
  });

  test('aiDaysOf keeps the training days by weekday code', () {
    final routine = RoutineModel(
      id: 'r1',
      category: 'Push',
      routineName: 'Push',
      description: '',
      exercises: [],
    );
    final result = WorkoutPlanResult(
      days: [
        WorkoutDay(
          dayName: 'MON',
          date: '1',
          title: 'Push',
          categories: const ['Push'],
          assignedRoutineId: 'r1',
          assignedRoutineName: 'Push',
        ),
        WorkoutDay(
          dayName: 'TUE',
          date: '2',
          title: 'Rest Day',
          categories: const [],
          isRest: true,
        ),
      ],
      routines: {'r1': routine},
    );
    final days = aiDaysOf(result);
    expect(days.keys, ['MON']);
    expect(days['MON']!.routineName, 'Push');
  });
}
