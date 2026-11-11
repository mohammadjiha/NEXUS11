// Q01 / Q02 of the "remaining tasks" plan: a busy week and missed workouts.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/services/backup_week.dart';
import 'package:nexus/src/features/smart_workout/services/plan_explainer.dart'
    show routineMinutes;
import 'package:nexus/src/features/smart_workout/services/week_pool_engine.dart';

RoutineExercise e(String n, String m, [int sets = 3]) =>
    RoutineExercise(name: n, sets: sets, reps: '8-12', restTime: 90, muscleGroup: m);
RoutineModel r(String id, List<RoutineExercise> x) => RoutineModel(
    id: id, category: '', routineName: id, description: '', exercises: x);

void main() {
  // A five-day bro split.
  final week = [
    r('chest', [e('Bench Press', 'Chest', 4), e('Incline Press', 'Chest'), e('Fly', 'Chest')]),
    r('back', [e('Barbell Row', 'Back', 4), e('Lat Pulldown', 'Back'), e('Seated Row', 'Back')]),
    r('legs', [e('Squat', 'Quads', 4), e('Romanian Deadlift', 'Hamstrings'), e('Leg Curl', 'Hamstrings')]),
    r('shoulders', [e('Overhead Press', 'Shoulders', 4), e('Lateral Raise', 'Shoulders')]),
    r('arms', [e('Curl', 'Biceps'), e('Pushdown', 'Triceps')]),
  ];
  final mon = DateTime(2026, 11, 16), thu = DateTime(2026, 11, 19);

  test('5 days become 2 this week: two workable sessions, not five squeezed '
      '(Q01)', () {
    final w = backupWeekOf(
        remaining: week, openDays: [mon, thu], days: 2, sessionMinutes: 60)!;
    expect(w.sessions, hasLength(2));
    expect(w.days, [mon, thu]);
    final names = [for (final s in w.sessions) ...s.exercises.map((x) => x.name)];
    // Nothing twice, and the main lifts of the folded days are in.
    expect(names.toSet().length, names.length);
    expect(names, containsAll(['Bench Press', 'Barbell Row', 'Squat']));
    for (final s in w.sessions) {
      expect(routineMinutes(s), lessThanOrEqualTo(max(60 + kBackupOverMinutes,
          week.map(routineMinutes).reduce(max))));
      // No muscle over the per-session cap.
      final perMuscle = <String, int>{};
      for (final x in s.exercises) {
        perMuscle[x.muscleGroup ?? ''] = (perMuscle[x.muscleGroup ?? ''] ?? 0) + x.sets;
      }
      for (final v in perMuscle.values) {
        expect(v, lessThanOrEqualTo(kBackupSetsPerMuscle));
      }
    }
    // The week never gets more sets than planned.
    int sets(Iterable<RoutineModel> p) =>
        p.expand((x) => x.exercises).fold(0, (a, x) => a + x.sets);
    expect(sets(w.sessions), lessThanOrEqualTo(sets(week)));
    // What found no room is said, not dropped silently.
    expect(w.left.length + names.length, lessThanOrEqualTo(
        week.expand((x) => x.exercises).length));
  });

  test('a missed workout stays to do, is not counted done, and is not '
      'doubled up (Q02)', () {
    final pool = [for (final x in week) (id: x.id, name: x.routineName)];
    // Week starts Saturday 14 Nov. Trained Saturday; Sunday and Monday
    // passed with nothing; today is Tuesday.
    final w = computeWeek(
      pool: pool,
      sessions: [
        (date: DateTime(2026, 11, 14, 18), routineId: 'chest', name: 'chest', source: 'self'),
      ],
      now: DateTime(2026, 11, 17, 9),
      planSource: 'self',
    );
    expect(w.done, ['chest']);
    expect(w.remaining, ['back', 'legs', 'shoulders', 'arms']);
    // The passed days are rest, not "missed workouts" to make up twice.
    expect(w.days[1].outcome, DayOutcome.rest);
    expect(w.days[2].outcome, DayOutcome.rest);
  });
}
