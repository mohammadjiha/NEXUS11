import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/progression_engine.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

/// Back on a movement an injury kept out (healed in the last two weeks):
/// the start is lighter than before, there is no step up, and the first set
/// can confirm or lighten that start — never push back to the old weight.
void main() {
  final healedKnee = TrainingProfile.none.withInjury(
    cautionMuscles: const {},
    rehabNames: const [],
    returnPatterns: const {'squat'},
    returnTokens: const {},
  );

  double? start(TrainingProfile p, {String name = 'Barbell Back Squat'}) =>
      WorkoutPlanEngine.conditionWeight(
        name: name,
        muscle: 'Legs',
        equipment: 'Barbell',
        lastWeight: 100,
        lastReps: 10,
        reps: '8-12',
        profile: p,
      );

  test('the start after an injury is lighter than before, not the last '
      'work weight (T06)', () {
    expect(start(healedKnee), 70);
    // Another movement is not touched.
    expect(start(healedKnee, name: 'Barbell Bench Press'), isNull);
    // No injury: the usual progression decides (no condition).
    expect(start(TrainingProfile.none), isNull);
  });

  SetAdvice firstSet(int reps, int rir) => adviseNextSet(
    kg: 70,
    reps: reps,
    rir: rir,
    repsTarget: '8-12',
    targetRir: 2,
    step: 2.5,
    firstSet: true,
    calibrating: true,
    // The session caps the injury return at today's start.
    capKg: 70,
  );

  test('the first set back confirms or lightens the start, never raises it',
      () {
    final easy = firstSet(12, 5);
    expect(easy.kind, isNot(SetAdviceKind.increase));
    expect(easy.weightKg ?? 70, lessThanOrEqualTo(70));
    final hard = firstSet(6, 0);
    expect(hard.kind, SetAdviceKind.decrease);
    expect(hard.weightKg, lessThan(70));
  });
}
