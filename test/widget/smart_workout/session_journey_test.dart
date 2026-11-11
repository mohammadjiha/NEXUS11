// test/widget/smart_workout/session_journey_test.dart
//
// One session end to end on a fake Firestore: log the sets, finish, and
// check what was saved — one session document, the sets as logged, the
// draft gone — then open the same workout again and check that the next
// weights come from what was just lifted.
//
// This is the automated part of the "full journey" item: it crosses the
// session screen, the history and the next session's weights. It does not
// replace a run on a phone (sign-up, plan building, sync after offline).

import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/smart_workout/models/routine_model.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/active_session_screen.dart';
import 'package:nexus/src/features/smart_workout/providers/split_setup_provider.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_helpers.dart';

const _routineId = 'test_journey';
const _draftKey = 'session_draft_v2|p1|$_routineId';

RoutineModel _routine() => RoutineModel(
      id: _routineId,
      category: 'Push',
      routineName: 'Push Day',
      description: '',
      exercises: [
        RoutineExercise(
          name: 'Bench Press',
          sets: 2,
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

class _WhenSetupLoaded extends ConsumerWidget {
  const _WhenSetupLoaded(this.child);
  final Widget child;
  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(splitSetupDataProvider).hasValue ? child : const SizedBox();
}

Future<void> _pumpFor(WidgetTester tester, int ms) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await _pumpFor(tester, 400);
}

void main() {
  testWidgets('log, finish, saved once, and the next session starts from it',
      (tester) async {
    setPhoneViewport(tester);
    final db = FakeFirebaseFirestore();
    final user = MockUser(uid: 'p1', email: 'p1@x.com');

    Future<void> open() async {
      await tester.pumpWidget(await makeTestApp(
        _WhenSetupLoaded(ActiveSessionScreen(routine: _routine())),
        authUser: user,
        extraOverrides: [
          firestoreProvider.overrideWithValue(db),
          splitSetupDataProvider.overrideWith(_AnsweredReadiness.new),
        ],
      ));
      await _pumpFor(tester, 800);
    }

    await open();
    // Type 60 kg on the focused set, then log both sets.
    final kg = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '0');
    expect(kg, findsWidgets);
    await tester.enterText(kg.first, '60');
    await tester.pump();
    await _tap(tester, find.text('Log set 1 & rest'));
    await _tap(tester, find.text('Start next set'));
    final kg2 = find.byWidgetPredicate(
        (w) => w is TextField && w.controller?.text == '0');
    await tester.enterText(kg2.first, '60');
    await tester.pump();
    await _tap(tester, find.text('Log set 2 & rest'));

    // The draft holds both sets before finishing.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_draftKey), isNotNull);

    // Close the last rest, then finish from the set panel.
    if (find.text('Start next set').evaluate().isNotEmpty) {
      await _tap(tester, find.text('Start next set'));
    } else if (find.text('Show').evaluate().isNotEmpty) {
      await _tap(tester, find.text('Show'));
      await _tap(tester, find.text('Start next set'));
    }
    await _tap(tester, find.text('Finish workout'));
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      await _tap(tester, find.widgetWithText(TextButton, 'Finish'));
    }
    await _pumpFor(tester, 1500);

    final saved = await db.collection('users/p1/workoutHistory').get();
    expect(saved.docs, hasLength(1), reason: 'one session, never two');
    final s = saved.docs.single.data();
    expect(s['completedSets'], 2);
    final bench = (s['exercisesLog'] as List).single as Map;
    expect(bench['name'], 'Bench Press');
    final sets = bench['sets'] as List;
    expect(sets.map((x) => '${(x as Map)['kg']}'), everyElement('60'));
    expect(sets.every((x) => (x as Map)['skipped'] == false), isTrue);
    expect(prefs.getString(_draftKey), isNull,
        reason: 'the draft goes once the session is saved');

    // Close the completed screen and open the same workout again: the
    // weight starts from what was just lifted, not from zero.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await open();
    final texts = [
      for (final f in tester.widgetList<TextField>(find.byType(TextField)))
        f.controller?.text ?? '',
    ];
    expect(texts, contains('60'));

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets(
      'A02 · a restored session is finished once, under its own id, '
      'with its time away kept apart', (tester) async {
    setPhoneViewport(tester);
    final db = FakeFirebaseFirestore();
    final user = MockUser(uid: 'p1', email: 'p1@x.com');
    final started = DateTime.now().subtract(const Duration(minutes: 40));
    final saved = DateTime.now().subtract(const Duration(minutes: 20));

    final app = await makeTestApp(
      _WhenSetupLoaded(ActiveSessionScreen(routine: _routine())),
      authUser: user,
      extraOverrides: [
        firestoreProvider.overrideWithValue(db),
        splitSetupDataProvider.overrideWith(_AnsweredReadiness.new),
      ],
    );
    // After makeTestApp, which starts every test with empty preferences:
    // set 1 was logged 20 minutes ago, 10 minutes into the session, and the
    // app was closed.
    SharedPreferences.setMockInitialValues({
      _draftKey: jsonEncode({
        'uid': 'p1',
        'routineId': _routineId,
        'routineName': 'Push Day',
        'sessionId': 'sRESTORED',
        'startedAt': started.toIso8601String(),
        'savedAt': saved.toIso8601String(),
        'activeSec': 600,
        'sets': {
          'Bench Press': [
            {'kg': '60', 'reps': '10', 'rir': 2, 'done': true,
              'skipped': false},
            {'kg': '60', 'reps': '10', 'done': false, 'skipped': false},
          ],
        },
      }),
    });
    await tester.pumpWidget(app);
    await _pumpFor(tester, 800);

    expect(find.textContaining('Your 1 logged sets are back'), findsOneWidget);
    // Let the notice go before tapping under it.
    await _pumpFor(tester, 9000);
    await _tap(tester, find.text('Log set 2 & rest'));
    if (find.text('Start next set').evaluate().isNotEmpty) {
      await _tap(tester, find.text('Start next set'));
    } else if (find.text('Show').evaluate().isNotEmpty) {
      await _tap(tester, find.text('Show'));
      await _tap(tester, find.text('Start next set'));
    }
    // ignore: avoid_print
    print('BEFORE FINISH ${[for (final t in tester.widgetList<Text>(find.byType(Text))) t.data].where((x) => x != null).take(80).toList()}');
    await _tap(tester, find.text('Finish workout'));
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      await _tap(tester, find.widgetWithText(TextButton, 'Finish'));
    }
    await _pumpFor(tester, 1500);

    // ignore: avoid_print
    print('END ${[for (final t in tester.widgetList<Text>(find.byType(Text))) t.data].where((x) => x != null).take(80).toList()}');
    final docs = (await db.collection('users/p1/workoutHistory').get()).docs;
    expect(docs, hasLength(1), reason: 'one session, never two');
    expect(docs.single.id, 'sRESTORED',
        reason: 'saved under the id it was given when it started');
    final s = docs.single.data();
    expect(s['completedSets'], 2);
    expect(s['startedAtIso'], started.toIso8601String());
    // Its own 10 minutes carried on; the 20 minutes closed are time away.
    expect(s['activeSec'] as int, greaterThanOrEqualTo(600));
    expect(s['activeSec'] as int, lessThan(20 * 60));
    expect(s['pausedSec'] as int, closeTo(20 * 60, 5));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(_draftKey), isNull);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
