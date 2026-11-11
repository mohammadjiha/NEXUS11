// Q14 of the "remaining tasks" plan: the direct sets per muscle stay as
// logged; the helper muscles' sets are a separate estimate.
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/providers/weekly_volume_provider.dart';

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
}
