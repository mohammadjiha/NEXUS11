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
      expect(d.reasons, contains(Why.hardestSet));
    });

    test('RIR 4 / 2 / 0 averages 2, but the last set was to failure → hold '
        '(T04)', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], rir: [4, 2, 0]),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.hardestSet));
      expect(d.increases, isFalse);
    });

    test('RIR 3 / 2 / 1 against a target of 2 → still an increase', () {
      final d = decide([
        logOf('Bench', [12, 12, 12], rir: [3, 2, 1]),
      ]);
      expect(d.action, ProgressionAction.increaseWeight);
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

    test('pain stays on record until a pain-free session (T05)', () {
      // Stopped for pain before any set: nothing lifted, the pain counts.
      final stopped = {
        ...logOf('Bench', [0, 0, 0], skipped: {0, 1, 2}),
        'painCheck': 'worse',
      };
      var d = decide([logOf('Bench', [12, 12, 12], rir: [2, 2, 2]), stopped]);
      expect(d.action, ProgressionAction.requestAssessment);
      expect(d.weightKg, 40);
      // Still a little pain when asked → still no increase.
      d = decide([
        logOf('Bench', [10, 10, 10], pain: {1}),
        {...logOf('Bench', [12, 12, 12], rir: [2, 2, 2]), 'painCheck': 'mild'},
      ]);
      expect(d.action, ProgressionAction.requestAssessment);
      // No pain when asked and a full session → progression resumes.
      d = decide([
        logOf('Bench', [10, 10, 10], pain: {1}),
        {...logOf('Bench', [12, 12, 12], rir: [2, 2, 2]), 'painCheck': 'none'},
      ]);
      expect(d.action, ProgressionAction.increaseWeight);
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

    test('two sessions a little short at 60 kg → about 5 %, 57.5 (T03)', () {
      final d = decide([
        logOf('Bench', [9, 7, 7], kg: 60),
        logOf('Bench', [8, 7, 7], kg: 60),
      ]);
      expect(d.action, ProgressionAction.decreaseWeight);
      expect(d.weightKg, 57.5);
      expect(d.reasons, contains(Why.missedTwice));
    });

    test('the cut is never more than about 10 %, always at least one step',
        () {
      // Far short in one session (best set 2+ under the range).
      double cut(double kg, String eq, {String level = 'intermediate'}) =>
          decide(
            [logOf('Bench', [5, 4, 3], kg: kg)],
            equipment: eq,
            level: level,
          ).weightKg;
      // 20 kg on a 5 kg stack: even one step is 25 % → same weight, fewer
      // reps for now.
      final light = decide(
        [logOf('Bench', [5, 4, 3], kg: 20)],
        equipment: 'Machine',
      );
      expect(light.action, ProgressionAction.decreaseReps);
      expect(light.weightKg, 20);
      expect(cut(20, 'Barbell'), 17.5); // 2.5 step = 12.5 %
      expect(cut(40, 'Barbell'), 37.5); // not 35 (12.5 %)
      expect(cut(60, 'Barbell'), 55);
      expect(cut(100, 'Barbell'), 90); // 5 kg steps at 100 kg+
      expect(cut(100, 'Barbell', level: 'advanced'), 90);
      // A smaller step where it exists.
      final d = ProgressionEngine.decide(
        history: hist([logOf('Bench', [5, 4, 3], kg: 20)]),
        reps: '8-12',
        targetRir: 2,
        equipment: 'Machine',
        step: 1,
        now: day0.add(const Duration(days: 2)),
      );
      expect(d.weightKg, 18);
    });

    test('short only because the rests were cut short → same weight', () {
      final d = decide([
        logOf('Bench', [9, 7, 7], kg: 60, rest: [null, 50, 45]),
        logOf('Bench', [8, 7, 7], kg: 60, rest: [null, 50, 45]),
      ]);
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.reasons, contains(Why.shortRests));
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

    test('lateral raise after the extra reps: 7 kg is still +40 % → hold, '
        'with options (T02)', () {
      final d = decide(
        [
          logOf('Bench', [17, 17, 17], kg: 5, target: '12-15', rir: [2, 2, 2]),
        ],
        reps: '12-15',
        equipment: 'Dumbbell',
        isolation: true,
      );
      expect(d.action, ProgressionAction.maintainWeight);
      expect(d.weightKg, 5);
      expect(d.reasons, contains(Why.noSmallStep));
      expect(d.reasonAr, contains('كيبل'));
    });

    test('only 5 and 7 kg in the gym: 12/12/12 then 14/14/14 never jumps',
        () {
      ProgressionDecision at(List<int> reps) => ProgressionEngine.decide(
        history: hist([
          logOf('Bench', reps, kg: 5, target: '10-12', rir: [2, 2, 2]),
        ]),
        reps: '10-12',
        targetRir: 2,
        equipment: 'Dumbbell',
        isolation: true,
        availableKg: const [5, 7],
        now: day0.add(const Duration(days: 2)),
      );
      expect(at([12, 12, 12]).action, ProgressionAction.increaseReps);
      expect(at([14, 14, 14]).action, ProgressionAction.maintainWeight);
      expect(at([14, 14, 14]).weightKg, 5);
    });

    test('a smaller real weight → that one, not the default step', () {
      final d = ProgressionEngine.decide(
        history: hist([
          logOf('Bench', [12, 12, 12], kg: 10, target: '10-12', rir: [2, 2, 2]),
        ]),
        reps: '10-12',
        targetRir: 2,
        equipment: 'Dumbbell',
        isolation: true,
        availableKg: const [10, 11, 12],
        now: day0.add(const Duration(days: 2)),
      );
      expect(d.action, ProgressionAction.increaseWeight);
      expect(d.weightKg, 11);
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

    test('intermediate / advanced, improving, nothing wrong → no full deload '
        '(T08)', () {
      // 8 sessions in the block, the reps creeping up at the same weight.
      expect(reason(beginner: false), isNull);
    });

    test('intermediate / advanced with too little in the block → the planned '
        'lighter week', () {
      expect(
        reason(beginner: false, sessions: block().sublist(0, 3)),
        LighterWeekReason.notEnoughData,
      );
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

  group('first-set calibration (T01, item 07)', () {
    SetAdvice first(double kg, int reps, int rir) => adviseNextSet(
      kg: kg,
      reps: reps,
      rir: rir,
      repsTarget: '8-12',
      targetRir: 2,
      step: 2.5,
      firstSet: true,
      calibrating: true,
    );

    test('same estimate, different first sets → different working weights',
        () {
      // Two players the plan started at 40 kg from the same body data.
      final strong = first(40, 12, 4);
      final weaker = first(40, 6, 0);
      expect(strong.kind, SetAdviceKind.increase);
      expect(weaker.kind, SetAdviceKind.decrease);
      expect(strong.weightKg, greaterThan(40));
      expect(weaker.weightKg, lessThan(40));
      expect(strong.ar, contains('ثقة منخفضة'));
    });

    test('a first set on target → nothing to change', () {
      expect(first(40, 8, 2).kind, SetAdviceKind.none);
    });

    test('never more than the intro week\'s bounds from one set', () {
      final a = first(40, 20, 5);
      expect(a.weightKg, lessThanOrEqualTo(40 * 1.3));
    });

    test('coming back: the first set calibrates, never above the weight '
        'before the break (T09)', () {
      // 80 kg before; the comeback starts at 68 kg.
      SetAdvice back(int reps, int rir) => adviseNextSet(
        kg: 67.5,
        reps: reps,
        rir: rir,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: true,
        calibrating: true,
        capKg: 80,
      );
      final good = back(12, 4);
      final poor = back(7, 0);
      expect(good.kind, SetAdviceKind.increase);
      expect(good.weightKg, lessThanOrEqualTo(80));
      expect(poor.kind, SetAdviceKind.decrease);
      expect(good.weightKg, isNot(poor.weightKg));
    });

    test('not calibrating → the usual one-step rule', () {
      final a = adviseNextSet(
        kg: 40,
        reps: 12,
        rir: 5,
        repsTarget: '8-12',
        targetRir: 2,
        step: 2.5,
        firstSet: true,
      );
      expect(a.weightKg, 42.5);
    });
  });
}
