// The exercise picker end to end, on the real exercise catalog
// (assets/data/all_exercises.json): the scenarios of the "remaining tasks"
// plan, item 02. Each test states a rule a player relies on and checks it on
// a whole generated plan, not on one helper.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/gym/models/muscle_group_model.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/services/plan_explainer.dart'
    show routineMinutes;
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

late Map<String, List<ExerciseModel>> catalog;
late Map<String, ExerciseModel> byName;

const _days = {
  2: ['MON', 'THU'],
  3: ['SAT', 'MON', 'WED'],
  4: ['SAT', 'SUN', 'TUE', 'WED'],
  5: ['SAT', 'SUN', 'MON', 'WED', 'THU'],
};

List<RoutineModel> plan({
  required String level,
  required int days,
  String? split,
  TrainingProfile profile = TrainingProfile.none,
  int minutes = 0,
}) {
  final r = WorkoutPlanEngine.generate(
    experienceLevel: level,
    daysPerWeek: days,
    splitType: split ?? WorkoutPlanEngine.splitOptions(days).first,
    trainingDays: _days[days]!,
    exerciseCatalog: catalog,
    startDate: DateTime(2026, 11, 14),
    profile: profile,
    sessionMinutes: minutes,
  );
  return r.routines.values.toList();
}

Iterable<RoutineExercise> all(List<RoutineModel> p) =>
    p.expand((r) => r.exercises);

void main() {
  setUpAll(() {
    final raw = jsonDecode(
      File('assets/data/all_exercises.json').readAsStringSync(),
    ) as List<dynamic>;
    final groups = [
      for (final g in raw) MuscleGroupModel.fromJson(g as Map<String, dynamic>),
    ];
    catalog = {for (final g in groups) g.muscleGroup: g.exercises};
    byName = {
      for (final g in groups)
        for (final e in g.exercises) e.name: e,
    };
  });

  test('a beginner on 3 days at a full gym gets 3 workouts, no exercise '
      'twice in a workout, nothing above their level', () {
    final p = plan(level: 'beginner', days: 3);
    expect(p, hasLength(3));
    for (final r in p) {
      expect(r.exercises.length, greaterThanOrEqualTo(4), reason: r.routineName);
      final names = r.exercises.map((e) => e.name).toList();
      expect(names.toSet().length, names.length, reason: r.routineName);
      for (final e in r.exercises) {
        final level = byName[e.name]?.experienceLevel.toLowerCase() ?? '';
        expect(level, isNot('advanced'), reason: e.name);
      }
    }
  });

  test('2 days are organised differently from 4 and 5, not the same plan '
      'squeezed', () {
    final two = plan(level: 'intermediate', days: 2);
    final four = plan(level: 'intermediate', days: 4);
    final five = plan(level: 'intermediate', days: 5);
    expect(two, hasLength(2));
    expect(four, hasLength(4));
    expect(five, hasLength(5));
    // Fewer days: each workout covers more muscles.
    int muscles(RoutineModel r) =>
        r.exercises.map((e) => e.muscleGroup ?? '').toSet().length;
    double avg(List<RoutineModel> p) =>
        p.map(muscles).reduce((a, b) => a + b) / p.length;
    expect(avg(two), greaterThan(avg(five)));
  });

  test('an advanced lifter on 4 days: four workouts, no exercise twice in a '
      'workout', () {
    final p = plan(level: 'advanced', days: 4);
    expect(p, hasLength(4));
    for (final r in p) {
      final names = r.exercises.map((e) => e.name).toList();
      expect(names.toSet().length, names.length, reason: r.routineName);
    }
  });

  test('home with dumbbells only: no barbell, machine, cable or Smith', () {
    final home = TrainingProfile.none.withTraining(
      place: 'home',
      homeEquipment: const {'dumbbells'},
      preferred: const {},
      lowRecovery: false,
    );
    final p = plan(level: 'intermediate', days: 3, profile: home);
    expect(all(p), isNotEmpty);
    for (final e in all(p)) {
      final eq = byName[e.name]?.equipmentRequired.toLowerCase() ?? '';
      expect(eq, isNot(anyOf('barbell', 'machine', 'cable', 'smith machine')),
          reason: e.name);
    }
  });

  test('an exercise the player dislikes never comes back', () {
    final first = plan(level: 'intermediate', days: 3);
    final disliked = all(first).first.name;
    final p = plan(
      level: 'intermediate',
      days: 3,
      profile: TrainingProfile.none.withTraining(
        place: 'gym',
        homeEquipment: const {},
        preferred: const {},
        lowRecovery: false,
        extraExcluded: {disliked.toLowerCase()},
      ),
    );
    expect(all(p).map((e) => e.name), isNot(contains(disliked)));
  });

  test('a shoulder restriction keeps its movements out of the whole plan',
      () {
    // Without it, the plan does press overhead — so the test means something.
    expect(
      all(plan(level: 'intermediate', days: 4))
          .map((e) => WorkoutPlanEngine.movementPatternOf(e.name)),
      contains('overhead_press'),
    );
    const shoulder = TrainingProfile(avoidPatterns: {'overhead_press'});
    final p = plan(level: 'intermediate', days: 4, profile: shoulder);
    for (final e in all(p)) {
      expect(WorkoutPlanEngine.movementPatternOf(e.name),
          isNot('overhead_press'), reason: e.name);
    }
  });

  test('a short session stays near its time', () {
    final p = plan(level: 'intermediate', days: 3, minutes: 45);
    for (final r in p) {
      // A little over is allowed for the main lifts; never double.
      expect(routineMinutes(r), lessThanOrEqualTo(60), reason: r.routineName);
    }
  });
}

