import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/providers/health_screen_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/workout_history_provider.dart';
import 'package:nexus/src/features/smart_workout/services/progression_engine.dart';
import 'package:nexus/src/features/smart_workout/services/return_guide.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

/// Back on a movement an injury kept out, once the player says it healed
/// (return_guide.dart). Only an assessed return brings the movement back;
/// its start is an estimate or the specialist's, never a fixed rule; pain on
/// it since pauses the return; and the first set never pushes back to the
/// old weight.
void main() {
  TrainingProfile healedKnee([double factor = kReturnEstimate]) =>
      TrainingProfile.none.withInjury(
        cautionMuscles: const {},
        rehabNames: const [],
        returnPatterns: const {'squat'},
        returnTokens: const {},
        returnFactor: factor,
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

  /// A player whose knee injury healed [daysAgo] days ago, as the user
  /// document holds it.
  HealthScreen knee({
    String? assessed,
    Map<String, dynamic>? guide,
    int daysAgo = 3,
  }) {
    final at = DateTime.now().subtract(Duration(days: daysAgo));
    return HealthScreen.fromUserDoc({
      'healthScreen': {
        'answers': {'injury': false},
        'healed': {
          'injuries': ['knee'],
          'at': Timestamp.fromDate(at),
          'assessed': ?assessed,
        },
        'at': Timestamp.fromDate(at),
      },
      if (guide != null)
        'healthClearance': {
          'returnGuide': guide,
          'returnGuideBy': 'Coach Sami',
        },
    });
  }

  CompletedSession squatSession({bool pain = false, String? painCheck}) =>
      CompletedSession(
        date: 'x',
        dayName: 'x',
        routineName: 'Legs',
        durationMinutes: 40,
        completedSets: 2,
        totalSets: 2,
        category: 'Legs',
        timestampIso: DateTime.now()
            .subtract(const Duration(days: 1))
            .toIso8601String(),
        exercisesLog: [
          {
            'name': 'Barbell Back Squat',
            'painCheck': ?painCheck,
            'sets': [
              {'kg': 70, 'reps': '10', 'skipped': false},
              {'kg': 70, 'reps': '10', 'skipped': false, 'pain': ?(pain ? true : null)},
            ],
          },
        ],
      );

  group('which return applies', () {
    test('no injury: nothing changes', () {
      final r = injuryReturnFor(HealthScreen.empty, const []);
      expect(r.status, ReturnStatus.none);
      expect(start(TrainingProfile.none), isNull);
    });

    test('a recent injury nobody assessed: movements out, no load suggested',
        () {
      for (final a in [null, 'no', 'unsure']) {
        final r = injuryReturnFor(knee(assessed: a), const []);
        expect(r.status, ReturnStatus.needsAssessment, reason: '$a');
        expect(r.blocksLoad, isTrue);
      }
    });

    test('assessed, no instructions: an estimate, shown as one', () {
      final r = injuryReturnFor(knee(assessed: 'yes'), const []);
      expect(r.status, ReturnStatus.estimate);
      expect(r.isEstimate, isTrue);
      expect(r.startPercent, 70);
      expect(
        returnLine(r, areas: 'الركبة', until: DateTime(2026, 11, 20), ar: true),
        contains('تقدير مش قاعدة'),
      );
    });

    test('under the specialist\'s guidance (entered by the coach): their '
        'start, their ceiling, their ruled-out movements', () {
      final r = injuryReturnFor(
        knee(guide: {
          'ready': true,
          'startPct': 80,
          'maxPct': 60,
          'avoidMovements': ['overhead'],
          'note': 'no deep squats for a month',
        }),
        const [],
      );
      expect(r.status, ReturnStatus.guided);
      // Never above the ceiling, whatever the start says.
      expect(r.startFactor, 0.6);
      expect(r.avoid.patterns, contains('overhead_press'));
      expect(r.note, 'no deep squats for a month');
      // The plan follows it: 60 of the last 100, held.
      expect(start(healedKnee(r.startFactor)), 60);
    });

    test('the specialist said 100 %: no reduction at all (the estimate is '
        'not a rule)', () {
      final r = injuryReturnFor(
          knee(guide: {'ready': true, 'startPct': 100}), const []);
      expect(r.startFactor, 1.0);
      expect(start(healedKnee(r.startFactor)), 100);
    });

    test('the specialist said not yet: movements stay out, even if the '
        'player said it was cleared', () {
      final r = injuryReturnFor(
          knee(assessed: 'yes', guide: {'ready': false, 'note': 'scan first'}),
          const []);
      expect(r.status, ReturnStatus.needsAssessment);
      expect(r.blocksLoad, isTrue);
      expect(r.note, 'scan first');
    });

    test('ongoing pain: a set marked «وجع» on a returning movement pauses '
        'the return', () {
      final r = injuryReturnFor(
          knee(assessed: 'yes'), [squatSession(pain: true)]);
      expect(r.status, ReturnStatus.paused);
      expect(r.blocksLoad, isTrue);
    });

    test('ongoing pain: «في شوي» before the first set pauses it too', () {
      final r = injuryReturnFor(
          knee(assessed: 'yes'), [squatSession(painCheck: 'mild')]);
      expect(r.status, ReturnStatus.paused);
    });

    test('a pain-free session is not proof of recovery: it does not end or '
        'shorten the return', () {
      final r = injuryReturnFor(
          knee(assessed: 'yes'), [squatSession(painCheck: 'none')]);
      expect(r.status, ReturnStatus.estimate);
    });

    test('pain before the injury healed does not count against the return',
        () {
      final old = squatSession(pain: true);
      final before = CompletedSession(
        date: old.date,
        dayName: old.dayName,
        routineName: old.routineName,
        durationMinutes: old.durationMinutes,
        completedSets: old.completedSets,
        totalSets: old.totalSets,
        category: old.category,
        timestampIso: DateTime.now()
            .subtract(const Duration(days: 10))
            .toIso8601String(),
        exercisesLog: old.exercisesLog,
      );
      final r = injuryReturnFor(knee(assessed: 'yes'), [before]);
      expect(r.status, ReturnStatus.estimate);
    });

    test('after two weeks the return is over', () {
      final r = injuryReturnFor(knee(assessed: 'yes', daysAgo: 15), const []);
      expect(r.status, ReturnStatus.none);
    });
  });

  test('the start after an injury is lighter than before, not the last '
      'work weight (T06)', () {
    expect(start(healedKnee()), 70);
    // Another movement is not touched.
    expect(start(healedKnee(), name: 'Barbell Bench Press'), isNull);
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
