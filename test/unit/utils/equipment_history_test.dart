import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/progression_engine.dart';

/// One exercise's log entry at [kg] on [machineId].
Map<String, dynamic> log(String name, double kg,
        {String? machineId, String? insteadOf}) =>
    {
      'name': name,
      'targetReps': '8-12',
      'targetRir': 2,
      'machineId': ?machineId,
      'insteadOf': ?insteadOf,
      'sets': [
        for (var i = 0; i < 3; i++)
          {'kg': kg, 'reps': '10', 'rir': 2, 'skipped': false},
      ],
    };

void main() {
  final d0 = DateTime(2026, 10, 2);
  // Bar bench at 60, then a machine chest press at 80 instead (the bench was
  // busy), then back to the bar.
  final sessions = [
    (at: d0, log: [log('Barbell Bench Press', 60)]),
    (
      at: d0.add(const Duration(days: 3)),
      log: [
        log('Machine Chest Press', 80,
            machineId: 'M1', insteadOf: 'Barbell Bench Press'),
      ],
    ),
  ];

  test('bar → machine → bar: each keeps its own record, no weight copied '
      'across (Q03)', () {
    final bench = appearancesOf('Barbell Bench Press', sessions);
    final machine = appearancesOf('Machine Chest Press', sessions);
    expect(bench, hasLength(1));
    expect(bench.single.workWeight, 60);
    expect(machine.single.workWeight, 80);
    final d = ProgressionEngine.decide(
      history: bench,
      reps: '8-12',
      targetRir: 2,
      equipment: 'Barbell',
      level: 'intermediate',
      now: d0.add(const Duration(days: 6)),
    );
    // Decided from the bar's 60, never from the machine's 80.
    expect(d.weightKg, lessThanOrEqualTo(62.5));
  });

  test('two machines of the same exercise are not compared as one test', () {
    final h = appearancesOf('Machine Chest Press', [
      (at: d0, log: [log('Machine Chest Press', 50, machineId: 'A')]),
      (
        at: d0.add(const Duration(days: 3)),
        log: [log('Machine Chest Press', 70, machineId: 'B')],
      ),
    ]);
    final d = ProgressionEngine.decide(
      history: h,
      reps: '8-12',
      targetRir: 2,
      equipment: 'Machine',
      level: 'intermediate',
      now: d0.add(const Duration(days: 6)),
    );
    expect(d.reasons, contains(Why.machineChanged));
  });
}
