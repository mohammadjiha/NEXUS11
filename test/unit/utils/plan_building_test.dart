import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/profile/data/body_data.dart';
import 'package:nexus/src/features/smart_workout/models/injury_catalog.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/providers/exercise_prefs_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/health_screen_provider.dart';
import 'package:nexus/src/features/smart_workout/services/backup_week.dart';
import 'package:nexus/src/features/smart_workout/services/exercise_alternatives.dart';
import 'package:nexus/src/features/smart_workout/services/intro_week.dart';
import 'package:nexus/src/features/smart_workout/services/plan_explainer.dart';
import 'package:nexus/src/features/smart_workout/services/readiness.dart';
import 'package:nexus/src/features/smart_workout/services/training_conditions.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

ExerciseModel ex(String name,
        {String muscle = 'Chest', String eq = 'Barbell', String level = 'Intermediate'}) =>
    ExerciseModel(
      name: name,
      targetMuscleGroup: muscle,
      exerciseType: 'Strength',
      equipmentRequired: eq,
      mechanics: 'Compound',
      forceType: 'Push',
      experienceLevel: level,
      secondaryMuscles: 'None',
      videoLink: 'None',
      warnings: 'None',
      steps: const [],
    );

void main() {
  setUp(() => L.code = 'ar');

  group('«ما بناسبني» alternatives', () {
    final bench = ex('Barbell Bench Press');
    final all = [
      bench,
      ex('Dumbbell Bench Press', eq: 'Dumbbell'),
      ex('Machine Chest Press', eq: 'Machine', level: 'Beginner'),
      ex('Cable Fly', eq: 'Cable', level: 'Beginner'),
      ex('Weighted Dip', eq: 'Bodyweight', level: 'Advanced'),
      ex('Barbell Squat', muscle: 'Quads'),
    ];

    test('only the same muscle, never the exercise itself', () {
      final r = alternativesFor(all, bench);
      expect(r.map((e) => e.name), isNot(contains('Barbell Bench Press')));
      expect(r.map((e) => e.name), isNot(contains('Barbell Squat')));
    });

    test('pain: never the same movement, steadier equipment first', () {
      final r = alternativesFor(all, bench, reason: NotForMe.pain);
      final pattern = WorkoutPlanEngine.movementPatternOf(bench.name);
      for (final e in r) {
        expect(WorkoutPlanEngine.movementPatternOf(e.name), isNot(pattern),
            reason: e.name);
      }
      expect(r.first.equipmentRequired, anyOf('Machine', 'Cable'));
    });

    test('hard: nothing harder comes first, machines before free weights', () {
      final r = alternativesFor(all, bench, reason: NotForMe.hard);
      expect(r.first.experienceLevel, 'Beginner');
      expect(r.last.name, 'Weighted Dip'); // the advanced one goes last
    });

    test('what the plan keeps away (an injury) stays away in a swap', () {
      final r = alternativesFor(all, bench, avoidPatterns: {'dip'});
      expect(r.map((e) => e.name), isNot(contains('Weighted Dip')));
      final r2 = alternativesFor(all, bench,
          excluded: {'dumbbell bench press'});
      expect(r2.map((e) => e.name), isNot(contains('Dumbbell Bench Press')));
    });

    test('every lasting reason is remembered, "just today" is not', () {
      expect(excludeReasonFor(NotForMe.today), isNull);
      expect(excludeReasonFor(NotForMe.hard), 'hard');
      expect(excludeReasonFor(NotForMe.dislike), 'dislike');
    });
  });

  group('intro week', () {
    final now = DateTime(2026, 10, 19);

    test('a player with no sessions is in it; it ends after a week of sessions', () {
      expect(introWeekOf(ownSessions: [], daysPerWeek: 4, now: now).active, isTrue);
      final three = [for (var i = 1; i <= 3; i++) now.subtract(Duration(days: i))];
      final w = introWeekOf(ownSessions: three, daysPerWeek: 4, now: now);
      expect(w.active, isTrue);
      expect(w.done, 3);
      expect(introWeekOf(ownSessions: [...three, now], daysPerWeek: 4, now: now).active,
          isFalse);
    });

    test('nobody stays "new" forever, and a coach plan has none', () {
      expect(
        introWeekOf(
          ownSessions: [now.subtract(const Duration(days: 12))],
          daysPerWeek: 4,
          now: now,
        ).active,
        isFalse,
      );
      expect(introWeekOf(ownSessions: [], daysPerWeek: 4, now: now, coachPlan: true).active,
          isFalse);
    });

    test('start weights are lighter, but never under the empty bar', () {
      expect(introStartWeight(40, 'Dumbbell', 2), 32);
      expect(introStartWeight(20, 'Barbell', 2.5), 20);
      expect(introStartWeight(60, 'Barbell', 2.5), 47.5);
    });

    test('the next weight comes from what was actually lifted', () {
      // 40 kg × 10 with 4 left is well within the 8-rep target with 2 left.
      final up = calibratedWeight(
          weight: 40, reps: 10, rir: 4, targetReps: 8, targetRir: 2, step: 2.5);
      expect(up, greaterThan(40));
      expect(up, lessThanOrEqualTo(52)); // capped at +30 %
      // 40 × 6 with nothing left, for a target of 10 reps: it comes down.
      final down = calibratedWeight(
          weight: 40, reps: 6, rir: 0, targetReps: 10, targetRir: 2, step: 2.5);
      expect(down, lessThan(40));
      expect(down, greaterThanOrEqualTo(32)); // floored at -20 %
      // An unsure answer counts as 2 left, not as 0 or 5.
      expect(
        calibratedWeight(weight: 40, reps: 8, rir: -1, targetReps: 8, targetRir: 2, step: 2.5),
        calibratedWeight(weight: 40, reps: 8, rir: 2, targetReps: 8, targetRir: 2, step: 2.5),
      );
    });
  });

  group('«أي حركة بتوجعك؟» and the health hold', () {
    HealthScreen hs({List<String> areas = const [], List<String> moves = const []}) =>
        HealthScreen(
          answers: const {
            'heart': false, 'symptoms': false, 'injury': true, 'meds': false, 'other': false,
          },
          at: DateTime(2026, 10, 2),
          clearedAt: null,
          clearedBy: '',
          injuryAreas: areas,
          painMovements: moves,
        );

    test('another injury with no movement still waits for the coach', () {
      final h = hs(areas: [kInjuryOtherArea]);
      expect(h.holds, isTrue);
      expect(h.lookWanted, isFalse);
    });

    test('another injury with a movement: the plan runs, the coach looks', () {
      final h = hs(areas: [kInjuryOtherArea], moves: ['overhead']);
      expect(h.holds, isFalse);
      expect(h.lookWanted, isTrue);
      expect(h.needsLook, isTrue);
      final plan = injuryPlanOf(h);
      expect(plan.patterns, contains('overhead_press'));
    });

    test('a medical "yes" still holds, whatever the movement', () {
      const h = HealthScreen(
        answers: {'heart': true, 'injury': true},
        at: null,
        clearedAt: null,
        clearedBy: '',
        injuryAreas: [kInjuryOtherArea],
        painMovements: ['press'],
      );
      expect(h.holds, isTrue);
      expect(h.lookWanted, isFalse);
    });

    test('a coach clearance after the answers ends the look', () {
      final h = HealthScreen(
        answers: const {'injury': true},
        at: DateTime(2026, 10, 2),
        clearedAt: DateTime(2026, 10, 3),
        clearedBy: 'Coach',
        injuryAreas: const [kInjuryOtherArea],
        painMovements: const ['pull'],
      );
      expect(h.lookWanted, isTrue);
      expect(h.needsLook, isFalse);
    });

    test('every movement maps to patterns the engine knows', () {
      for (final m in kPainMovements) {
        expect(m.patterns, isNotEmpty, reason: m.id);
      }
      // Pressing overhead is caught by its pattern.
      expect(
        kPainMovements.firstWhere((m) => m.id == 'overhead').patterns,
        contains(WorkoutPlanEngine.movementPatternOf('Barbell Overhead Press')),
      );
    });
  });

  group('«ليش هيك؟»', () {
    test('says what this plan does, from its own facts', () {
      final lines = planReasons(const PlanFacts(
        days: 4,
        split: 'ul',
        goal: 'muscle_gain',
        level: 'beginner',
        weeklyHits: {'Chest': 2, 'Back': 2, 'Legs': 2},
        sessionMinutes: 45,
        exercisesPerDay: 5,
        reps: '8-12',
        restSeconds: 90,
        injuries: ['خشونة الركبة'],
        introWeek: true,
      ));
      final all = lines.join('\n');
      expect(all, contains('4 أيام'));
      expect(all, contains('مرتين بالأسبوع'));
      expect(all, contains('45 دقيقة'));
      expect(all, contains('بناء عضل'));
      expect(all, contains('خشونة الركبة'));
      expect(all, contains('أسبوع تعرّف'));
      // Never the old fixed sentence.
      expect(all, isNot(contains('fat loss')));
    });

    test('a different goal says a different thing', () {
      final cut = planReasons(const PlanFacts(
          days: 3, split: 'fb', goal: 'fat_loss', level: 'beginner', reps: '12-15'));
      expect(cut.join(), contains('تنزيل دهون'));
      expect(cut.join(), isNot(contains('بناء عضل')));
    });

    test('"the app chooses" names the split it really builds', () {
      expect(resolvedSplit('ai_decide', 3), 'fb');
      expect(resolvedSplit('ai_decide', 4), 'ul');
      expect(resolvedSplit('ppl', 6), 'ppl');
    });

    test('a session lasts its sets and rests, not 3 min a set', () {
      final r = RoutineModel(
        id: 'gen_x',
        routineName: 'x',
        category: 'x',
        description: '',
        exercises: [
          RoutineExercise(name: 'a', sets: 3, reps: '10', weight: 0, restTime: 90),
          RoutineExercise(name: 'b', sets: 3, reps: '10', weight: 0, restTime: 61),
        ],
      );
      // 5 min warm-up + 3×130 s + 3×101 s + 2 min moving = 18.55 → 19
      expect(routineMinutes(r), 19);
    });
  });

  group('what a profile edit changes', () {
    test('nothing changed → nothing said', () {
      const a = PlanInputs(goal: 'gain', years: 1);
      expect(planChangeNotes(a, a), isEmpty);
    });

    test('each change is named', () {
      const before = PlanInputs(goal: 'gain', years: 1, injuries: {'knee'},
          injuryLabels: {'knee': 'الركبة'});
      const after = PlanInputs(place: 'home', goal: 'cut', goalLabel: 'تنشيف', years: 2,
          sleepShort: true, holds: true);
      final notes = planChangeNotes(before, after).join('\n');
      expect(notes, contains('بالبيت'));
      expect(notes, contains('تنشيف'));
      expect(notes, contains('مدة تمرينك'));
      expect(notes, contains('نومك قليل'));
      expect(notes, contains('طابت: الركبة'));
      expect(notes, contains('رح تستنى مدربك'));
    });
  });

  group('the draft: only what is serious waits for the coach', () {
    HealthScreen only(String q) => HealthScreen(
          answers: {q: true},
          at: DateTime(2026, 10, 2),
          clearedAt: null,
          clearedBy: '',
        );

    test('heart, chest pain or dizziness, another condition: a draft', () {
      for (final q in HealthScreen.draftQuestions) {
        expect(only(q).holds, isTrue, reason: q);
      }
    });

    test('regular medication: the plan runs, the coach looks', () {
      final h = only('meds');
      expect(h.holds, isFalse);
      expect(h.lookWanted, isTrue);
    });
  });

  group('«راجع بعد انقطاع»', () {
    final now = DateTime(2026, 10, 18);
    final last = DateTime(2026, 10, 9); // 9 days ago
    final sessions = [last, DateTime(2026, 10, 7), DateTime(2026, 10, 5)];

    test('a 9-day gap is no break on its own…', () {
      expect(comebackOf(sessions, now), isNull);
    });

    test('…but it is once they say they were away', () {
      final c = comebackOf(sessions, now, answeredFrom: last)!;
      expect(c.pending, isTrue);
      expect(c.gapDays, 9);
      expect(c.percent, 85);
    });

    test('"a bit tired": a notch lighter, a set fewer, one more in reserve', () {
      final c = comebackOf(sessions, now, answeredFrom: last, tired: true)!;
      expect(c.percent, 75);
      expect(c.setDrop, 1);
      expect(c.rirPlus, 1);
    });

    test('back already: the told break still counts for two weeks', () {
      final back = [DateTime(2026, 10, 16), ...sessions];
      final c = comebackOf(back, now, answeredFrom: last, tired: true)!;
      expect(c.pending, isFalse);
      expect(c.start, DateTime(2026, 10, 16));
      expect(c.tired, isTrue);
    });

    test('answers for an older break do not carry over', () {
      expect(comebackOf(sessions, now, answeredFrom: DateTime(2026, 9, 2)), isNull);
    });
  });

  group('«جاهز اليوم؟»', () {
    test('a normal day goes as planned', () {
      expect(const Readiness(sleep: 1, energy: 1, soreness: 1).verdict,
          ReadinessVerdict.go);
    });

    test('tired: lighter; worn out: lighter or rest', () {
      expect(const Readiness(sleep: 2, energy: 1, soreness: 1).verdict,
          ReadinessVerdict.lighter);
      expect(const Readiness(sleep: 2, energy: 2, soreness: 1).verdict,
          ReadinessVerdict.rest);
    });

    test('feeling ill: a head cold counts as one more point; below the neck rests',
        () {
      // Head cold only ("neck check"): a normal day becomes a lighter one.
      expect(const Readiness(sleep: 1, energy: 1, soreness: 1).verdict,
          ReadinessVerdict.go);
      expect(
          const Readiness(sleep: 1, energy: 1, soreness: 1, illness: 1)
              .verdict,
          ReadinessVerdict.lighter);
      // Fever, chest, aches: no training, whatever the other answers say.
      expect(
          const Readiness(sleep: 0, energy: 0, soreness: 0, illness: 2)
              .verdict,
          ReadinessVerdict.sick);
      // Warning signs (chest pain, fainting, shortness of breath): see a
      // doctor — never a lighter workout.
      expect(
          const Readiness(sleep: 0, energy: 0, soreness: 0, illness: 3)
              .verdict,
          ReadinessVerdict.medical);
      expect(const Readiness(sleep: 1, energy: 1, soreness: 1).toJson(),
          isNot(contains('illness')));
      expect(
          const Readiness(sleep: 1, energy: 1, soreness: 1, illness: 2)
              .toJson()['illness'],
          2);
    });

    test('the lighter session: a set fewer (not under 2), one more in reserve',
        () {
      final out = lighterSession([
        RoutineExercise(name: 'a', sets: 4, reps: '8', targetRir: 2),
        RoutineExercise(name: 'b', sets: 2, reps: '8', targetRir: 4),
        RoutineExercise(name: 'c', sets: 3, reps: '8'),
      ]);
      expect(out.map((e) => e.sets), [3, 2, 2]);
      expect(out.map((e) => e.targetRir), [3, 4, 3]);
    });

    test('the easier week: same sets, one more in reserve (not over 4)', () {
      final r = WorkoutPlanEngine.easierWeekRoutine(RoutineModel(
        id: 'x',
        routineName: 'x',
        category: 'x',
        description: '',
        exercises: [
          RoutineExercise(name: 'a', sets: 4, reps: '8', targetRir: 2),
          RoutineExercise(name: 'b', sets: 3, reps: '8', targetRir: 4),
        ],
      ));
      expect(r.exercises.map((e) => e.sets), [4, 3]);
      expect(r.exercises.map((e) => e.targetRir), [3, 4]);
    });

    test('pain in the shoulder takes out what loads it', () {
      final shoulder = kPainRegions.firstWhere((r) => r.id == 'shoulder');
      expect(loadsRegion('Barbell Overhead Press', shoulder), isTrue);
      expect(loadsRegion('Leg Extension', shoulder), isFalse);
    });
  });

  group('«الهدف والراحة»', () {
    test('"gain weight" is a surplus goal, not fat loss', () {
      expect(const TrainingProfile(goal: 'Gain weight').normalizedGoal,
          'muscle_gain');
      expect(const TrainingProfile(goal: 'زيادة وزن').normalizedGoal,
          'muscle_gain');
      expect(const TrainingProfile(goal: 'Lose weight').normalizedGoal,
          'fat_loss');
      expect(const TrainingProfile(goal: 'نزول وزن').normalizedGoal,
          'fat_loss');
      expect(canonicalBodyGoal('Gain weight'), 'build_muscle');
      expect(canonicalBodyGoal('زيادة الوزن'), 'build_muscle');
      expect(canonicalBodyGoal('Lose weight'), 'lose_fat');
    });

    test('rest follows the exercise: main lifts longest, isolation shortest',
        () {
      int r(String goal, {bool main = false, bool iso = false}) =>
          WorkoutPlanEngine.restSecondsFor('intermediate', goal,
              main: main, isolation: iso);
      expect(r('strength', main: true), 180);
      expect(r('strength'), 120);
      expect(r('strength', iso: true), 90);
      expect(r('muscle_gain', main: true), 120);
      expect(r('muscle_gain', iso: true), 75);
      expect(r('fat_loss', main: true), 90);
      expect(r('fat_loss', iso: true), 45);
      expect(
          WorkoutPlanEngine.restSecondsFor('beginner', 'strength', main: true),
          150);
      for (final g in ['strength', 'power', 'muscle_gain', 'fat_loss', '']) {
        expect(r(g, iso: true), lessThan(r(g)), reason: g);
      }
    });
  });

  group('«أجهزة وبدائل النادي»', () {
    final bench = ex('Barbell Bench Press');
    final all = [
      bench,
      ex('Dumbbell Bench Press', eq: 'Dumbbell'),
      ex('Machine Chest Press', eq: 'Machine'),
      ex('Cable Fly', eq: 'Cable'),
      ex('Push Up', eq: 'Bodyweight'),
      ex('Barbell Squat', muscle: 'Quads'),
    ];

    test('the plan leaves out what the gym said it lacks', () {
      final p = const TrainingProfile().withGym({'cable', 'bench'});
      expect(p.fitsPlace(all[3]), isFalse); // cable
      expect(p.fitsPlace(bench), isFalse); // needs a bench
      expect(p.fitsPlace(all[4]), isTrue); // bodyweight
      expect(p.fitsPlace(all[5]), isTrue);
      // Nothing said = everything is there.
      expect(const TrainingProfile().fitsPlace(all[3]), isTrue);
    });

    test("the gym coach's picks come first, under the same exclusions", () {
      final r = alternativesFor(all, bench,
          picks: ['Machine Chest Press', 'Push Up']);
      expect(r.take(2).map((e) => e.name), ['Machine Chest Press', 'Push Up']);
      final r2 = alternativesFor(all, bench,
          picks: ['Machine Chest Press'], excluded: {'machine chest press'});
      expect(r2.map((e) => e.name), isNot(contains('Machine Chest Press')));
    });

    test('a missing machine takes only the exercises done on it', () {
      final p = const TrainingProfile()
          .withGym({'m:leg_press', 'm:lat_pulldown', 'm:treadmill'});
      expect(p.fitsPlace(ex('Leg Press', eq: 'Machine')), isFalse);
      expect(p.fitsPlace(ex('Wide Grip Lat Pulldown', eq: 'Cable')), isTrue,
          reason: 'the cable version needs no pulldown machine');
      expect(p.fitsPlace(ex('Machine Lat Pulldown', eq: 'Machine')), isFalse);
      expect(p.fitsPlace(ex('Treadmill Run', eq: 'Other')), isFalse);
      expect(p.fitsPlace(ex('Leg Extension', eq: 'Machine')), isTrue);
      expect(p.fitsPlace(all[2]), isTrue); // chest press machine is there
    });

    test('a piece the gym added and turned off takes its exercises', () {
      final p = const TrainingProfile().withGym({'c:1', 'x:cable fly'});
      expect(p.fitsPlace(all[3]), isFalse);
      expect(p.fitsPlace(all[2]), isTrue);
    });

    test('a swap never offers what the gym lacks', () {
      final p = const TrainingProfile().withGym({'cable'});
      final r = alternativesFor(all, bench, picks: ['Cable Fly'], fits: p.fitsPlace);
      expect(r.map((e) => e.name), isNot(contains('Cable Fly')));
    });
  });

  group('«الجدول الاحتياطي»', () {
    RoutineExercise e(String n, String m, [int sets = 3]) =>
        RoutineExercise(name: n, sets: sets, reps: '8-12', restTime: 90, muscleGroup: m);
    RoutineModel r(String id, List<RoutineExercise> x) => RoutineModel(
        id: id, category: '', routineName: id, description: '', exercises: x);
    final push = r('push', [
      e('Bench Press', 'Chest', 4),
      e('Incline Dumbbell Press', 'Chest'),
      e('Overhead Press', 'Shoulders'),
      e('Lateral Raise', 'Shoulders'),
      e('Pushdown', 'Triceps'),
    ]);
    final pull = r('pull', [
      e('Barbell Row', 'Back', 4),
      e('Lat Pulldown', 'Back'),
      e('Curl', 'Biceps'),
    ]);
    final legs = r('legs', [
      e('Squat', 'Quads', 4),
      e('Romanian Deadlift', 'Hamstrings'),
      e('Leg Extension', 'Quads'),
      e('Calf Raise', 'Calves'),
    ]);
    final mon = DateTime(2026, 10, 19), thu = DateTime(2026, 10, 22);

    test('enough days: nothing to fold', () {
      expect(
        backupWeekOf(
            remaining: [push, pull], openDays: [mon, thu], days: 2, sessionMinutes: 60),
        isNull,
      );
    });

    test("three workouts in two days: the missed one's main lifts move in", () {
      final w = backupWeekOf(
          remaining: [push, pull, legs],
          openDays: [mon, thu],
          days: 2,
          sessionMinutes: 75)!;
      expect(w.sessions, hasLength(2));
      expect(w.days, [mon, thu]); // one session a day
      final all = [for (final s in w.sessions) ...s.exercises.map((x) => x.name)];
      expect(all, containsAll(['Squat', 'Romanian Deadlift']));
      expect(all.toSet().length, all.length); // nothing twice
      for (final s in w.sessions) {
        expect(routineMinutes(s), lessThanOrEqualTo(75 + kBackupOverMinutes));
        expect(s.id, startsWith('gen_'));
      }
      // A main lift goes in with the main lifts, not at the end.
      final s = w.sessions.firstWhere((s) => s.exercises.any((x) => x.name == 'Squat'));
      expect(s.exercises.indexWhere((x) => x.name == 'Squat'),
          lessThan(s.exercises.length - 1));
    });

    test('short sessions: what does not fit is listed, nothing runs over', () {
      final w = backupWeekOf(
          remaining: [push, pull, legs],
          openDays: [mon, thu],
          days: 2,
          sessionMinutes: 30)!;
      for (final s in w.sessions) {
        expect(routineMinutes(s),
            lessThanOrEqualTo(max(routineMinutes(push), 30 + kBackupOverMinutes)));
      }
      expect(w.left, isNotEmpty);
    });

    test('no muscle into a session next to another that trains it', () {
      final a = r('a', [e('Bench Press', 'Chest', 4), e('Squat', 'Quads', 4)]);
      final b = r('b', [e('Barbell Row', 'Back', 4)]);
      final c = r('c', [e('Dumbbell Press', 'Chest', 4)]);
      final w = backupWeekOf(
          remaining: [a, b, c],
          openDays: [mon, mon.add(const Duration(days: 1))],
          days: 2,
          sessionMinutes: 90)!;
      // Chest is on day 1, so it may not go to day 2.
      expect(w.sessions[1].exercises.map((x) => x.name), isNot(contains('Dumbbell Press')));
    });

    test('days are spread out', () {
      final open = [for (var i = 0; i < 5; i++) mon.add(Duration(days: i))];
      expect(spreadDays(open, 2), [open.first, open.last]);
      expect(spreadDays(open, 3), [open[0], open[2], open[4]]);
    });
  });
}
