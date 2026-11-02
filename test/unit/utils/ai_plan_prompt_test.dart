import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/smart_workout/services/gemini_workout_service.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

ExerciseModel ex(String name, String muscle,
        {bool compound = true, String equipment = 'Machine'}) =>
    ExerciseModel(
      name: '$name Video Exercise Guide',
      targetMuscleGroup: muscle,
      exerciseType: 'Strength',
      equipmentRequired: equipment,
      mechanics: compound ? 'Compound' : 'Isolation',
      forceType: 'Push',
      experienceLevel: 'Beginner',
      secondaryMuscles: 'None',
      videoLink: 'None',
      warnings: 'None',
      steps: const [],
    );

void main() {
  // 20 chest moves (best-ranked first, all compound but the last two) and
  // 30 leg moves split over quads and hamstrings, as safeCandidates gives
  // them: every gate passed, no limit.
  final safe = [
    for (var i = 0; i < 18; i++) (exercise: ex('Press $i', 'Chest'), muscle: 'Chest'),
    for (var i = 0; i < 2; i++)
      (exercise: ex('Fly $i', 'Chest', compound: false), muscle: 'Chest'),
    for (var i = 0; i < 20; i++) (exercise: ex('Squat $i', 'Quads'), muscle: 'Legs'),
    for (var i = 0; i < 10; i++)
      (exercise: ex('Curl $i', 'Hamstrings', compound: false), muscle: 'Legs'),
  ];
  final liked = TrainingProfile.none.withTraining(
    place: 'gym',
    homeEquipment: const {},
    preferred: {'press 17 video exercise guide'},
    lowRecovery: true,
  );

  group('AI plan shortlist', () {
    test('a few per target muscle, not twenty under one group', () {
      final s = GeminiWorkoutService.shortlist(safe);
      final names = [for (final c in s) c.exercise.name];
      expect(names.where((n) => n.startsWith('Press') || n.startsWith('Fly')),
          hasLength(8));
      expect(names.where((n) => n.startsWith('Squat')), hasLength(7));
      // Hamstrings keep their own five, they are not crowded out by quads.
      expect(names.where((n) => n.startsWith('Curl')), hasLength(5));
    });

    test('at least two isolation moves when the pool has them', () {
      final s = GeminiWorkoutService.shortlist(safe);
      expect(s.where((c) => c.exercise.name.startsWith('Fly')), hasLength(2));
    });

    test('a liked exercise is always offered, a focus muscle gets more', () {
      final s = GeminiWorkoutService.shortlist(safe,
          profile: liked, focusMuscles: ['Chest']);
      final names = [for (final c in s) c.exercise.name];
      expect(names, contains('Press 17 Video Exercise Guide'));
      expect(names.where((n) => n.startsWith('Press') || n.startsWith('Fly')),
          hasLength(11));
    });
  });

  group('AI plan prompt', () {
    final candidates = [
      ex('Press 0', 'Chest'),
      ex('Press 17', 'Chest'),
      ex('Fly 0', 'Chest', compound: false),
    ];

    test('every setup answer reaches the model', () {
      final p = GeminiWorkoutService.buildPrompt(
        level: 'intermediate',
        days: 3,
        splitType: 'ppl',
        candidates: candidates,
        profile: liked.withInjury(
          cautionMuscles: {'Legs'},
          rehabNames: const [],
          returnPatterns: const {},
          returnTokens: const {},
        ),
        sessionMinutes: 45,
        yearsTraining: 2,
        sleepBucket: 0,
        injuries: ['Knee pain'],
        focusMuscles: ['Chest'],
      );
      for (final line in [
        '- Training regularly for: 1-3 years',
        '- Usual sleep: under 6 h',
        '- Recovery is limited right now',
        '- Trains at the gym',
        '- Session length: 45 min',
        '- Injury: Knee pain',
        '- Go easy on (near the injury): Legs',
        '1. Press 17 — Chest, Compound, Machine ★',
        '- Use the ★ exercises on a day that trains their muscle.',
        '- For the muscles near the injury pick machine or cable exercises',
        '- Limited recovery: at most 3 sets per exercise.',
      ]) {
        expect(p, contains(line));
      }
      // The library suffix is noise to the model.
      expect(p, isNot(contains('Video Exercise Guide')));
    });

    test('unanswered questions and no likes leave their lines out', () {
      final p = GeminiWorkoutService.buildPrompt(
        level: 'beginner',
        days: 2,
        splitType: 'fb',
        candidates: candidates,
        profile: TrainingProfile.none,
      );
      expect(p, isNot(contains('Training regularly for')));
      expect(p, isNot(contains('Usual sleep')));
      expect(p, isNot(contains('Injury')));
      expect(p, isNot(contains('★ exercises')));
      // The setup's own split ids are named, not left to "best fits".
      expect(p, contains('- Use Full-Body sessions.'));
    });
  });

  group('AI plan repair', () {
    // 0-2 chest, 3-5 back, 6 dumbbell hamstrings, 7 leg curl machine,
    // 8 leg press, 9-10 abs.
    final candidates = [
      ex('Press 0', 'Chest'),
      ex('Press 1', 'Chest'),
      ex('Press 2', 'Chest'),
      ex('Row 0', 'Upper Back', equipment: 'Cable'),
      ex('Row 1', 'Upper Back', equipment: 'Cable'),
      ex('Row 2', 'Upper Back', equipment: 'Dumbbell'),
      ex('Stiff Leg Deadlift', 'Hamstrings', equipment: 'Dumbbell'),
      ex('Leg Curl', 'Hamstrings', compound: false),
      ex('Leg Press', 'Quads'),
      ex('Crunch 0', 'Abs', compound: false, equipment: 'Body Only'),
      ex('Crunch 1', 'Abs', compound: false, equipment: 'Body Only'),
    ];
    final muscleOf = {
      for (final c in candidates)
        c.name: switch (c.targetMuscleGroup) {
          'Upper Back' => 'Back',
          'Hamstrings' || 'Quads' => 'Legs',
          final m => m,
        },
    };
    final knee = TrainingProfile.none.withInjury(
      cautionMuscles: {'Legs'},
      rehabNames: const [],
      returnPatterns: const {},
      returnTokens: const {},
    );
    List<List<AiPick>> week(List<List<int>> numbers, {int sets = 4}) => [
          for (final d in numbers)
            [for (final n in d) (n: n, sets: sets, reps: '8-12')],
        ];

    test('near the injury a free weight becomes a machine, at most 3 sets', () {
      final days = week([
        [8, 6],
      ]);
      GeminiWorkoutService.repairDays(
        days,
        titles: ['Lower Body'],
        candidates: candidates,
        muscleOf: muscleOf,
        profile: knee,
      );
      // The stiff-leg deadlift's place goes to the hamstring machine.
      expect([for (final p in days.single) p.n], [8, 7]);
      expect(days.single.every((p) => p.sets == 3), isTrue);
    });

    test('a day over the cap loses a repeated muscle first', () {
      final days = week([
        [0, 3, 8, 1, 4],
      ]);
      GeminiWorkoutService.repairDays(
        days,
        titles: ['Full Body'],
        candidates: candidates,
        muscleOf: muscleOf,
        maxPerDay: 4,
      );
      expect([for (final p in days.single) p.n], [0, 3, 8, 1]);
    });

    test('a focus muscle missing from a full-body day is added', () {
      final days = week([
        [0, 3, 8, 1, 4],
      ]);
      GeminiWorkoutService.repairDays(
        days,
        titles: ['Full Body'],
        candidates: candidates,
        muscleOf: muscleOf,
        maxPerDay: 6,
        focusMuscles: ['Abs'],
      );
      expect([for (final p in days.single) p.n], [0, 3, 8, 1, 4, 9]);
    });

    test('a plan that keeps the rules is left alone', () {
      final days = week([
        [0, 3, 8, 7],
      ], sets: 3);
      final before = [for (final p in days.single) p];
      GeminiWorkoutService.repairDays(
        days,
        titles: ['Full Body'],
        candidates: candidates,
        muscleOf: muscleOf,
        profile: knee,
        maxPerDay: 5,
        focusMuscles: ['Chest'],
      );
      expect(days.single, before);
    });
  });
}
