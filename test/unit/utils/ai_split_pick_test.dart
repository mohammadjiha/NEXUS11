import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/smart_workout/services/gemini_workout_service.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

void main() {
  group('the splits the AI may pick from', () {
    test('every number of days has options that fit its days', () {
      for (var days = 1; days <= 7; days++) {
        final options = WorkoutPlanEngine.splitOptions(days);
        expect(options, isNotEmpty, reason: '$days days');
        for (final id in options) {
          expect(
            WorkoutPlanEngine.weekForSplit(days, id).length,
            days,
            reason: '$id on $days days',
          );
        }
      }
    });
  });

  group('the split prompt', () {
    final profile = TrainingProfile.none.withTraining(
      place: 'gym',
      homeEquipment: const {},
      preferred: const {},
      lowRecovery: true,
      goal: 'lose_fat',
    );

    String prompt() => GeminiWorkoutService.buildSplitPrompt(
      level: 'intermediate',
      days: 4,
      options: const ['ul', 'bro_split'],
      profile: profile,
      focusMuscles: const ['Chest'],
      sessionMinutes: 45,
      yearsTraining: 2,
      sleepBucket: 0,
      injuries: const ['Lower back'],
    );

    test(
      'does not start like the plan prompt (that one goes to our model)',
      () {
        expect(
          prompt().startsWith('You are an elite strength & conditioning coach'),
          isFalse,
        );
      },
    );

    test('carries the athlete and only the options it was given', () {
      final p = prompt();
      expect(p, contains('ATHLETE:'));
      expect(p, contains('Lower back'));
      expect(p, contains('Chest'));
      expect(p, contains('OPTIONS for 4 training days a week:'));
      expect(p, contains('\n- ul: '));
      expect(p, contains('\n- bro_split: '));
      expect(p, isNot(contains('\n- ppl: ')));
      expect(p, contains('{"split":"<one option id>"}'));
    });
  });

  group('reading the AI\'s split', () {
    const options = ['ul', 'bro_split'];

    test('one of the options, even inside other text', () {
      expect(GeminiWorkoutService.parseSplit('{"split":"ul"}', options), 'ul');
      expect(
        GeminiWorkoutService.parseSplit(
          '```json\n{"split": "bro_split"}\n```',
          options,
        ),
        'bro_split',
      );
    });

    test('nothing for an id it was not offered or a broken answer', () {
      for (final raw in [
        '{"split":"ppl"}',
        '{"split":"advanced"}',
        '{"plan":"ul"}',
        'ul',
        '{"split":',
        '',
      ]) {
        expect(
          GeminiWorkoutService.parseSplit(raw, options),
          isNull,
          reason: raw,
        );
      }
    });
  });

  group('the saved AI plan', () {
    test('reads back what was saved', () {
      final plan = AiWorkoutPlan(
        'sig-1',
        WorkoutPlanResult(
          days: [
            WorkoutDay(
              dayName: 'MON',
              date: '3',
              fullDate: '2026-11-02',
              title: 'Upper',
              categories: const ['Chest', 'Back'],
              assignedRoutineId: 'r1',
              assignedRoutineName: 'Upper A',
            ),
            WorkoutDay(
              dayName: 'TUE',
              date: '4',
              title: 'Rest',
              categories: const [],
              isRest: true,
            ),
          ],
          routines: {
            'r1': RoutineModel(
              id: 'r1',
              category: 'Upper',
              routineName: 'Upper A',
              description: '',
              exercises: [
                RoutineExercise(
                  name: 'Machine Chest Press',
                  sets: 3,
                  reps: '8-10',
                ),
              ],
            ),
          },
        ),
        split: 'ul',
      );
      final saved = plan.toFirestore()..remove('updatedAt');
      final back = AiWorkoutPlan.fromFirestore(saved)!;
      expect(back.signature, 'sig-1');
      expect(back.split, 'ul');
      expect(back.result.days.length, 2);
      expect(back.result.days.first.assignedRoutineId, 'r1');
      expect(back.result.days.first.categories, ['Chest', 'Back']);
      expect(back.result.days.last.isRest, isTrue);
      expect(
        back.result.routines['r1']!.exercises.single.name,
        'Machine Chest Press',
      );
    });

    test('nothing for a missing or broken document', () {
      expect(AiWorkoutPlan.fromFirestore(null), isNull);
      expect(AiWorkoutPlan.fromFirestore({'days': <dynamic>[]}), isNull);
      expect(
        AiWorkoutPlan.fromFirestore({'signature': 's', 'days': 'oops'}),
        isNull,
      );
    });
  });
}
