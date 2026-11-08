// The busiest screens, opened on a gym that has people in it: an owner, a
// coach, three players (one active, one about to expire, one expired), a
// kitchen with dishes and orders, posts and a support chat. An empty
// account only ever shows the empty state; this shows the lists, cards and
// badges a real gym sees, and checks they render without throwing.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/archived_players_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/gym_attendance_report_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/player_attendance_history_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/renewals_board_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_dashboard_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_monitoring_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_player_detail_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_player_nutrition_detail_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/members_management_screen.dart';
import 'package:nexus/src/features/community/presentation/screens/community_screen.dart';
import 'package:nexus/src/features/journey/journey_board_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/meal_market_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/my_meal_orders_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_dashboard_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_prep_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_profit_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_finance_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_dashboard_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_gym_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_support_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_user_screen.dart';
import 'package:nexus/src/features/support/data/support_repository.dart';
import 'package:nexus/src/features/user/models/user_model.dart';

import 'helpers/open_screen.dart';

Timestamp _daysFromNow(int days) =>
    Timestamp.fromDate(DateTime.now().add(Duration(days: days)));

String _dayKey(int daysAgo) {
  final d = DateTime.now().subtract(Duration(days: daysAgo));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Map<String, Object?> _player(String uid, String first, int subDaysLeft) => {
      'uid': uid,
      'firstName': first,
      'lastName': 'Haddad',
      'email': '$uid@nexus.app',
      'phone': '079123456${uid.codeUnitAt(1) % 10}',
      'role': 'player',
      'gymId': 'g1',
      'assignedCoachUid': 'test_uid',
      'assignedCoachName': 'Test User',
      'registeredBy': 'test_uid',
      'isActive': true,
      'gender': 'male',
      'fitnessLevel': 'intermediate',
      'goal': 'muscle_gain',
      'weight': 82.5,
      'height': 178,
      'age': 27,
      'subscriptionPlan': '3 months',
      'subscriptionStart': _daysFromNow(subDaysLeft - 90),
      'subscriptionEnd': _daysFromNow(subDaysLeft),
      'totalAmount': 90,
      'amountPaid': 60,
      'amountRemaining': 30,
      'paymentMethod': 'cash',
      'lastWorkoutDate': _dayKey(2),
      'totalSessionsCompleted': 24,
      'currentStreak': 3,
      'longestStreak': 7,
      'trophies': 340,
      'trophyLevel': 'silver',
      'strengthPoints': 120,
      'personalRecords': {'Squat': 120, 'Bench Press': 90},
      'createdAt': _daysFromNow(-120),
    };

/// One gym, `g1`, with everybody in it. The signed-in account is
/// `test_uid`, whatever role the test gives it.
Future<FakeFirebaseFirestore> _gym() async {
  final db = FakeFirebaseFirestore();
  await db.collection('gyms').doc('g1').set({
    'name': 'Iron Gym',
    'ownerUid': 'test_uid',
    'ownerId': 'test_uid',
    'isActive': true,
    'city': 'Amman',
    'phone': '0791234567',
    'gymCode': 'IRON1',
    'maxPlayers': 200,
    'createdAt': _daysFromNow(-400),
  });
  final users = db.collection('users');
  await users.doc('test_uid').set({
    'uid': 'test_uid',
    'firstName': 'Test',
    'lastName': 'User',
    'email': 'test@nexus.app',
    'role': 'owner',
    'gymId': 'g1',
    'isActive': true,
    'createdAt': _daysFromNow(-400),
  });
  await users.doc('c1').set({
    'uid': 'c1',
    'firstName': 'Sami',
    'lastName': 'Odeh',
    'email': 'sami@nexus.app',
    'role': 'coach',
    'gymId': 'g1',
    'isActive': true,
    'createdAt': _daysFromNow(-300),
  });
  await users.doc('p1').set(_player('p1', 'Omar', 40));
  await users.doc('p2').set(_player('p2', 'Lina', 3));
  await users.doc('p3').set(_player('p3', 'Yazan', -5));

  for (final uid in ['p1', 'p2']) {
    final u = users.doc(uid);
    await u.collection('payments').add({
      'amount': 30,
      'method': 'cash',
      'gymId': 'g1',
      'createdAt': _daysFromNow(-10),
      'recordedBy': 'test_uid',
    });
    await u.collection('workoutHistory').add({
      'timestampIso': DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
      'createdAt': _daysFromNow(-2),
      'completedSets': 12,
      'totalSets': 12,
      'durationMinutes': 55,
      'workoutName': 'Push day',
      'exercisesLog': [
        {
          'name': 'Bench Press',
          'targetReps': '8-12',
          'sets': [
            {'kg': 80, 'reps': 10},
            {'kg': 80, 'reps': 9},
          ],
        },
      ],
    });
    await u.collection('attendance').doc(_dayKey(2)).set({
      'date': _dayKey(2),
      'gymId': 'g1',
      'checkedInAt': _daysFromNow(-2),
    });
  }

  await db.collection('vendors').doc('v1').set({
    'name': 'Green Kitchen',
    'ownerUid': 'test_uid',
    'isActive': true,
    'isOpen': true,
    'approved': true,
    'phone': '0790000000',
    'gymIds': ['g1'],
    'createdAt': _daysFromNow(-60),
  });
  await db.collection('vendorProducts').doc('d1').set({
    'vendorId': 'v1',
    'name': 'Chicken bowl',
    'kind': 'meal',
    'price': 4.5,
    'calories': 620,
    'protein': 45,
    'carbs': 60,
    'fat': 18,
    'isAvailable': true,
  });
  for (final (id, status) in [('o1', 'new'), ('o2', 'preparing'), ('o3', 'delivered')]) {
    await db.collection('mealOrders').doc(id).set({
      'vendorId': 'v1',
      'uid': 'test_uid',
      'playerName': 'Omar Haddad',
      'phone': '0791234561',
      'status': status,
      'fulfillment': 'pickup',
      'paymentMethod': 'cash',
      'totalAmount': 9,
      'commission': 0.45,
      'lines': [
        {'productId': 'd1', 'name': 'Chicken bowl', 'qty': 2, 'price': 4.5},
      ],
      'createdAt': _daysFromNow(-1),
      'updatedAt': _daysFromNow(-1),
    });
  }

  await db.collection('communityPosts').add({
    'gymId': 'g1',
    'userId': 'p1',
    'userName': 'Omar Haddad',
    'content': 'New squat record today!',
    'type': 'text',
    'isPrivate': false,
    'likes': ['p2'],
    'commentsCount': 1,
    'createdAt': _daysFromNow(-1),
  });

  final ticket = db.collection('supportTickets').doc('t1');
  await ticket.set({
    'uid': 'p1',
    'name': 'Omar Haddad',
    'status': 'open',
    'lastMessage': 'My plan is empty',
    'unreadForAdmin': true,
    'updatedAt': _daysFromNow(0),
    'createdAt': _daysFromNow(0),
  });
  await ticket.collection('messages').add({
    'sender': 'user',
    'text': 'My plan is empty',
    'createdAt': _daysFromNow(0),
  });
  return db;
}

UserModel _p1() => UserModel.fromMap(_player('p1', 'Omar', 40)..['createdAt'] = DateTime(2025));

void main() {
  final screens = <String, (Widget Function(), String)>{
    'AdminDashboardScreen': (() => const AdminDashboardScreen(), 'owner'),
    'RenewalsBoardScreen': (() => const RenewalsBoardScreen(), 'owner'),
    'ArchivedPlayersScreen': (
      () => const ArchivedPlayersScreen(gymId: 'g1', gymName: 'Iron Gym'),
      'owner',
    ),
    'GymAttendanceReportScreen': (() => const GymAttendanceReportScreen(gymId: 'g1'), 'owner'),
    'PlayerAttendanceHistoryScreen': (
      () => PlayerAttendanceHistoryScreen(gymId: 'g1', player: _p1()),
      'owner',
    ),
    'JourneyBoardScreen': (() => const JourneyBoardScreen(), 'owner'),
    'CoachDashboardScreen': (() => const CoachDashboardScreen(), 'coach'),
    'MembersManagementScreen': (() => const MembersManagementScreen(), 'coach'),
    'CoachMonitoringScreen': (() => const CoachMonitoringScreen(), 'coach'),
    'CoachPlayerDetailScreen': (() => const CoachPlayerDetailScreen(), 'coach'),
    'CoachPlayerNutritionDetailScreen': (
      () => CoachPlayerNutritionDetailScreen(player: _p1()),
      'coach',
    ),
    'CommunityScreen': (() => const CommunityScreen(), 'player'),
    'MealMarketScreen': (() => const MealMarketScreen(), 'player'),
    'MyMealOrdersScreen': (() => const MyMealOrdersScreen(), 'player'),
    'VendorDashboardScreen': (() => const VendorDashboardScreen(), 'vendor'),
    'VendorMenuScreen': (() => const VendorMenuScreen(vendorId: 'v1'), 'vendor'),
    'VendorPrepScreen': (() => const VendorPrepScreen(vendorId: 'v1'), 'vendor'),
    'VendorProfitScreen': (() => const VendorProfitScreen(vendorId: 'v1'), 'vendor'),
    'SuperAdminDashboardScreen': (() => const SuperAdminDashboardScreen(), 'super_admin'),
    'SaFinanceScreen': (() => const SaFinanceScreen(), 'super_admin'),
    'SaGymScreen': (() => const SaGymScreen(gymId: 'g1'), 'super_admin'),
    'SaUserScreen': (() => const SaUserScreen(uid: 'p1'), 'super_admin'),
    'SaKitchenScreen': (() => const SaKitchenScreen(vendorId: 'v1'), 'super_admin'),
    'SaSupportInboxScreen': (() => const SaSupportInboxScreen(), 'super_admin'),
    'SaSupportChatScreen': (() => const SaSupportChatScreen(ticketId: 't1'), 'super_admin'),
  };

  for (final MapEntry(key: name, value: (build, role)) in screens.entries) {
    testWidgets('$name shows a gym with people in it', (tester) async {
      final db = await _gym();
      // The support chat reads through the repository's replaceable
      // instance, not a provider.
      SupportRepository.instance = SupportRepository(db);
      await openScreen(tester, build(), role: role, db: db);
    });
  }
}
