import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coaching/services/chat_actions.dart';
import 'package:nexus/src/features/gym/models/exercise_model.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/services/workout_plan_engine.dart';

ExerciseModel ex(
  String name, {
  String muscle = 'Chest',
  String level = 'Beginner',
}) => ExerciseModel(
  name: name,
  targetMuscleGroup: muscle,
  exerciseType: 'Strength',
  equipmentRequired: 'Machine',
  mechanics: 'Compound',
  forceType: 'Push',
  experienceLevel: level,
  secondaryMuscles: 'None',
  videoLink: 'None',
  warnings: 'None',
  steps: const [],
);

void main() {
  group('the action line', () {
    test('is taken off the reply and read', () {
      final (text, action) = splitChatAction(
        'جرّب الصدر بالجهاز 💪\n<<ACTION:{"type":"exercise","name":"Machine Chest Press"}>>',
      );
      expect(text, 'جرّب الصدر بالجهاز 💪');
      expect(action, isA<OpenExercise>());
      expect((action! as OpenExercise).name, 'Machine Chest Press');
    });

    test('swap with and without the replacement, and a new plan', () {
      final (_, a) = splitChatAction(
        'تمام <<ACTION:{"type":"swap","from":"Leg Press","to":"Hack Squat"}>>',
      );
      final swap = a! as SwapExercise;
      expect(swap.from, 'Leg Press');
      expect(swap.to, 'Hack Squat');
      final (_, b) = splitChatAction(
        '<<ACTION:{"type":"swap","from":"Leg Press"}>>',
      );
      expect((b! as SwapExercise).to, isNull);
      final (_, c) = splitChatAction('<< ACTION: {"type":"new_plan"} >>');
      expect(c, isA<NewPlan>());
    });

    test('a broken or unknown line is dropped from the text and ignored', () {
      for (final reply in [
        'هلا <<ACTION:{"type":"exercise"}>>',
        'هلا <<ACTION:{"type":"delete_account"}>>',
        'هلا <<ACTION:{not json}>>',
      ]) {
        final (text, action) = splitChatAction(reply);
        expect(text, 'هلا', reason: reply);
        expect(action, isNull, reason: reply);
      }
      final (text, action) = splitChatAction('بس كلام');
      expect(text, 'بس كلام');
      expect(action, isNull);
    });
  });

  group('library names', () {
    final library = [
      ex('Barbell Bench Press - Medium Grip Video Exercise Guide'),
      ex('Barbell Bench Press - Medium Grip With Chains Video Exercise Guide'),
      ex('Leg Press Video Exercise Guide', muscle: 'Quads'),
    ];

    test('match without the scraped suffix, case or punctuation', () {
      expect(
        libraryExercise(library, 'leg press')?.name,
        'Leg Press Video Exercise Guide',
      );
      expect(
        libraryExercise(library, 'Barbell Bench Press – Medium Grip')?.name,
        'Barbell Bench Press - Medium Grip Video Exercise Guide',
      );
    });

    test('a shorter name finds the shortest library name it starts', () {
      expect(
        libraryExercise(library, 'Barbell Bench Press')?.name,
        'Barbell Bench Press - Medium Grip Video Exercise Guide',
      );
    });

    test('nothing for a made-up name or a fragment', () {
      expect(libraryExercise(library, 'Quantum Fly'), isNull);
      expect(libraryExercise(library, 'Leg'), isNull);
      expect(libraryExercise(library, 'Press'), isNull);
    });
  });

  group('the system-prompt block', () {
    final plan = [
      RoutineModel(
        id: 'r1',
        category: 'Push',
        routineName: 'Push A',
        description: '',
        exercises: [
          RoutineExercise(
            name: 'Leg Press Video Exercise Guide',
            sets: 3,
            reps: '10-12',
          ),
        ],
      ),
    ];

    test('own plan: swap and new plan, with the plan names cleaned', () {
      final b = chatActionsBlock(plan: plan, canEdit: true, coachPlan: false);
      expect(b, contains(chatActionsStart));
      expect(b.trimRight(), endsWith(chatActionsEnd));
      expect(b, contains('"type":"swap"'));
      expect(b, contains('"type":"new_plan"'));
      expect(b, contains('- Push A: Leg Press\n'));
      expect(b, isNot(contains('Video Exercise Guide')));
    });

    test("coach's plan: no swap, no new plan", () {
      final b = chatActionsBlock(
        plan: const [],
        canEdit: false,
        coachPlan: true,
      );
      expect(b, contains('"type":"exercise"'));
      expect(b, isNot(contains('"type":"swap"')));
      expect(b, isNot(contains('"type":"new_plan"')));
      expect(b, contains('ask their coach'));
    });

    test('no plan yet: a new plan, no swap', () {
      final b = chatActionsBlock(
        plan: const [],
        canEdit: false,
        coachPlan: false,
      );
      expect(b, contains('"type":"new_plan"'));
      expect(b, isNot(contains('"type":"swap"')));
    });
  });

  group('the player may change their plan from the chat', () {
    test('only their own plan, set up and not locked', () {
      expect(canEditPlanFromChat(null, true), isTrue);
      expect(canEditPlanFromChat(null, false), isFalse);
    });
  });

  group('replaceExercise takes the player\'s pick when it is fair', () {
    final catalog = {
      'Chest': [
        ex('Machine Chest Press'),
        ex('Cable Fly'),
        ex('Dumbbell Fly'),
        ex('Incline Machine Press'),
        ex('Weighted Dip', level: 'Advanced'),
      ],
    };
    final routine = RoutineModel(
      id: 'r1',
      category: 'Chest',
      routineName: 'Chest',
      description: '',
      exercises: [
        RoutineExercise(
          name: 'Machine Chest Press',
          sets: 3,
          reps: '8-10',
          muscleGroup: 'Chest',
        ),
        RoutineExercise(
          name: 'Cable Fly',
          sets: 3,
          reps: '12',
          muscleGroup: 'Chest',
        ),
      ],
    );

    RoutineModel? swap(String? prefer) => WorkoutPlanEngine.replaceExercise(
      routine: routine,
      exerciseName: 'Cable Fly',
      catalog: catalog,
      experienceLevel: 'beginner',
      prefer: prefer,
    );

    test('the pick, when eligible, over the engine\'s own', () {
      expect(swap(null)!.exercises[1].name, isNot('Incline Machine Press'));
      expect(swap('Incline Machine Press')!.exercises[1].name,
          'Incline Machine Press');
    });

    test('not one above their level', () {
      expect(swap('Weighted Dip')!.exercises[1].name, isNot('Weighted Dip'));
    });

    test('not one already in the routine', () {
      final r = WorkoutPlanEngine.replaceExercise(
        routine: routine,
        exerciseName: 'Cable Fly',
        catalog: catalog,
        experienceLevel: 'beginner',
        prefer: 'Machine Chest Press',
      );
      expect(r!.exercises[1].name, isNot('Machine Chest Press'));
      expect(r.exercises[1].name, isNot('Cable Fly'));
    });
  });
}
