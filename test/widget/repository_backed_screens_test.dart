// Widget tests for big screens whose data now comes through repositories.
// Each one runs on a FakeFirebaseFirestore: the repository is handed the
// fake (through firestoreProvider, a repository provider, or the
// repository's replaceable instance), seeded, and the screen is checked for
// what a person would see.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_templates_screen.dart';
import 'package:nexus/src/features/device_lock/data/device_lock_repository.dart';
import 'package:nexus/src/features/device_lock/device_requests_screen.dart';
import 'package:nexus/src/features/payment/commission_history_screen.dart';
import 'package:nexus/src/features/payment/data/commission_repository.dart';
import 'package:nexus/src/features/progress_report/progress_report_data.dart';
import 'package:nexus/src/features/progress_report/progress_report_screen.dart';
import 'package:nexus/src/features/support/data/support_repository.dart';
import 'package:nexus/src/features/support/support_chat.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

import 'helpers/test_helpers.dart';

/// Lets the fake's streams emit and the screen rebuild, without waiting for
/// spinners that never settle.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  // ── Progress report ───────────────────────────────────────────────────────

  group('ProgressReportScreen', () {
    Future<void> pumpReport(WidgetTester tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(
        const ProgressReportScreen(),
        user: fakeUser(),
        extraOverrides: [firestoreProvider.overrideWithValue(db)],
      ));
      await _settle(tester);
    }

    testWidgets('an empty month says no sessions were logged', (tester) async {
      await pumpReport(tester);

      expect(find.text('Progress report'), findsOneWidget);
      expect(find.text('No sessions logged this month.'), findsOneWidget);
    });

    testWidgets('logged sessions show up as this month\'s training',
        (tester) async {
      final today = DateTime.now();
      final history =
          db.collection('users').doc('test_uid').collection('workoutHistory');
      for (var i = 0; i < 3; i++) {
        await history.add({
          'timestampIso':
              DateTime(today.year, today.month, 1, 8 + i).toIso8601String(),
          'completedSets': 10,
          'totalSets': 12,
          'durationMinutes': 45,
          'exercisesLog': [
            {
              'name': 'Squat',
              'sets': [
                {'kg': 100, 'reps': 5},
              ],
            },
          ],
        });
      }

      await pumpReport(tester);

      expect(find.text('No sessions logged this month.'), findsNothing);
      expect(find.text('sessions'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
    });

    test('the report itself counts the month and the month before', () async {
      final now = DateTime.now();
      final month = monthKey(now);
      final prev = DateTime(now.year, now.month - 1, 10);
      final history =
          db.collection('users').doc('p1').collection('workoutHistory');
      await history.add({'timestampIso': DateTime(now.year, now.month).toIso8601String()});
      await history.add({'timestampIso': prev.toIso8601String()});

      final container =
          ProviderContainer(overrides: [firestoreProvider.overrideWithValue(db)]);
      addTearDown(container.dispose);
      final report = await container.read(progressReportProvider(('p1', month)).future);

      expect(report.sessions, 1);
      expect(report.prevSessions, 1);
    });
  });

  // ── Support chat ──────────────────────────────────────────────────────────

  group('SupportThread', () {
    testWidgets('shows the user, admin and system messages', (tester) async {
      final repo = SupportRepository(db);
      final id = await repo.createTicket(
        {'uid': 'test_uid', 'status': 'open'},
        {'sender': 'user', 'text': 'My plan is empty', 'createdAt': Timestamp(1, 0)},
      );
      await repo.addMessage(id,
          {'sender': 'admin', 'text': 'Fixed it', 'createdAt': Timestamp(2, 0)},
          {'unreadForUser': true});
      await repo.addMessage(id,
          {'sender': 'system', 'text': 'Chat closed', 'createdAt': Timestamp(3, 0)},
          {'status': 'closed'});

      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(
        Scaffold(body: SupportThread(ticketId: id, mine: 'user')),
        extraOverrides: [firestoreProvider.overrideWithValue(db)],
      ));
      await _settle(tester);

      expect(find.text('My plan is empty'), findsOneWidget);
      expect(find.text('Fixed it'), findsOneWidget);
      expect(find.text('Chat closed'), findsOneWidget);
    });
  });

  // ── Device change requests ────────────────────────────────────────────────

  group('DeviceRequestsScreen', () {
    Future<void> pumpRequests(WidgetTester tester, {String? gymId}) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(
        DeviceRequestsScreen(gymId: gymId),
        extraOverrides: [
          deviceLockRepositoryProvider.overrideWithValue(
            DeviceLockRepository(db: db, auth: MockFirebaseAuth()),
          ),
        ],
      ));
      await _settle(tester);
    }

    testWidgets('no requests shows the empty state', (tester) async {
      await pumpRequests(tester);

      expect(find.text('Phone change requests'), findsOneWidget);
      expect(find.text('No requests right now.'), findsOneWidget);
    });

    testWidgets('lists only the gym\'s waiting players', (tester) async {
      final users = db.collection('users');
      await users.doc('a').set({
        'firstName': 'Sara',
        'lastName': 'Ali',
        'gymId': 'g1',
        'deviceChangeRequested': true,
      });
      await users.doc('b').set({
        'firstName': 'Omar',
        'gymId': 'g2',
        'deviceChangeRequested': true,
      });

      await pumpRequests(tester, gymId: 'g1');

      expect(find.text('No requests right now.'), findsNothing);
      expect(find.textContaining('Sara Ali'), findsOneWidget);
      expect(find.textContaining('Omar'), findsNothing);
      expect(find.text('Approve'), findsOneWidget);
    });
  });

  // ── Coach templates ───────────────────────────────────────────────────────

  group('CoachTemplatesScreen', () {
    Future<void> pumpTemplates(WidgetTester tester) async {
      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(
        const CoachTemplatesScreen(),
        authUser: MockUser(uid: 'test_uid'),
        user: fakeUser(role: 'coach', gymId: 'g1'),
        extraOverrides: [firestoreProvider.overrideWithValue(db)],
      ));
      await _settle(tester);
    }

    testWidgets('a coach with no templates sees how to make one',
        (tester) async {
      await pumpTemplates(tester);

      expect(find.text('My templates'), findsOneWidget);
      expect(find.text("You don't have any saved templates yet"), findsOneWidget);
    });

    testWidgets('own and gym-shared templates are listed, others are not',
        (tester) async {
      final t = db.collection('coachWorkoutTemplates');
      await t.doc('own').set({
        'name': 'Push Pull Legs',
        'gymId': 'g1',
        'coachId': 'test_uid',
        'createdAt': Timestamp(1, 0),
      });
      await t.doc('staff').set({
        'name': 'Club Strength Block',
        'gymId': 'hq',
        'coachId': 'staff',
        'visibleToGyms': ['g1'],
        'createdAt': Timestamp(2, 0),
      });
      await t.doc('other').set({
        'name': 'Someone Else',
        'gymId': 'g1',
        'coachId': 'another_coach',
        'createdAt': Timestamp(3, 0),
      });

      await pumpTemplates(tester);

      expect(find.text("You don't have any saved templates yet"), findsNothing);
      expect(find.textContaining('Push Pull Legs'), findsOneWidget);
      expect(find.textContaining('Club Strength Block'), findsOneWidget);
      expect(find.textContaining('Someone Else'), findsNothing);
    });
  });

  // ── Commission invoices ───────────────────────────────────────────────────

  group('CommissionHistoryScreen', () {
    late CommissionRepository previous;

    setUp(() => previous = CommissionRepository.instance);
    tearDown(() => CommissionRepository.instance = previous);

    testWidgets('lists the signed-in owner\'s invoices', (tester) async {
      CommissionRepository.instance = CommissionRepository(
        db: db,
        auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'o1')),
      );
      await db
          .collection('users')
          .doc('o1')
          .collection('commissionInvoices')
          .doc('i1')
          .set({
        'invoiceNumber': 'INV-0042',
        'playerName': 'Lina Haddad',
        'createdAt': Timestamp.fromDate(DateTime(2026, 3)),
        'commissionJod': 2.1,
      });

      setPhoneViewport(tester);
      await tester.pumpWidget(await makeTestApp(const CommissionHistoryScreen()));
      await _settle(tester);

      expect(find.text('Invoices'), findsOneWidget);
      expect(find.textContaining('Lina Haddad'), findsWidgets);
    });
  });
}
