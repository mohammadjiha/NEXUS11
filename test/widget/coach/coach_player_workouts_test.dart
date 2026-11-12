// The coach's view of a player's training: the full workout log (every
// session, with how it felt and where it hurt) and the training-tab panels,
// on a gym where the player has logged a session from the coach's plan.

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/coach/presentation/widgets/coach_player_workouts_panel.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/workout_log_screen.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

import '../helpers/open_screen.dart';
import '../helpers/seeded_gym.dart';
import '../helpers/test_helpers.dart';

Future<void> _show(WidgetTester tester, Widget screen, FakeFirebaseFirestore db) async {
  setPhoneViewport(tester);
  final auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'test_uid'));
  await tester.pumpWidget(await makeTestApp(
    screen,
    authUser: auth.currentUser,
    user: fakeUser(role: 'coach', gymId: 'g1'),
    extraOverrides: [
      firestoreProvider.overrideWithValue(db),
      firebaseAuthProvider.overrideWithValue(auth),
    ],
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('the coach sees the player\'s full log, with feedback and pain',
      (tester) async {
    final db = await seededGym();
    await _show(tester, const WorkoutLogScreen(playerId: 'p1', playerName: 'Omar'), db);

    expect(find.text("Omar's workout log"), findsOneWidget);
    expect(find.text('Every logged workout'), findsOneWidget);
    expect(find.text('Pull day'), findsOneWidget);
    expect(find.textContaining('Felt hard'), findsOneWidget);
    expect(find.textContaining('Pain in'), findsOneWidget);

    // Opened: what the plan asked for and the set checks.
    await tester.tap(find.text('Pull day'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Plan: 3 × 10'), findsOneWidget);
    expect(find.text('RIR 2'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('the workout-log tab shows the latest sessions', (tester) async {
    final db = await seededGym();
    await _show(tester, TestPage(scroll: true, child: CoachPlayerRecentWorkouts(player: seededPlayer())), db);
    expect(find.text('Latest workouts'), findsOneWidget);
    expect(find.text('Pull day'), findsOneWidget);
    expect(find.text('Open the full workout log'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('the training tab says which plan the player follows', (tester) async {
    final db = await seededGym();
    await _show(tester, TestPage(scroll: true, child: CoachPlayerFollowedPlan(player: seededPlayer())), db);
    // Seeded player has no plan of their own and isn't on the coach's.
    expect(find.text('No plan yet'), findsOneWidget);

    await db.doc('users/p1/appData/plan_prefs').set({'source': 'coach', 'chosen': true});
    await db.doc('users/p1/appData/coach_plan').set({
      'coachId': 'test_uid',
      'days': {
        'MON': {
          'id': 'coach_mon',
          'category': 'push',
          'routineName': 'Coach push',
          'description': '',
          'exercises': [
            {'name': 'Bench Press', 'sets': 3, 'reps': '10', 'weight': 40.0},
          ],
        },
      },
    });
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Following your plan'), findsOneWidget);
    expect(find.text('Coach push'), findsOneWidget);
    await _close(tester);
  });
}
