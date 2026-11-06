// test/widget/smart_workout/active_session_screen_test.dart
//
// Widget tests for the workout screen itself (ActiveSessionScreen): what the
// player sees and taps during a session, not just the plan logic behind it.
//
// Covered
// ───────
//  • a live session opens on the first exercise with its sets
//  • logging a set starts the rest screen; "Start next set" closes it
//  • skipping a set from the rest screen moves on to the next set
//  • the exercise arrows move between exercises
//  • "Finish" asks first, and "Keep going" keeps the session open
//  • with no readiness answer today, the check is asked first
//  • view-only mode shows the banner and offers no logging
//  • the tour's practice mode logs one set and offers to continue
//
// The readiness check is skipped by seeding today's answer, and the history
// is empty, so nothing reaches Firestore.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/active_session_screen.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/workout_history_provider.dart';

import '../helpers/test_helpers.dart';

const _routineId = 'test_routine';

RoutineModel _routine() => RoutineModel(
      id: _routineId,
      category: 'Push',
      routineName: 'Push Day',
      description: '',
      exercises: [
        RoutineExercise(
          name: 'Bench Press',
          sets: 3,
          reps: '8',
          muscleGroup: 'Chest',
        ),
        RoutineExercise(
          name: 'Overhead Press',
          sets: 2,
          reps: '10',
          weight: 30,
          muscleGroup: 'Shoulders',
        ),
      ],
    );

/// Today's readiness is already answered for this routine, so the session
/// opens straight on the first exercise.
class _AnsweredReadiness extends SplitSetupDataNotifier {
  @override
  Future<SplitSetupData> build() async => SplitSetupData(
        planStartDate: DateTime.now(),
        lastReadiness: {
          'at': DateTime.now().toIso8601String(),
          'routine': _routineId,
        },
      );
}

class _EmptyHistory extends WorkoutHistoryNotifier {
  @override
  List<CompletedSession> build() => [];
}

/// Opens [child] once the plan setup (holding today's readiness answer) has
/// loaded, as it has in the app by the time a workout starts.
class _WhenSetupLoaded extends ConsumerWidget {
  const _WhenSetupLoaded(this.child);
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(splitSetupDataProvider).hasValue ? child : const SizedBox();
}

List<Override> get _overrides => [
      splitSetupDataProvider.overrideWith(_AnsweredReadiness.new),
      workoutHistoryProvider.overrideWith(_EmptyHistory.new),
    ];

Future<void> _open(
  WidgetTester tester, {
  bool isViewOnly = false,
  bool practice = false,
}) async {
  setPhoneViewport(tester);
  await tester.pumpWidget(await makeTestApp(
    _WhenSetupLoaded(
      ActiveSessionScreen(
        routine: _routine(),
        isViewOnly: isViewOnly,
        practice: practice,
      ),
    ),
    extraOverrides: _overrides,
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// The big orange action button under the focused set.
Finder _logButton(int set) => find.text('Log set $set & rest');

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// Unmounts the screen so its session and rest timers stop before the test
/// ends.
Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  group('ActiveSessionScreen — live session', () {
    testWidgets('opens on the first exercise with its sets', (tester) async {
      await _open(tester);

      expect(find.text('Bench Press'), findsWidgets);
      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(_logButton(1), findsOneWidget);
      // Three set rows, numbered 1..3.
      for (final n in ['1', '2', '3']) {
        expect(find.text(n), findsWidgets);
      }
      expect(find.textContaining('View-only'), findsNothing);

      await _close(tester);
    });

    testWidgets('logging a set opens the rest screen', (tester) async {
      await _open(tester);

      await _tap(tester, _logButton(1));

      expect(find.text('Start next set'), findsOneWidget);
      expect(find.text('Skip this set'), findsOneWidget);
      expect(find.textContaining('Set 1 of 3 done'), findsOneWidget);

      await _close(tester);
    });

    testWidgets('"Start next set" closes the rest and moves to set 2',
        (tester) async {
      await _open(tester);

      await _tap(tester, _logButton(1));
      await _tap(tester, find.text('Start next set'));

      expect(find.text('Start next set'), findsNothing);
      expect(_logButton(2), findsOneWidget);

      await _close(tester);
    });

    testWidgets('skipping a set from the rest screen moves on to set 2',
        (tester) async {
      await _open(tester);

      await _tap(tester, _logButton(1));
      await _tap(tester, find.text('Skip this set'));

      expect(find.text('Skip this set'), findsNothing);
      expect(_logButton(2), findsOneWidget);

      await _close(tester);
    });

    testWidgets('the arrows move between exercises', (tester) async {
      await _open(tester);

      await _tap(tester, find.bySemanticsLabel('Next exercise'));
      expect(find.text('Overhead Press'), findsWidgets);
      expect(find.textContaining('2 / 2'), findsOneWidget);

      await _tap(tester, find.bySemanticsLabel('Previous exercise'));
      expect(find.text('Bench Press'), findsWidgets);
      expect(find.textContaining('1 / 2'), findsOneWidget);

      await _close(tester);
    });

    testWidgets('"Finish" asks first, and "Keep going" keeps the session',
        (tester) async {
      await _open(tester);

      await _tap(tester, find.text('Finish').first);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Finish workout?'), findsOneWidget);

      await _tap(tester, find.text('Keep Going'));
      expect(find.byType(AlertDialog), findsNothing);
      expect(_logButton(1), findsOneWidget);

      await _close(tester);
    });
  });

  group('ActiveSessionScreen — readiness check', () {
    testWidgets('asks how the player feels when not answered today, '
        'and "Skip" starts the planned session', (tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(
        ActiveSessionScreen(routine: _routine()),
        extraOverrides: [
          workoutHistoryProvider.overrideWith(_EmptyHistory.new),
        ],
      ));
      // Let the sheet slide all the way in.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('How did you sleep?'), findsOneWidget);

      await _tap(tester, find.text('Skip — start as planned'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('How did you sleep?'), findsNothing);
      expect(_logButton(1), findsOneWidget);
      expect(find.textContaining('1 / 2'), findsOneWidget);

      await _close(tester);
    });
  });

  group('ActiveSessionScreen — other modes', () {
    testWidgets('view-only shows the banner and no logging', (tester) async {
      await _open(tester, isViewOnly: true);

      expect(find.textContaining('View-only'), findsOneWidget);
      expect(_logButton(1), findsNothing);

      await _close(tester);
    });

    testWidgets('practice mode logs one set and offers to continue the tour',
        (tester) async {
      await _open(tester, practice: true);

      expect(find.byKey(const ValueKey('practice-log')), findsOneWidget);
      await _tap(tester, find.text('Log the set'));

      expect(find.byKey(const ValueKey('practice-done')), findsOneWidget);
      expect(find.text('Continue the tour'), findsOneWidget);

      await _close(tester);
    });
  });
}
