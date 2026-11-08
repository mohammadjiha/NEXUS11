// Every screen below opens on a signed-in account, with Firestore and Auth
// replaced by fakes, and shows without throwing. A smoke test: it catches a
// screen that crashes on open, a missing provider or a broken layout, before
// a person does.


import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/widgets/app_error_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/import_players_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/renewals_board_screen.dart';
import 'package:nexus/src/features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/auth/presentation/screens/change_password_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/forgot_phone_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/terms_consent_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/verify_phone_2fa_screen.dart';
import 'package:nexus/src/features/buddy/presentation/buddy_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_broadcast_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_monitoring_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_player_detail_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/members_management_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/ai_coach_live_screen.dart';
import 'package:nexus/src/features/feedback/presentation/contact_developer_screen.dart';
import 'package:nexus/src/features/feedback/presentation/feedback_screen.dart';
import 'package:nexus/src/features/gym/presentation/screens/exercises_screen.dart';
import 'package:nexus/src/features/gym/presentation/screens/gym_dashboard_screen.dart';
import 'package:nexus/src/features/journey/journey_board_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/my_submissions_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/suggest_exercise_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/suggest_food_screen.dart';
import 'package:nexus/src/features/machines/presentation/gym_machines_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_scan_screen.dart';
import 'package:nexus/src/features/machines/presentation/sa_machine_types_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/meal_market_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/my_meal_orders_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_dashboard_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_phone_login_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/ai_food_scanner_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/barcode_scanner_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/meal_tracking_screen.dart';
import 'package:nexus/src/features/onboarding/views/splash_screen.dart';
import 'package:nexus/src/features/onboarding/views/user_goal_onboarding_screen.dart';
import 'package:nexus/src/features/plan/presentation/screens/favorites_screen.dart';
import 'package:nexus/src/features/plan/presentation/screens/my_plan_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/bmi_detail_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/calorie_detail_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/fitness_score_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/steps_detail_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/water_detail_screen.dart';
import 'package:nexus/src/features/profile/presentation/screens/profile_screen.dart';
import 'package:nexus/src/features/profile/presentation/screens/profile_settings_screen.dart';
import 'package:nexus/src/features/progress_mirror/mirror_home_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resource_editor_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resources_admin_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/ai_coach_dashboard_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/split_setup_wizard_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/workout_log_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/training_profile_form.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_ai_usage_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_app_settings_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_audit_log_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_chats_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_community_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_finance_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_shop_orders_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/create_gym_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_consents_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_dashboard_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_device_requests_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_feedback_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_sent_messages_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_content_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_review_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_library_submissions_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_pro_requests_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_support_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_trial_requests_screen.dart';
import 'package:nexus/src/features/support/support_chat.dart';
import 'package:nexus/src/features/trial/presentation/trial_expired_screen.dart';
import 'package:nexus/src/features/trial/presentation/trial_request_screen.dart';
import 'package:nexus/src/features/trial/presentation/trial_status_screen.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';
import 'package:nexus/src/features/user/presentation/screens/account_frozen_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/force_update_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/gym_inactive_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/maintenance_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/subscription_expired_screen.dart';
import 'package:nexus/src/features/wearables/presentation/screens/connect_device_screen.dart';
import 'package:nexus/src/features/wearables/presentation/screens/heart_rate_detail_screen.dart';
import 'package:nexus/src/features/wearables/presentation/screens/wearables_dashboard_screen.dart';

import 'helpers/test_helpers.dart';

Future<void> _open(WidgetTester tester, Widget screen, {String role = 'player'}) async {
  setPhoneViewport(tester);
  final auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'test_uid'));
  await tester.pumpWidget(await makeTestApp(
    screen,
    authUser: auth.currentUser,
    user: fakeUser(role: role, gymId: 'g1'),
    extraOverrides: [
      firestoreProvider.overrideWithValue(FakeFirebaseFirestore()),
      firebaseAuthProvider.overrideWithValue(auth),
    ],
  ));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.byType(screen.runtimeType), findsOneWidget);
  // Close the screen so its timers and streams are disposed before the test
  // ends.
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('AppErrorScreen opens', (tester) async {
    await _open(tester, const AppErrorScreen());
  });

  testWidgets('ImportPlayersScreen opens', (tester) async {
    await _open(tester, const ImportPlayersScreen());
  });

  testWidgets('RenewalsBoardScreen opens', (tester) async {
    await _open(tester, const RenewalsBoardScreen());
  });

  testWidgets('AiTrackingScreen opens', (tester) async {
    await _open(tester, const AiTrackingScreen());
  });

  testWidgets('ChangePasswordScreen opens', (tester) async {
    await _open(tester, const ChangePasswordScreen());
  });

  testWidgets('ForgotPhoneScreen opens', (tester) async {
    await _open(tester, const ForgotPhoneScreen());
  });

  testWidgets('TermsConsentScreen opens', (tester) async {
    await _open(tester, const TermsConsentScreen());
  });

  testWidgets('VerifyPhone2FAScreen opens', (tester) async {
    await _open(tester, const VerifyPhone2FAScreen());
  });

  testWidgets('BuddyScreen opens', (tester) async {
    await _open(tester, const BuddyScreen());
  });

  testWidgets('CoachBroadcastScreen opens', (tester) async {
    await _open(tester, const CoachBroadcastScreen());
  });

  testWidgets('CoachMonitoringScreen opens', (tester) async {
    await _open(tester, const CoachMonitoringScreen());
  });

  testWidgets('CoachPlayerDetailScreen opens', (tester) async {
    await _open(tester, const CoachPlayerDetailScreen());
  });

  testWidgets('MembersManagementScreen opens', (tester) async {
    await _open(tester, const MembersManagementScreen());
  });

  testWidgets('AiCoachChatScreen opens', (tester) async {
    await _open(tester, const AiCoachChatScreen());
  });

  testWidgets('AICoachLiveScreen opens', (tester) async {
    await _open(tester, const AICoachLiveScreen());
  });

  testWidgets('ContactDeveloperScreen opens', (tester) async {
    await _open(tester, const ContactDeveloperScreen());
  });

  testWidgets('FeedbackScreen opens', (tester) async {
    await _open(tester, const FeedbackScreen());
  });

  testWidgets('ExercisesScreen opens', (tester) async {
    await _open(tester, const ExercisesScreen());
  });

  testWidgets('GymDashboardScreen opens', (tester) async {
    await _open(tester, const GymDashboardScreen());
  });

  testWidgets('JourneyBoardScreen opens', (tester) async {
    await _open(tester, const JourneyBoardScreen());
  });

  testWidgets('MySubmissionsScreen opens', (tester) async {
    await _open(tester, const MySubmissionsScreen());
  });

  testWidgets('SuggestExerciseScreen opens', (tester) async {
    await _open(tester, const SuggestExerciseScreen());
  });

  testWidgets('SuggestFoodScreen opens', (tester) async {
    await _open(tester, const SuggestFoodScreen());
  });

  testWidgets('GymMachinesScreen opens', (tester) async {
    await _open(tester, const GymMachinesScreen());
  });

  testWidgets('MachineEditScreen opens', (tester) async {
    await _open(tester, const MachineEditScreen());
  });

  testWidgets('MachineScanScreen opens', (tester) async {
    await _open(tester, const MachineScanScreen());
  });

  testWidgets('SaMachineTypesScreen opens', (tester) async {
    await _open(tester, const SaMachineTypesScreen());
  });

  testWidgets('MealMarketScreen opens', (tester) async {
    await _open(tester, const MealMarketScreen());
  });

  testWidgets('MyMealOrdersScreen opens', (tester) async {
    await _open(tester, const MyMealOrdersScreen());
  });

  testWidgets('VendorDashboardScreen opens', (tester) async {
    await _open(tester, const VendorDashboardScreen());
  });

  testWidgets('VendorPhoneLoginScreen opens', (tester) async {
    await _open(tester, const VendorPhoneLoginScreen());
  });

  testWidgets('AIFoodScannerScreen opens', (tester) async {
    await _open(tester, const AIFoodScannerScreen());
  });

  testWidgets('BarcodeScannerScreen opens', (tester) async {
    await _open(tester, const BarcodeScannerScreen());
  });

  testWidgets('MealTrackingScreen opens', (tester) async {
    await _open(tester, const MealTrackingScreen());
  });

  testWidgets('SplashScreen opens', (tester) async {
    await _open(tester, const SplashScreen());
  });

  testWidgets('UserGoalOnboardingScreen opens', (tester) async {
    await _open(tester, const UserGoalOnboardingScreen());
  });

  testWidgets('FavoritesScreen opens', (tester) async {
    await _open(tester, const FavoritesScreen());
  });

  testWidgets('MyPlanScreen opens', (tester) async {
    await _open(tester, const MyPlanScreen());
  });

  testWidgets('BmiDetailScreen opens', (tester) async {
    await _open(tester, const BmiDetailScreen());
  });

  testWidgets('CalorieDetailScreen opens', (tester) async {
    await _open(tester, const CalorieDetailScreen());
  });

  testWidgets('FitnessScoreScreen opens', (tester) async {
    await _open(tester, const FitnessScoreScreen());
  });

  testWidgets('StepsDetailScreen opens', (tester) async {
    await _open(tester, const StepsDetailScreen());
  });

  testWidgets('WaterDetailScreen opens', (tester) async {
    await _open(tester, const WaterDetailScreen());
  });

  testWidgets('ProfileScreen opens', (tester) async {
    await _open(tester, const ProfileScreen());
  });

  testWidgets('ProfileSettingsScreen opens', (tester) async {
    await _open(tester, const ProfileSettingsScreen());
  });

  testWidgets('MirrorHomeScreen opens', (tester) async {
    await _open(tester, const MirrorHomeScreen());
  });

  testWidgets('ResourceEditorScreen opens', (tester) async {
    await _open(tester, const ResourceEditorScreen());
  });

  testWidgets('ResourcesAdminScreen opens', (tester) async {
    await _open(tester, const ResourcesAdminScreen());
  });

  testWidgets('AiCoachDashboardScreen opens', (tester) async {
    await _open(tester, const AiCoachDashboardScreen());
  });

  testWidgets('SplitSetupWizardScreen opens', (tester) async {
    await _open(tester, const SplitSetupWizardScreen());
  });

  testWidgets('WorkoutLogScreen opens', (tester) async {
    await _open(tester, const WorkoutLogScreen());
  });

  testWidgets('TrainingProfileScreen opens', (tester) async {
    await _open(tester, const TrainingProfileScreen());
  });

  testWidgets('SaAiUsageScreen opens', (tester) async {
    await _open(tester, const SaAiUsageScreen());
  });

  testWidgets('SaAppSettingsScreen opens', (tester) async {
    await _open(tester, const SaAppSettingsScreen());
  });

  testWidgets('SaAuditLogScreen opens', (tester) async {
    await _open(tester, const SaAuditLogScreen());
  });

  testWidgets('SaChatsScreen opens', (tester) async {
    await _open(tester, const SaChatsScreen());
  });

  testWidgets('SaCommunityScreen opens', (tester) async {
    await _open(tester, const SaCommunityScreen());
  });

  testWidgets('SaFinanceScreen opens', (tester) async {
    await _open(tester, const SaFinanceScreen());
  });

  testWidgets('SaShopOrdersScreen opens', (tester) async {
    await _open(tester, const SaShopOrdersScreen());
  });

  testWidgets('CreateGymScreen opens', (tester) async {
    await _open(tester, const CreateGymScreen());
  });

  testWidgets('SuperAdminConsentsScreen opens', (tester) async {
    await _open(tester, const SuperAdminConsentsScreen());
  });

  testWidgets('SuperAdminDashboardScreen opens', (tester) async {
    await _open(tester, const SuperAdminDashboardScreen());
  });

  testWidgets('SuperAdminDeviceRequestsScreen opens', (tester) async {
    await _open(tester, const SuperAdminDeviceRequestsScreen());
  });

  testWidgets('SuperAdminFeedbackScreen opens', (tester) async {
    await _open(tester, const SuperAdminFeedbackScreen());
  });

  testWidgets('SuperAdminSentMessagesScreen opens', (tester) async {
    await _open(tester, const SuperAdminSentMessagesScreen());
  });

  testWidgets('SaTemplatesScreen opens', (tester) async {
    await _open(tester, const SaTemplatesScreen());
  });

  testWidgets('SaLibraryScreen opens', (tester) async {
    await _open(tester, const SaLibraryScreen());
  });

  testWidgets('SaKitchenReviewListScreen opens', (tester) async {
    await _open(tester, const SaKitchenReviewListScreen());
  });

  testWidgets('SaDisputesScreen opens', (tester) async {
    await _open(tester, const SaDisputesScreen());
  });

  testWidgets('SaLibrarySubmissionsScreen opens', (tester) async {
    await _open(tester, const SaLibrarySubmissionsScreen());
  });

  testWidgets('SaProRequestsScreen opens', (tester) async {
    await _open(tester, const SaProRequestsScreen());
  });

  testWidgets('SaSupportInboxScreen opens', (tester) async {
    await _open(tester, const SaSupportInboxScreen());
  });

  testWidgets('SaTrialRequestsScreen opens', (tester) async {
    await _open(tester, const SaTrialRequestsScreen());
  });

  testWidgets('SupportChatScreen opens', (tester) async {
    await _open(tester, const SupportChatScreen());
  });

  testWidgets('TrialExpiredScreen opens', (tester) async {
    await _open(tester, const TrialExpiredScreen());
  });

  testWidgets('TrialRequestScreen opens', (tester) async {
    await _open(tester, const TrialRequestScreen());
  });

  testWidgets('TrialStatusScreen opens', (tester) async {
    await _open(tester, const TrialStatusScreen());
  });

  testWidgets('AccountFrozenScreen opens', (tester) async {
    await _open(tester, const AccountFrozenScreen());
  });

  testWidgets('ForceUpdateScreen opens', (tester) async {
    await _open(tester, const ForceUpdateScreen());
  });

  testWidgets('GymInactiveScreen opens', (tester) async {
    await _open(tester, const GymInactiveScreen());
  });

  testWidgets('MaintenanceScreen opens', (tester) async {
    await _open(tester, const MaintenanceScreen());
  });

  testWidgets('SubscriptionExpiredScreen opens', (tester) async {
    await _open(tester, const SubscriptionExpiredScreen());
  });

  testWidgets('ConnectDeviceScreen opens', (tester) async {
    await _open(tester, const ConnectDeviceScreen());
  });

  testWidgets('HeartRateDetailScreen opens', (tester) async {
    await _open(tester, const HeartRateDetailScreen());
  });

  testWidgets('WearablesDashboardScreen opens', (tester) async {
    await _open(tester, const WearablesDashboardScreen());
  });

}
