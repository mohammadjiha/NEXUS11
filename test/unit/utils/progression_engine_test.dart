import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/services/progression_engine.dart';

/// A session's log entry for one exercise, as the session screen saves it.
Map<String, dynamic> logOf(
  String name,
  List<int> reps, {
  double kg = 40,
  String target = '8-12',
  List<int?>? rir,
  Set<int> pain = const {},
  Set<int> formBreak = const {},
  Set<int> skipped = const {},
  List<int?>? rest,
  String? machineId,
  int plannedRest = 120,
}) => {
  'name': name,
  'targetReps': target,
  'targetSets': reps.length,
  'targetRir': 2,
  'targetWeight': kg,
  'plannedRestSec': plannedRest,
  'machineId': ?machineId,
  'sets': [
    for (var i = 0; i < reps.length; i++)
      {
        'setIndex': i + 1,
        'kg': kg,
        'reps': '${reps[i]}',
        'rir': rir == null ? null : rir[i],
        if (pain.contains(i)) 'pain': true,
        if (formBreak.contains(i)) 'formBreak': true,
        'restSec': rest == null ? null : rest[i],
        'skipped': skipped.contains(i),
      },
  ],
};

final day0 = DateTime(2026, 11, 2);

/// Appearances from logs, oldest first in [logs], three days apart.
List<ExerciseAppearance> hist(List<Map<String, dynamic>> logs) =>
    appearancesOf('Bench', [
      for (var i = 0; i < logs.length; i++)
        (at: day0.add(Duration(days: 3 * i)), log: [logs[i]]),
    ]);

ProgressionDecision decide(
  List<Map<String, dynamic>> logs, {
  String reps = '8-12',
  int targetRir = 2,
  String equipment = 'Barbell',
  bool isolation = false,
  String level = 'intermediate',
  DateTime? now,
}) {
  final h = hist(logs);
  return ProgressionEngine.decide(
    history: h,
    reps: reps,
    targetRir: targetRir,
    equipment: equipment,
    level: level,
    isolation: isolation,
    now: now ?? h.first.at.add(const Duration(days: 2)),
  );
}

void main() {
  group('the brief\'s bench press example (3 × 8-12 at 40 kg)', () {
    test('10/9/8 → same weight, one more rep', () {
      final d = decide([
        logOf('Bench', [10, 9, 8]),
      ]);
      expect(d.action, ProgressionAction.increaseReps);
      expect(d.weightKg, 40);
      expect(d.targetReps, 9);
    });

    test('11/10/9 then 12/11/10 → still the same weight', () {
      final d = decide([
        logOf('Bench', [10, 9, 8]),
        logOf('Bench', [11, 10, 9]),
        logOf('Bench', [12, 11, 10]),
      ]);
      expect(d.action, ProgressionAction.increaseReps);
      expect(d.weightKg, 40);
      expect(d.increases, isFalse);
    });

    test('12/12/12 with the target effort → 42.5 kg, reps back to 8', () {
      final d = decide([
        logOf('Bench', [12, 11, 10]),
        logOf('Bench', [12, 12, 12], rir: [3, 2, 2]),
      ]);
      expect(d.action, ProgressionAction.increaseWeight);
      expect(d.weightKg, 42.5);
      expect(d.targetReps, 8);
      expect(d.confidence, DecisionConfidence.high);
      expect(d.reasonAr, contains('42.5'));
    });

    test('12/12/12 ground out at 0 in reserve → hold, not an increase', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], rir: [0, 0, 0]),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.effortTooHigh));
    });

    test('12/12/12 once without RIR → confirm once more', () {
      final d = decide([
        logOf('Bench', [12, 12, 12]),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.topOnceNoRir));
    });

    test('12/12/12 twice without RIR → increase', () {
      final d = decide([
        logOf('Bench', [12, 12, 12]),
        logOf('Bench', [12, 12, 12]),
      ]);
      expect(d.action, ProgressionAction.increaseWeight);
      expect(d.reasons, contains(Why.topTwice));
    });
  });

  group('safety and data quality come before progress', () {
    test('pain on a set → no increase, an assessment', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], rir: [2, 2, 2], pain: {2}),
      ]);
      expect(d.action, ProgressionAction.requestAssessment);
      expect(d.weightKg, lessThanOrEqualTo(40));
      expect(d.countsAsProgress, isFalse);
    });

    test('reps complete but form slipped → no increase (scenario 12)', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], rir: [2, 2, 2], formBreak: {1}),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.formBreak));
      expect(d.countsAsProgress, isFalse);
    });

    test('top reps only on much longer rests → confirm on the usual rest', () {
      final d = decide([
        logOf(
          'Bench',
          [12, 12, 12],
          rir: [2, 2, 2],
          rest: [null, 300, 320],
          plannedRest: 90,
        ),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.longRests));
    });

    test('contradictory answers → no change, low confidence (scenario 17)', () {
      final d = decide([
        logOf('Bench', [6, 5, 4], rir: [4, 4, 4]),
      ]);
      expect(d.action, ProgressionAction.keepPlan);
      expect(d.confidence, DecisionConfidence.low);
    });

    test('a month away → no increase whatever the last session was', () {
      final h = [
        logOf('Bench', [12, 12, 12], rir: [2, 2, 2]),
      ];
      final d = decide(h, now: day0.add(const Duration(days: 35)));
      expect(d.increases, isFalse);
      expect(d.reasons, contains(Why.longGap));
    });

    test('impossible numbers are dropped, not trusted', () {
      final a = ExerciseAppearance.fromLog({
        'name': 'Bench',
        'targetReps': '8-12',
        'sets': [
          {'kg': '4000', 'reps': '10'},
          {'kg': 40, 'reps': '-3'},
          {'kg': '40', 'reps': '10', 'rir': 2},
        ],
      }, day0)!;
      expect(a.sets.length, 1);
      expect(a.workWeight, 40);
    });

    test('no history → keep the plan\'s estimate, low confidence', () {
      final d = ProgressionEngine.decide(
        history: const [],
        reps: '8-12',
        targetRir: 2,
        equipment: 'Barbell',
      );
      expect(d.action, ProgressionAction.keepPlan);
      expect(d.confidence, DecisionConfidence.low);
    });
  });

  group('falling short (scenario 14)', () {
    test('one session a little short → same weight', () {
      final d = decide([
        logOf('Bench', [9, 8, 7]),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.missedOnce));
    });

    test('two sessions short → about 10 % lighter on the bar\'s steps', () {
      final d = decide([
        logOf('Bench', [9, 7, 6], kg: 60),
        logOf('Bench', [8, 7, 6], kg: 60),
      ]);
      expect(d.action, ProgressionAction.decreaseWeight);
      expect(d.weightKg, 52.5);
      expect(d.reasons, contains(Why.missedTwice));
    });

    test('far short in one session → one step lighter at least', () {
      final d = decide([
        logOf('Bench', [5, 4, 3]),
      ]);
      expect(d.action, ProgressionAction.decreaseWeight);
      expect(d.weightKg, lessThan(40));
    });
  });

  group('the size of a step', () {
    test('lateral raise 5 kg: +2 kg is 40 % → reps first', () {
      final d = decide(
        [
          logOf('Bench', [15, 15, 15], kg: 5, target: '12-15', rir: [2, 2, 2]),
        ],
        reps: '12-15',
        equipment: 'Dumbbell',
        isolation: true,
      );
      expect(d.action, ProgressionAction.increaseReps);
      expect(d.weightKg, 5);
      expect(d.reasons, contains(Why.jumpTooBig));
    });

    test('lateral raise after the extra reps → the weight goes up', () {
      final d = decide(
        [
          logOf('Bench', [17, 17, 17], kg: 5, target: '12-15', rir: [2, 2, 2]),
        ],
        reps: '12-15',
        equipment: 'Dumbbell',
        isolation: true,
      );
      expect(d.action, ProgressionAction.increaseWeight);
      expect(d.weightKg, 7);
    });

    test('steps differ by equipment', () {
      expect(smallestStep('Barbell', 40), 2.5);
      expect(smallestStep('Barbell', 120), 5);
      expect(smallestStep('Barbell', 120, level: 'advanced'), 2.5);
      expect(smallestStep('Dumbbell', 20), 2);
      expect(smallestStep('Machine', 50), 5);
      expect(smallestStep('Cable', 10), 2.5);
      expect(smallestStep('Machine', 50, override: 2.5), 2.5);
    });

    test('bodyweight: more reps, then a harder version', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], kg: 0, rir: [2, 2, 2]),
      ], equipment: 'Bodyweight');
      expect(d.action, ProgressionAction.increaseReps);
      expect(d.targetReps, 14);
    });
  });

  group('machines and plateaus', () {
    test('another machine → previous session not comparable (scenario 18)', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], machineId: 'A'),
        logOf('Bench', [12, 12, 12], machineId: 'B'),
      ], equipment: 'Machine');
      expect(d.increases, isFalse);
      expect(d.reasons, contains(Why.machineChanged));
    });

    test('a month at the same numbers → plateau review, no added sets', () {
      final logs = [
        for (var i = 0; i < 8; i++) logOf('Bench', [10, 9, 8], kg: 60),
      ];
      final d = decide(logs);
      expect(d.action, ProgressionAction.requestAssessment);
      expect(d.reasons, contains(Why.plateau));
      expect(d.setsDelta, 0);
    });

    test('ups and downs that still trend up → not a plateau (scenario 20)', () {
      final logs = [
        logOf('Bench', [8, 8, 7], kg: 60),
        logOf('Bench', [9, 8, 7], kg: 60),
        logOf('Bench', [8, 7, 7], kg: 60),
        logOf('Bench', [10, 9, 8], kg: 60),
        logOf('Bench', [9, 9, 8], kg: 60),
        logOf('Bench', [11, 10, 9], kg: 60),
        logOf('Bench', [10, 10, 9], kg: 60),
        logOf('Bench', [12, 11, 10], kg: 60),
      ];
      expect(ProgressionEngine.detectPlateau(hist(logs)), isFalse);
    });

    test('a two-week break inside resets the comparison', () {
      final h = appearancesOf('Bench', [
        for (var i = 0; i < 6; i++)
          (
            at: day0.add(Duration(days: i < 3 ? 4 * i : 30 + 4 * i)),
            log: [
              logOf('Bench', [10, 9, 8], kg: 60),
            ],
          ),
      ]);
      expect(ProgressionEngine.detectPlateau(h), isFalse);
    });
  });

  group('inside the session', () {
    test('first set far too easy → one step up', () {
      final a = adviseNextSet(
        kg: 40,
        reps: 10,
        rir: 5,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: true,
      );
      expect(a.kind, SetAdviceKind.increase);
      expect(a.weightKg, 42.5);
    });

    test('a later easy set does not push the weight up', () {
      final a = adviseNextSet(
        kg: 40,
        reps: 10,
        rir: 5,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: false,
      );
      expect(a.kind, SetAdviceKind.none);
    });

    test('far short at failure → lighter for the next sets', () {
      final a = adviseNextSet(
        kg: 80,
        reps: 5,
        rir: 0,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: true,
      );
      expect(a.kind, SetAdviceKind.decrease);
      expect(a.weightKg, 75);
    });

    test('short but reps left → more rest, same weight', () {
      final a = adviseNextSet(
        kg: 80,
        reps: 7,
        rir: 2,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: false,
      );
      expect(a.kind, SetAdviceKind.moreRest);
    });

    test('pain → stop the exercise (scenario 6)', () {
      final a = adviseNextSet(
        kg: 40,
        reps: 10,
        rir: 2,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: true,
        pain: true,
      );
      expect(a.kind, SetAdviceKind.stop);
    });

    test('form slipped → a little lighter', () {
      final a = adviseNextSet(
        kg: 40,
        reps: 10,
        rir: 2,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: false,
        formBreak: true,
      );
      expect(a.kind, SetAdviceKind.decrease);
      expect(a.weightKg, 37.5);
    });

    test('on target → nothing to change', () {
      final a = adviseNextSet(
        kg: 40,
        reps: 10,
        rir: 2,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: true,
      );
      expect(a.kind, SetAdviceKind.none);
    });
  });

  group('the lighter week depends on the block, not the calendar', () {
    final start = DateTime(2026, 10, 5);
    final now = DateTime(2026, 11, 3); // week 5 of the block
    // Two sessions a week, reps creeping up: a beginner still progressing.
    List<({DateTime? at, List<dynamic>? log})> block({
      Set<int> painAt = const {},
      Set<int> formAt = const {},
    }) => [
      for (var i = 0; i < 8; i++)
        (
          at: start.add(Duration(days: 3 * i + (i ~/ 2))),
          log: [
            logOf('Bench', [8 + i ~/ 2, 8 + i ~/ 2, 8 + i ~/ 3],
                pain: painAt.contains(i) ? {0} : const {},
                formBreak: formAt.contains(i) ? {1} : const {}),
          ],
        ),
    ];
    LighterWeekReason? reason({
      bool beginner = true,
      List<({DateTime? at, List<dynamic>? log})>? sessions,
      bool sick = false,
      bool tired = false,
    }) => lighterWeekReason(
      beginner: beginner,
      sessions: sessions ?? block(),
      blockStart: start,
      now: now,
      sick: sick,
      tired: tired,
    );

    test('a progressing beginner with no signals → no full deload', () {
      expect(reason(), isNull);
    });

    test('intermediate and advanced keep the planned lighter week', () {
      expect(reason(beginner: false), LighterWeekReason.level);
    });

    test('a sick day, a tired check-in, pain or form slipping → full deload',
        () {
      expect(reason(sick: true), LighterWeekReason.sick);
      expect(reason(tired: true), LighterWeekReason.tired);
      expect(reason(sessions: block(painAt: {5})), LighterWeekReason.pain);
      expect(
          reason(sessions: block(formAt: {6})), LighterWeekReason.formBreak);
    });

    test('pain from before the block does not count', () {
      final before = [
        (
          at: start.subtract(const Duration(days: 10)),
          log: <dynamic>[logOf('Bench', [8, 8, 8], pain: {0})],
        ),
        ...block(),
      ];
      expect(reason(sessions: before), isNull);
    });

    test('a month of the same numbers in the block → full deload', () {
      final flat = [
        for (var i = 0; i < 8; i++)
          (
            at: start.add(Duration(days: 4 * i)),
            log: <dynamic>[logOf('Bench', [10, 10, 10])],
          ),
      ];
      expect(reason(sessions: flat), LighterWeekReason.plateau);
    });
  });
}
