// Screens that need something to show: a player, a template, a kitchen, a
// machine. Each one opens on a signed-in account of the role that uses it,
// with Firestore and Auth replaced by fakes, and shows without throwing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/admin/presentation/screens/archived_players_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/gym_attendance_report_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/player_attendance_history_screen.dart';
import 'package:nexus/src/features/buddy/presentation/buddy_schedule_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_player_nutrition_detail_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_set_nutrition_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_template_editor_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/player_detail_link_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/ai_coach_report_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/chat_link_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/human_coach_chat_screen.dart';
import 'package:nexus/src/features/community/presentation/screens/create_post_screen.dart';
import 'package:nexus/src/features/gym/presentation/screens/exercise_details_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_exercise_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_profile_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/meal_detail_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_ai_import_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_offers_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_prep_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_profit_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_storefront_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/ai_coach_plan_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/build_my_own_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/coach_plan_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/daily_meal_plan_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/food_detail_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/food_search_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/meal_timing_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/template_applying_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/template_overview_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/templates_screen.dart';
import 'package:nexus/src/features/profile/presentation/screens/avatar_picker_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resource_detail_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/exercise_selection_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/routine_overview_screen.dart';
import 'package:nexus/src/features/spotter/spot_chat_screen.dart';
import 'package:nexus/src/features/spotter/spotter_widgets.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_chats_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_coach_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_player_data_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_gym_detail_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_gym_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_review_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_support_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_trial_requests_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_user_screen.dart';

import 'helpers/open_screen.dart';
import 'helpers/sample_models.dart';

void main() {
  testWidgets('ArchivedPlayersScreen opens', (tester) async {
    await openScreen(tester, const ArchivedPlayersScreen(gymId: 'g1', gymName: 'Iron Gym'), role: 'owner');
  });

  testWidgets('GymAttendanceReportScreen opens', (tester) async {
    await openScreen(tester, const GymAttendanceReportScreen(gymId: 'g1'), role: 'owner');
  });

  testWidgets('PlayerAttendanceHistoryScreen opens', (tester) async {
    await openScreen(tester, PlayerAttendanceHistoryScreen(gymId: 'g1', player: samplePlayer), role: 'owner');
  });

  testWidgets('BuddyScheduleScreen opens', (tester) async {
    await openScreen(tester, const BuddyScheduleScreen(pairId: 'a_b'));
  });

  testWidgets('CoachPlayerNutritionDetailScreen opens', (tester) async {
    await openScreen(tester, CoachPlayerNutritionDetailScreen(player: samplePlayer), role: 'coach');
  });

  testWidgets('CoachSetNutritionScreen opens', (tester) async {
    await openScreen(tester, CoachSetNutritionScreen(player: samplePlayer), role: 'coach');
  });

  testWidgets('CoachTemplateEditorScreen opens', (tester) async {
    await openScreen(tester, const CoachTemplateEditorScreen(templateId: 't1'), role: 'coach');
  });

  testWidgets('PlayerDetailLinkScreen opens', (tester) async {
    await openScreen(tester, const PlayerDetailLinkScreen(uid: 'p1'), role: 'coach');
  });

  testWidgets('AICoachReportScreen opens', (tester) async {
    await openScreen(tester, AICoachReportScreen(report: sampleReport));
  });

  testWidgets('ChatLinkScreen opens', (tester) async {
    await openScreen(tester, const ChatLinkScreen(chatId: 'c1'));
  });

  testWidgets('HumanCoachChatScreen opens', (tester) async {
    await openScreen(tester, const HumanCoachChatScreen(chatId: 'c1', participantName: 'Coach Sami'));
  });

  testWidgets('CreatePostScreen opens', (tester) async {
    await openScreen(tester, CreatePostScreen(gymId: 'g1', user: samplePlayer, authorUid: 'test_uid', authorName: 'Test User'));
  });

  testWidgets('ExerciseDetailsScreen opens', (tester) async {
    await openScreen(tester, ExerciseDetailsScreen(exercise: sampleExercise));
  });

  testWidgets('MachineExerciseScreen opens', (tester) async {
    await openScreen(tester, const MachineExerciseScreen(machine: sampleMachine, exercise: 'Leg Press'));
  });

  testWidgets('MachineProfileScreen opens', (tester) async {
    await openScreen(tester, const MachineProfileScreen(machine: sampleMachine));
  });

  testWidgets('MealDetailScreen opens', (tester) async {
    await openScreen(tester, MealDetailScreen(product: sampleProduct, vendor: sampleVendor, targetCalories: 2200, onOrder: (_, _) {}));
  });

  testWidgets('VendorMenuScreen opens', (tester) async {
    await openScreen(tester, const VendorMenuScreen(vendorId: 'v1'), role: 'vendor');
  });

  testWidgets('VendorOffersScreen opens', (tester) async {
    await openScreen(tester, const VendorOffersScreen(vendorId: 'v1'), role: 'vendor');
  });

  testWidgets('VendorPrepScreen opens', (tester) async {
    await openScreen(tester, const VendorPrepScreen(vendorId: 'v1'), role: 'vendor');
  });

  testWidgets('VendorProfitScreen opens', (tester) async {
    await openScreen(tester, const VendorProfitScreen(vendorId: 'v1'), role: 'vendor');
  });

  testWidgets('VendorMenuAiImportScreen opens', (tester) async {
    await openScreen(tester, const VendorMenuAiImportScreen(vendorId: 'v1'), role: 'vendor');
  });

  testWidgets('VendorStorefrontScreen opens', (tester) async {
    await openScreen(tester, VendorStorefrontScreen(vendor: sampleVendor));
  });

  testWidgets('AiCoachPlanScreen opens', (tester) async {
    await openScreen(tester, AiCoachPlanScreen(navigatorKey: GlobalKey<NavigatorState>()));
  });

  testWidgets('BuildMyOwnScreen opens', (tester) async {
    await openScreen(tester, BuildMyOwnScreen(navigatorKey: GlobalKey<NavigatorState>()));
  });

  testWidgets('CoachPlanScreen opens', (tester) async {
    await openScreen(tester, CoachPlanScreen(navigatorKey: GlobalKey<NavigatorState>()));
  });

  testWidgets('FoodSearchScreen opens', (tester) async {
    await openScreen(tester, FoodSearchScreen(navigatorKey: GlobalKey<NavigatorState>()));
  });

  testWidgets('MealTimingScreen opens', (tester) async {
    await openScreen(tester, MealTimingScreen(navigatorKey: GlobalKey<NavigatorState>()));
  });

  testWidgets('TemplatesScreen opens', (tester) async {
    await openScreen(tester, TemplatesScreen(navigatorKey: GlobalKey<NavigatorState>()));
  });

  testWidgets('FoodDetailScreen opens', (tester) async {
    await openScreen(tester, FoodDetailScreen(navigatorKey: GlobalKey<NavigatorState>(), food: sampleFood));
  });

  testWidgets('DailyMealPlanScreen opens', (tester) async {
    await openScreen(tester, DailyMealPlanScreen(template: sampleTemplate));
  });

  testWidgets('TemplateApplyingScreen opens', (tester) async {
    await openScreen(tester, TemplateApplyingScreen(template: sampleTemplate));
  });

  testWidgets('TemplateOverviewScreen opens', (tester) async {
    await openScreen(tester, TemplateOverviewScreen(template: sampleTemplate));
  });

  testWidgets('AvatarPickerScreen opens', (tester) async {
    await openScreen(tester, AvatarPickerScreen(onUpload: () {}));
  });

  testWidgets('ResourceDetailScreen opens', (tester) async {
    await openScreen(tester, const ResourceDetailScreen(id: 'r1'));
  });

  testWidgets('ExerciseSelectionScreen opens', (tester) async {
    await openScreen(tester, ExerciseSelectionScreen(routine: sampleRoutine, exerciseIndex: 0));
  });

  testWidgets('RoutineOverviewScreen opens', (tester) async {
    await openScreen(tester, RoutineOverviewScreen(routine: sampleRoutine));
  });

  testWidgets('SpotChatScreen opens', (tester) async {
    await openScreen(tester, const SpotChatScreen(requestId: 's1'));
  });

  testWidgets('SpotRequestScreen opens', (tester) async {
    await openScreen(tester, const SpotRequestScreen(requestId: 's1'));
  });

  testWidgets('SaChatThreadScreen opens', (tester) async {
    await openScreen(tester, const SaChatThreadScreen(chatId: 'c1', title: 'Chat'), role: 'super_admin');
  });

  testWidgets('SaCoachScreen opens', (tester) async {
    await openScreen(tester, const SaCoachScreen(coach: {'uid': 'c1', 'firstName': 'Sami', 'gymId': 'g1'}), role: 'super_admin');
  });

  testWidgets('SaPersonDataScreen opens', (tester) async {
    await openScreen(tester, const SaPersonDataScreen(uid: 'p1', name: 'Sara Ali'), role: 'super_admin');
  });

  testWidgets('SuperAdminGymDetailScreen opens', (tester) async {
    await openScreen(tester, const SuperAdminGymDetailScreen(gym: {'id': 'g1', 'name': 'Iron Gym'}), role: 'super_admin');
  });

  testWidgets('SaGymScreen opens', (tester) async {
    await openScreen(tester, const SaGymScreen(gymId: 'g1'), role: 'super_admin');
  });

  testWidgets('SaKitchenReviewScreen opens', (tester) async {
    await openScreen(tester, const SaKitchenReviewScreen(vendorId: 'v1'), role: 'super_admin');
  });

  testWidgets('SaKitchenScreen opens', (tester) async {
    await openScreen(tester, const SaKitchenScreen(vendorId: 'v1'), role: 'super_admin');
  });

  testWidgets('SaSupportChatScreen opens', (tester) async {
    await openScreen(tester, const SaSupportChatScreen(ticketId: 't1'), role: 'super_admin');
  });

  testWidgets('SaTrialRequestDetailScreen opens', (tester) async {
    await openScreen(tester, const SaTrialRequestDetailScreen(requestId: 'r1'), role: 'super_admin');
  });

  testWidgets('SaUserScreen opens', (tester) async {
    await openScreen(tester, const SaUserScreen(uid: 'p1'), role: 'super_admin');
  });

}
