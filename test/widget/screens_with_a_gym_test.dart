// The busiest screens, opened on a gym that has people in it: an owner, a
// coach, three players (one active, one about to expire, one expired), a
// kitchen with dishes and orders, posts and a support chat. An empty
// account only ever shows the empty state; this shows the lists, cards and
// badges a real gym sees, and checks they render without throwing.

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
import 'package:nexus/src/features/smart_workout/presentation/screens/workout_log_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_finance_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_dashboard_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_gym_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_support_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_user_screen.dart';
import 'package:nexus/src/features/support/data/support_repository.dart';

import 'helpers/open_screen.dart';
import 'helpers/seeded_gym.dart';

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
      () => PlayerAttendanceHistoryScreen(gymId: 'g1', player: seededPlayer()),
      'owner',
    ),
    'JourneyBoardScreen': (() => const JourneyBoardScreen(), 'owner'),
    'CoachDashboardScreen': (() => const CoachDashboardScreen(), 'coach'),
    'MembersManagementScreen': (() => const MembersManagementScreen(), 'coach'),
    'CoachMonitoringScreen': (() => const CoachMonitoringScreen(), 'coach'),
    'CoachPlayerDetailScreen': (() => const CoachPlayerDetailScreen(), 'coach'),
    // A real player: the coach's monitor, their detail screen, and their
    // full workout log as their coach sees it.
    'CoachMonitoringScreen (player)': (
      () => CoachMonitoringScreen(player: seededPlayer()),
      'coach',
    ),
    'CoachPlayerDetailScreen (player)': (
      () => CoachPlayerDetailScreen(player: seededPlayer()),
      'coach',
    ),
    'WorkoutLogScreen (coach view)': (
      () => const WorkoutLogScreen(playerId: 'p1', playerName: 'Omar'),
      'coach',
    ),
    'CoachPlayerNutritionDetailScreen': (
      () => CoachPlayerNutritionDetailScreen(player: seededPlayer()),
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
      final db = await seededGym();
      // The support chat reads through the repository's replaceable
      // instance, not a provider.
      SupportRepository.instance = SupportRepository(db);
      await openScreen(tester, build(), role: role, db: db);
    });
  }
}
