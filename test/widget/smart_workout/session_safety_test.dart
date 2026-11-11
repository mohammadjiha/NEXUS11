// test/widget/smart_workout/session_safety_test.dart
//
// The workout screen's safety and data paths, driven as a player would:
//  • pain last time → asked before the first set; "worse" stops the
//    exercise with a referral, "a little" takes one step off every set;
//  • the warm-up card before a compound lift, skippable, not a work set;
//  • the sets already logged survive the app being closed (the draft) and
//    come back when the same routine is opened again.
//
// Everything runs on fakes: nothing reaches Firestore.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/active_session_screen.dart';
import 'package:nexus/src/features/smart_workout/providers/exercise_history_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/smart_workout/providers/workout_history_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_helpers.dart';

const _routineId = 'test_safety';

RoutineModel _routine() => RoutineModel(
      id: _routineId,
      category: 'Push',
      routineName: 'Push Day',
      description: '',
      exercises: [
        RoutineExercise(
          name: 'Bench Press',
          sets: 3,
          reps: '8-12',
          muscleGroup: 'Chest',
        ),
      ],
    );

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

/// One earlier Bench Press session at [kg], with pain on set 2 if [pain].
CompletedSession _lastSession(double kg, {required bool pain}) {
  final at = DateTime.now().subtract(const Duration(days: 3));
  return CompletedSession(
    date: 'x',
    dayName: 'x',
    routineName: 'Push Day',
    durationMinutes: 40,
    completedSets: 3,
    totalSets: 3,
    category: 'Push',
    routineId: _routineId,
    timestampIso: at.toIso8601String(),
    exercisesLog: [
      {
        'name': 'Bench Press',
        'targetReps': '8-12',
        'targetSets': 3,
        'targetRir': 2,
        'plannedRestSec': 120,
        'sets': [
          for (var i = 0; i < 3; i++)
            {
              'setIndex': i + 1,
              'kg': kg,
              'reps': '10',
              'rir': 2,
              if (pain && i == 1) 'pain': true,
              'skipped': false,
            },
        ],
      },
    ],
  );
}

class _History extends WorkoutHistoryNotifier {
  _History(this.sessions);
  final List<CompletedSession> sessions;
  @override
  List<CompletedSession> build() => sessions;
}

class _Records extends ExerciseHistoryNotifier {
  _Records(this.kg);
  final double kg;
  @override
  Future<Map<String, PersonalRecord>> build() async => {
        'Bench Press': PersonalRecord(
          weight: kg,
          dateIso: DateTime.now().toIso8601String(),
          lastWeight: kg,
          lastReps: 10,
        ),
      };
}

class _WhenSetupLoaded extends ConsumerWidget {
  const _WhenSetupLoaded(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(splitSetupDataProvider).hasValue ? child : const SizedBox();
}

Future<void> _open(
  WidgetTester tester, {
  List<CompletedSession> history = const [],
  double? lastKg,
  Map<String, Object>? prefs,
}) async {
  setPhoneViewport(tester);
  final List<Override> overrides = [
    splitSetupDataProvider.overrideWith(_AnsweredReadiness.new),
    workoutHistoryProvider.overrideWith(() => _History(history)),
    if (lastKg != null)
      exerciseHistoryProvider.overrideWith(() => _Records(lastKg)),
  ];
  final app = await makeTestApp(
    _WhenSetupLoaded(ActiveSessionScreen(routine: _routine())),
    extraOverrides: overrides,
  );
  // After makeTestApp, which starts every test with empty preferences.
  if (prefs != null) SharedPreferences.setMockInitialValues(prefs);
  await tester.pumpWidget(app);
  // Signed out here: the draft waits briefly for sign-in before looking.
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

/// The weights typed in the set rows, as shown.
List<String> _kgTexts(WidgetTester tester) => [
      for (final f in tester.widgetList<TextField>(find.byType(TextField)))
        f.controller?.text ?? '',
    ];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('pain last time', () {
    testWidgets('asks before the first set; "worse" stops the exercise and '
        'refers on', (tester) async {
      await _open(tester,
          history: [_lastSession(60, pain: true)], lastKg: 60);

      expect(find.text('Last time this exercise hurt. How is it now?'),
          findsOneWidget);
      await _tap(tester, find.text('Worse, or a new pain'));

      expect(find.textContaining('doctor or physiotherapist'), findsOneWidget);
      expect(find.text('Last time this exercise hurt. How is it now?'),
          findsNothing);
      expect(find.text('Log set 1 & rest'), findsNothing);

      await _close(tester);
    });

    testWidgets('"a little" takes one step off the sets and never adds',
        (tester) async {
      await _open(tester,
          history: [_lastSession(60, pain: true)], lastKg: 60);

      expect(_kgTexts(tester), contains('60'));
      await _tap(tester, find.text('A little, the familiar one'));

      expect(find.textContaining('One step lighter today'), findsOneWidget);
      expect(_kgTexts(tester), isNot(contains('60')));
      expect(_kgTexts(tester), contains('57.5'));

      await _close(tester);
    });
  });

  group('warm-up', () {
    testWidgets('shown before a compound lift, skippable, and the work sets '
        'stay three', (tester) async {
      await _open(tester,
          history: [_lastSession(80, pain: false)], lastKg: 80);

      expect(find.text('Warm-up first (not counted as sets)'), findsOneWidget);
      await _tap(tester, find.text('Skip'));
      expect(find.text('Warm-up first (not counted as sets)'), findsNothing);

      await _tap(tester, find.text('Log set 1 & rest'));
      expect(find.textContaining('Set 1 of 3 done'), findsOneWidget);

      await _close(tester);
    });
  });

  group('session draft', () {
    testWidgets('a logged set is kept on the device', (tester) async {
      await _open(tester);

      await _tap(tester, find.text('Log set 1 & rest'));
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('session_draft_v2|_|$_routineId');
      expect(raw, isNotNull);
      final draft = jsonDecode(raw!) as Map<String, dynamic>;
      expect(draft['routineId'], _routineId);
      final sets = (draft['sets'] as Map)['Bench Press'] as List;
      expect(sets.where((s) => (s as Map)['done'] == true), hasLength(1));

      await _close(tester);
    });

    testWidgets(
        'reopening the routine brings the logged sets back '
        '(a draft from the first version included)',
        (tester) async {
      final draft = <String, Object>{
        'active_session_draft_v1': jsonEncode({
          'routineId': _routineId,
          'savedAt': DateTime.now()
              .subtract(const Duration(minutes: 20))
              .toIso8601String(),
          'sets': {
            'Bench Press': [
              {'kg': '62.5', 'reps': '9', 'rir': 2, 'done': true,
                'skipped': false},
              {'kg': '62.5', 'reps': '9', 'done': false, 'skipped': false},
              {'kg': '62.5', 'reps': '9', 'done': false, 'skipped': false},
            ],
          },
        }),
      };
      await _open(tester, prefs: draft);

      expect(find.textContaining('Your 1 logged sets are back'),
          findsOneWidget);
      expect(find.text('Log set 2 & rest'), findsOneWidget);
      expect(_kgTexts(tester), contains('62.5'));

      await _close(tester);
    });
  
    String otherDraft({Duration ago = const Duration(minutes: 30)}) =>
        jsonEncode({
          'uid': '_',
          'routineId': 'other_pull',
          'routineName': 'Pull Day',
          'sessionId': 'sPULL',
          'startedAt': DateTime.now()
              .subtract(ago + const Duration(minutes: 15))
              .toIso8601String(),
          'savedAt': DateTime.now().subtract(ago).toIso8601String(),
          'sets': {
            'Lat Pulldown': [
              {'kg': '50', 'reps': '10', 'done': true, 'skipped': false},
              {'kg': '50', 'reps': '10', 'done': true, 'skipped': false},
            ],
          },
        });

    testWidgets(
        'A02 · another routine\'s unfinished session is offered, and kept '
        'when this one starts', (tester) async {
      await _open(tester,
          prefs: {'session_draft_v2|_|other_pull': otherDraft()});

      expect(find.text('You have an unfinished session'), findsOneWidget);
      expect(find.textContaining('«Pull Day»: 2 sets logged'), findsOneWidget);
      expect(find.text('Carry on / finish it'), findsOneWidget);
      expect(find.text('Throw it away'), findsOneWidget);
      await _tap(tester, find.text('Keep it, start this one'));

      // Log a set here: both sessions are now on the device, each its own.
      await _tap(tester, find.text('Log set 1 & rest'));
      final prefs = await SharedPreferences.getInstance();
      final pull = jsonDecode(prefs.getString('session_draft_v2|_|other_pull')!)
          as Map<String, dynamic>;
      expect(pull['sessionId'], 'sPULL');
      expect(((pull['sets'] as Map)['Lat Pulldown'] as List), hasLength(2));
      expect(prefs.getString('session_draft_v2|_|$_routineId'), isNotNull);

      await _close(tester);
    });

    testWidgets('A02 · throwing it away is the player\'s choice, not a default',
        (tester) async {
      await _open(tester,
          prefs: {'session_draft_v2|_|other_pull': otherDraft()});
      await _tap(tester, find.text('Throw it away'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('session_draft_v2|_|other_pull'), isNull);

      await _close(tester);
    });

    testWidgets(
        'this routine\'s draft from yesterday is asked about, not put back '
        'silently', (tester) async {
      final old = jsonDecode(otherDraft(ago: const Duration(hours: 20)))
          as Map<String, dynamic>
        ..['routineId'] = _routineId
        ..['routineName'] = 'Push Day'
        ..['sets'] = {
          'Bench Press': [
            {'kg': '62.5', 'reps': '9', 'done': true, 'skipped': false},
            {'kg': '62.5', 'reps': '9', 'done': false, 'skipped': false},
            {'kg': '62.5', 'reps': '9', 'done': false, 'skipped': false},
          ],
        };
      await _open(tester,
          prefs: {'session_draft_v2|_|$_routineId': jsonEncode(old)});

      expect(find.text('Unfinished session'), findsOneWidget);
      await _tap(tester, find.text('Carry it on'));
      expect(find.text('Log set 2 & rest'), findsOneWidget);
      expect(_kgTexts(tester), contains('62.5'));

      await _close(tester);
    });
  });
}
