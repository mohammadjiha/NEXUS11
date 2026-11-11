// Q11 of the "remaining tasks" plan: changing days, goal or equipment
// rebuilds the plan without touching what was lifted, and the change is
// recorded as a new plan version.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/gym/models/muscle_group_model.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

void main() {
  late Map<String, List<ExerciseModel>> catalog;
  setUpAll(() {
    final raw = jsonDecode(
      File('assets/data/all_exercises.json').readAsStringSync(),
    ) as List<dynamic>;
    catalog = {
      for (final g in raw)
        MuscleGroupModel.fromJson(g as Map<String, dynamic>).muscleGroup:
            MuscleGroupModel.fromJson(g).exercises,
    };
  });

  Iterable<RoutineExercise> plan(int days, TrainingProfile p) =>
      WorkoutPlanEngine.generate(
        experienceLevel: 'intermediate',
        daysPerWeek: days,
        splitType: WorkoutPlanEngine.splitOptions(days).first,
        trainingDays: const ['SAT', 'SUN', 'TUE', 'WED', 'THU'].sublist(0, days),
        exerciseCatalog: catalog,
        startDate: DateTime(2026, 11, 14),
        profile: p,
      ).routines.values.expand((r) => r.exercises);

  test('3 days → 4 days: the weights still come from what was lifted, not '
      'from a fresh estimate (Q11)', () {
    // Lifted before: every exercise of the 3-day plan, at a weight no body
    // estimate would give.
    final first = plan(3, TrainingProfile.none).toList();
    final last = {
      for (final e in first) e.name: (weight: 47.5, reached: false, reps: 8),
    };
    final lifted = TrainingProfile(weight: 80, last: last);
    final again3 = plan(3, lifted);
    final as4 = plan(4, lifted);
    var compared = 0;
    for (final e in [...again3, ...as4]) {
      if (!last.containsKey(e.name) || e.weight <= 0) continue;
      expect(e.weight, 47.5, reason: e.name);
      compared++;
    }
    expect(compared, greaterThan(3));
    // And the 4-day plan does reuse some of them.
    expect(as4.where((e) => last.containsKey(e.name)), isNotEmpty);
  });

  test('a body weight change alone does not move a logged work weight', () {
    final first = plan(3, TrainingProfile.none).toList();
    final last = {
      for (final e in first) e.name: (weight: 47.5, reached: false, reps: 8),
    };
    final light = plan(3, TrainingProfile(weight: 70, last: last));
    final heavy = plan(3, TrainingProfile(weight: 95, last: last));
    final w70 = {for (final e in light) e.name: e.weight};
    for (final e in heavy) {
      if (last.containsKey(e.name) && w70.containsKey(e.name)) {
        expect(e.weight, w70[e.name], reason: e.name);
      }
    }
  });

  test('each plan change is a new version, kept with what changed', () {
    var s = SplitSetupData();
    expect(s.planVersion, 0);
    s = s.copyWith(planChanges: [
      {'v': 1, 'at': '2026-11-11T10:00:00.000', 'notes': ['4 days']},
      {'v': 2, 'at': '2026-11-12T10:00:00.000', 'notes': ['home']},
    ]);
    expect(s.planVersion, 2);
    final back = SplitSetupData.fromJson(
      jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
    );
    expect(back.planVersion, 2);
    expect(back.planChanges.first['notes'], ['4 days']);
    // An old document, before versions: version 0, nothing lost.
    final old = SplitSetupData.fromJson(
      jsonDecode(jsonEncode(SplitSetupData().toJson())) as Map<String, dynamic>,
    );
    expect(old.planChanges, isEmpty);
  });
}
