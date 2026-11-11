// Q14 of the "remaining tasks" plan: the direct sets per muscle stay as
// logged; the helper muscles' sets are a separate estimate.
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/providers/weekly_volume_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/workout_history_provider.dart';

void main() {
  const catalog = {
    'Bench Press': (primary: 'Chest', secondary: 'Shoulders, Triceps'),
    'Shoulder Press': (primary: 'Shoulders', secondary: 'Triceps, Upper Back'),
    'Triceps Extension': (primary: 'Triceps', secondary: 'None'),
  };

  test('bench + shoulder press + triceps extension: helpers counted apart, '
      'once per set (Q14)', () {
    final done = {'Bench Press': 4, 'Shoulder Press': 3, 'Triceps Extension': 3};
    final ind = indirectSets(done, catalog);
    expect(ind['Shoulders'], 4); // helped on the bench
    expect(ind['Triceps'], 7); // bench 4 + press 3
    expect(ind['Back'], 3);
    expect(ind['Chest'], isNull); // the bench is chest's own, not "helped"
    // The direct sets are not touched by any of this.
    expect(done, {'Bench Press': 4, 'Shoulder Press': 3, 'Triceps Extension': 3});
  });

  test('a muscle listed twice, or as its own primary, counts once or not '
      'at all', () {
    expect(helperMusclesOf('Glutes, Hamstrings, Quads', 'Legs'), isEmpty);
    expect(helperMusclesOf('Lats, Upper Back, Biceps', 'Back'), {'Biceps'});
    expect(helperMusclesOf('None', 'Chest'), isEmpty);
  });

  test('no sets done → no estimate', () {
    expect(indirectSets({'Bench Press': 0}, catalog), isEmpty);
    expect(indirectSets({'Unknown': 5}, catalog), isEmpty);
  });

  test('3 bench sets: chest has 3 direct sets, triceps none — its 3 are an '
      'estimate kept apart (final review A08)', () {
    final week = DateTime(2026, 11, 7);
    final session = CompletedSession(
      date: 'x',
      dayName: 'x',
      routineName: 'Push',
      durationMinutes: 30,
      completedSets: 3,
      totalSets: 4,
      category: 'Push',
      timestampIso: DateTime(2026, 11, 9, 18).toIso8601String(),
      exercisesLog: [
        {
          'name': 'Bench Press',
          'sets': [
            for (var i = 0; i < 3; i++) {'kg': 60, 'reps': '10', 'skipped': false},
            {'kg': 60, 'reps': '', 'skipped': true},
          ],
        },
      ],
    );
    final muscleOf = {
      for (final e in catalog.entries) e.key: e.value.primary,
    };
    final direct = directSets([session], muscleOf, since: week);
    expect(direct.byMuscle, {'Chest': 3});
    expect(direct.byMuscle['Triceps'], isNull,
        reason: 'never confirmed direct triceps sets');
    final helped = indirectSets(direct.byExercise, catalog);
    expect(helped['Triceps'], 3);
    expect(helped['Shoulders'], 3);
    // One row per muscle: the direct number and the estimate stay two
    // fields; nothing adds them up.
    const row = MuscleVolume(muscle: 'Triceps', done: 0, planned: 9, indirect: 3);
    expect(row.done, 0);
    expect(row.indirect, 3);
  });

  test('a session before the week is not counted', () {
    final old = CompletedSession(
      date: 'x',
      dayName: 'x',
      routineName: 'Push',
      durationMinutes: 30,
      completedSets: 3,
      totalSets: 3,
      category: 'Push',
      timestampIso: DateTime(2026, 11, 2).toIso8601String(),
      exercisesLog: [
        {
          'name': 'Bench Press',
          'sets': [
            {'kg': 60, 'reps': '10', 'skipped': false},
          ],
        },
      ],
    );
    expect(
        directSets([old], {'Bench Press': 'Chest'}, since: DateTime(2026, 11, 7))
            .byMuscle,
        isEmpty);
  });
}
