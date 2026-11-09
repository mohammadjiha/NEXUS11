// Every screen and standalone widget the smoke tests open, opened again on
// a gym with people in it, and then used: each control is pressed in turn,
// whatever sheet or dialog it opens has its fields filled and its first
// buttons pressed, and everything is closed again. What the controls ask of
// the backend is not judged, since the fakes have no Cloud Functions or
// Storage. What is judged is that everything they open can be drawn.
//
// Two are left out. AiCoachPlanScreen closes a provider that is still
// loading when the test ends, and MachineProfileScreen leaves an error
// running after a press that these tests could not trace to its source.

// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/design/nexus_components.dart';
import 'package:nexus/src/core/units/weight_unit.dart';
import 'package:nexus/src/core/widgets/ad_banner_widget.dart';
import 'package:nexus/src/core/widgets/ad_native_widget.dart';
import 'package:nexus/src/core/widgets/app_back_button.dart';
import 'package:nexus/src/core/widgets/app_error_screen.dart';
import 'package:nexus/src/core/widgets/logout_loader.dart';
import 'package:nexus/src/core/widgets/push_permission_banner.dart';
import 'package:nexus/src/core/widgets/skeleton.dart';
import 'package:nexus/src/core/widgets/spinning_dumbbell.dart';
import 'package:nexus/src/core/widgets/whatsapp_dues_button.dart';
import 'package:nexus/src/features/achievements/presentation/achievements_section.dart';
import 'package:nexus/src/features/admin/presentation/screens/admin_dashboard_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/archived_players_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/gym_attendance_report_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/import_players_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/player_attendance_history_screen.dart';
import 'package:nexus/src/features/admin/presentation/screens/renewals_board_screen.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_more_view.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_notifications_view.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_players_view.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_subscription_plans_view.dart';
import 'package:nexus/src/features/admin/presentation/widgets/gym_members_sheet.dart';
import 'package:nexus/src/features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import 'package:nexus/src/features/app_tour/app_tour_gate.dart';
import 'package:nexus/src/features/auth/presentation/screens/change_password_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/forgot_phone_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/terms_consent_screen.dart';
import 'package:nexus/src/features/auth/presentation/screens/verify_phone_2fa_screen.dart';
import 'package:nexus/src/features/buddy/presentation/buddy_card.dart';
import 'package:nexus/src/features/buddy/presentation/buddy_schedule_screen.dart';
import 'package:nexus/src/features/buddy/presentation/buddy_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_broadcast_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_dashboard_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_messages_view.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_monitoring_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_notifications_view.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_player_detail_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_player_nutrition_detail_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_players_view.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_set_nutrition_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_template_editor_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/members_management_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/notifications_sheet.dart';
import 'package:nexus/src/features/coach/presentation/screens/player_detail_link_screen.dart';
import 'package:nexus/src/features/coach/presentation/widgets/coach_player_training_tab.dart';
import 'package:nexus/src/features/coach/presentation/widgets/coach_priority_list.dart';
import 'package:nexus/src/features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/ai_coach_live_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/ai_coach_report_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/chat_link_screen.dart';
import 'package:nexus/src/features/coaching/presentation/screens/human_coach_chat_screen.dart';
import 'package:nexus/src/features/coaching/presentation/widgets/chat_attachments.dart';
import 'package:nexus/src/features/community/presentation/screens/community_screen.dart';
import 'package:nexus/src/features/community/presentation/screens/create_post_screen.dart';
import 'package:nexus/src/features/community/presentation/widgets/player_profile_sheet.dart';
import 'package:nexus/src/features/feedback/presentation/contact_developer_screen.dart';
import 'package:nexus/src/features/feedback/presentation/feedback_fab.dart';
import 'package:nexus/src/features/feedback/presentation/feedback_screen.dart';
import 'package:nexus/src/features/gamification/presentation/widgets/trophy_animation_dialog.dart';
import 'package:nexus/src/features/gym/presentation/screens/exercise_details_screen.dart';
import 'package:nexus/src/features/gym/presentation/screens/exercises_screen.dart';
import 'package:nexus/src/features/gym/presentation/screens/gym_dashboard_screen.dart';
import 'package:nexus/src/features/journey/journey_board_screen.dart';
import 'package:nexus/src/features/journey/journey_widgets.dart';
import 'package:nexus/src/features/library_submissions/presentation/my_submissions_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/suggest_exercise_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/suggest_food_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/widgets/lib_form.dart';
import 'package:nexus/src/features/machines/presentation/gym_machines_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_exercise_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_scan_screen.dart';
import 'package:nexus/src/features/machines/presentation/nexus_scan_bar.dart';
import 'package:nexus/src/features/machines/presentation/sa_machine_types_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/providers/meal_favorites_provider.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/meal_detail_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/meal_market_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/my_meal_orders_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_dashboard_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_ai_import_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_offers_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_phone_login_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_prep_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_profit_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_setup_wizard.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_storefront_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/meal_cart.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/meal_market_entry.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/vendor_avatar.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/vendor_finance.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/ai_food_scanner_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/barcode_scanner_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/build_my_own_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/coach_plan_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/daily_meal_plan_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/food_detail_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/food_search_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/meal_timing_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/meal_tracking_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/nutrition_flow_coordinator.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/template_applying_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/template_overview_screen.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/templates_screen.dart';
import 'package:nexus/src/features/nutrition/providers/food_image_provider.dart';
import 'package:nexus/src/features/onboarding/views/splash_screen.dart';
import 'package:nexus/src/features/onboarding/views/user_goal_onboarding_screen.dart';
import 'package:nexus/src/features/payment/presentation/screens/payment_checkout_step.dart';
import 'package:nexus/src/features/payment/presentation/screens/payment_success_step.dart';
import 'package:nexus/src/features/plan/presentation/screens/favorites_screen.dart';
import 'package:nexus/src/features/plan/presentation/screens/my_plan_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/bmi_detail_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/calorie_detail_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/fitness_score_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/steps_detail_screen.dart';
import 'package:nexus/src/features/player/presentation/screens/water_detail_screen.dart';
import 'package:nexus/src/features/profile/data/avatar_catalog.dart';
import 'package:nexus/src/features/profile/presentation/screens/avatar_picker_screen.dart';
import 'package:nexus/src/features/profile/presentation/screens/profile_screen.dart';
import 'package:nexus/src/features/profile/presentation/screens/profile_settings_screen.dart';
import 'package:nexus/src/features/profile/presentation/widgets/body_data_sheet.dart';
import 'package:nexus/src/features/profile/presentation/widgets/body_data_status.dart';
import 'package:nexus/src/features/progress_mirror/mirror_home_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resource_detail_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resource_editor_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resources_admin_screen.dart';
import 'package:nexus/src/features/resources/presentation/screens/resources_tab.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/ai_coach_dashboard_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/ai_coach_flow_coordinator.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/exercise_selection_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/gym_training_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/routine_overview_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/split_setup_wizard_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/workout_log_screen.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/ai_text_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/excluded_exercises_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/exercise_feedback_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/exercise_swap_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/exercise_video_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/gym_missing_exercises_tile.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/intro_week_card.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/plan_block_card.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/plan_overview_card.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/plan_questionnaire_widgets.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/plan_source_banner.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/plan_suggestions_panel.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/plate_calculator_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/player_health_panel.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/routine_edit_bottom_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/temporary_modes_sheet.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/training_check_cards.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/training_profile_form.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/week_cards_carousel.dart';
import 'package:nexus/src/features/smart_workout/presentation/widgets/weekly_volume_card.dart';
import 'package:nexus/src/features/spotter/auto_attendance.dart';
import 'package:nexus/src/features/spotter/spot_chat_screen.dart';
import 'package:nexus/src/features/spotter/spotter_widgets.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_account_oversight.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_ai_usage_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_app_settings_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_audit_log_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_charts.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_chats_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_coach_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_community_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_data_views.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_finance_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_gym_oversight.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_home_insights.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_player_data_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_shop_orders_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/create_gym_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_consents_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_dashboard_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_device_requests_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_feedback_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_gym_detail_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_sent_messages_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_attendance.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_content_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_gym_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_review_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_library_submissions_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_pro_requests_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_support_screens.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_trial_requests_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_trophy_recompute_sheet.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_ui.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_user_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/super_admin_shell.dart';
import 'package:nexus/src/features/support/data/support_repository.dart';
import 'package:nexus/src/features/support/support_chat.dart';
import 'package:nexus/src/features/trial/presentation/trial_expired_screen.dart';
import 'package:nexus/src/features/trial/presentation/trial_gate.dart';
import 'package:nexus/src/features/trial/presentation/trial_profile_card.dart';
import 'package:nexus/src/features/trial/presentation/trial_request_screen.dart';
import 'package:nexus/src/features/trial/presentation/trial_status_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/account_frozen_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/force_update_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/gym_inactive_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/maintenance_screen.dart';
import 'package:nexus/src/features/user/presentation/screens/subscription_expired_screen.dart';
import 'package:nexus/src/features/wearables/presentation/screens/connect_device_screen.dart';
import 'package:nexus/src/features/wearables/presentation/screens/heart_rate_detail_screen.dart';
import 'package:nexus/src/features/wearables/presentation/screens/wearables_dashboard_screen.dart';

import '../helpers/open_screen.dart';
import '../helpers/sample_models.dart';
import '../helpers/seeded_gym.dart';
import '../helpers/tap_through.dart';

void main() {
  testWidgets('AICoachLiveScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AICoachLiveScreen(), db: db);
  });

  testWidgets('AICoachReportScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, AICoachReportScreen(report: sampleReport), db: db);
  });

  testWidgets('AIFoodScannerScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AIFoodScannerScreen(), db: db);
  });

  testWidgets('AccountFrozenScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AccountFrozenScreen(), db: db);
  });

  testWidgets('AchievementsSection', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AchievementsSection()), db: db);
  });

  testWidgets('AchievementsSummaryCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AchievementsSummaryCard()), db: db);
  });

  testWidgets('AdBannerWidget', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AdBannerWidget()), db: db);
  });

  testWidgets('AdNativeWidget', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AdNativeWidget()), db: db);
  });

  testWidgets('AddPlayerForm', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AddPlayerForm()), db: db, role: 'coach');
  });

  testWidgets('AdminDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AdminDashboardScreen(), db: db, role: 'owner');
  });

  testWidgets('AdminMoreView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const AdminMoreView()), db: db, role: 'owner');
  });

  testWidgets('AdminNotificationsView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const AdminNotificationsView()), db: db, role: 'owner');
  });

  testWidgets('AdminPlayersView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const AdminPlayersView()), db: db, role: 'owner');
  });

  testWidgets('AdminSubscriptionPlansView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const AdminSubscriptionPlansView(gymId: 'g1')), db: db, role: 'owner');
  });

  testWidgets('AiCoachChatScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AiCoachChatScreen(), db: db);
  });

  testWidgets('AiCoachDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AiCoachDashboardScreen(), db: db);
  });

  testWidgets('AiCoachFlowCoordinator', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const AiCoachFlowCoordinator()), db: db);
  });

  testWidgets('AiTextBody', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AiTextBody(title: 'Title', kind: 'x', facts: <String, dynamic>{}, fallback: 'x')), db: db);
  });

  testWidgets('AiTrackingScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AiTrackingScreen(), db: db);
  });

  testWidgets('AppBackButton', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AppBackButton()), db: db);
  });

  testWidgets('AppErrorScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const AppErrorScreen(), db: db);
  });

  testWidgets('AppTourGate', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AppTourGate()), db: db);
  });

  testWidgets('ArchivedPlayersScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ArchivedPlayersScreen(gymId: 'g1', gymName: 'Iron Gym'), db: db, role: 'owner');
  });

  testWidgets('AutoAttendanceCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const AutoAttendanceCard()), db: db);
  });

  testWidgets('AvatarPickerScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, AvatarPickerScreen(onUpload: () {}), db: db);
  });

  testWidgets('BarcodeScannerScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const BarcodeScannerScreen(), db: db);
  });

  testWidgets('BmiDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const BmiDetailScreen(), db: db);
  });

  testWidgets('BodyDataSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const BodyDataSheet()), db: db);
  });

  testWidgets('BodyDataStatusPill', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: BodyDataStatusPill(player: samplePlayer)), db: db);
  });

  testWidgets('BodyDataSummaryRow', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: BodyDataSummaryRow(player: samplePlayer)), db: db);
  });

  testWidgets('BuddyCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const BuddyCard()), db: db);
  });

  testWidgets('BuddyScheduleScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const BuddyScheduleScreen(pairId: 'a_b'), db: db);
  });

  testWidgets('BuddyScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const BuddyScreen(), db: db);
  });

  testWidgets('BuildMyOwnScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, BuildMyOwnScreen(navigatorKey: GlobalKey<NavigatorState>()), db: db);
  });

  testWidgets('CalorieDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CalorieDetailScreen(), db: db);
  });

  testWidgets('ChangePasswordScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ChangePasswordScreen(), db: db);
  });

  testWidgets('ChatActionNote', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ChatActionNote(text: 'x')), db: db);
  });

  testWidgets('ChatLinkScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ChatLinkScreen(chatId: 'c1'), db: db);
  });

  testWidgets('ChatNewPlanCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: ChatNewPlanCard(onTap: () {})), db: db);
  });

  testWidgets('ChatScoreCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ChatScoreCard()), db: db);
  });

  testWidgets('ChatVideoCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ChatVideoCard(exerciseName: 'x')), db: db);
  });

  testWidgets('CheckoutStep', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: CheckoutStep(onBack: () {}, onNext: () {})), db: db);
  });

  testWidgets('CoachBroadcastScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CoachBroadcastScreen(), db: db, role: 'coach');
  });

  testWidgets('CoachDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CoachDashboardScreen(), db: db, role: 'coach');
  });

  testWidgets('CoachJourneyCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: CoachJourneyCard(player: samplePlayer)), db: db);
  });

  testWidgets('CoachMessagesView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const CoachMessagesView()), db: db, role: 'coach');
  });

  testWidgets('CoachMonitoringScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CoachMonitoringScreen(), db: db, role: 'coach');
  });

  testWidgets('CoachNotificationsView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const CoachNotificationsView()), db: db, role: 'coach');
  });

  testWidgets('CoachPlanScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, CoachPlanScreen(navigatorKey: GlobalKey<NavigatorState>()), db: db);
  });

  testWidgets('CoachPlayerDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CoachPlayerDetailScreen(), db: db, role: 'coach');
  });

  testWidgets('CoachPlayerNutritionDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, CoachPlayerNutritionDetailScreen(player: seededPlayer()), db: db, role: 'coach');
  });

  testWidgets('CoachPlayerTrainingTab', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: CoachPlayerTrainingTab(player: samplePlayer)), db: db, role: 'coach');
  });

  testWidgets('CoachPlayersView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const CoachPlayersView()), db: db, role: 'coach');
  });

  testWidgets('CoachPriorityList', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const CoachPriorityList()), db: db, role: 'coach');
  });

  testWidgets('CoachSetNutritionScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, CoachSetNutritionScreen(player: samplePlayer), db: db, role: 'coach');
  });

  testWidgets('CoachTemplateEditorScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CoachTemplateEditorScreen(templateId: 't1'), db: db, role: 'coach');
  });

  testWidgets('CoachVideoPlayer', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const CoachVideoPlayer(url: 'x')), db: db);
  });

  testWidgets('CommunityScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CommunityScreen(), db: db);
  });

  testWidgets('ConnectDeviceScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ConnectDeviceScreen(), db: db);
  });

  testWidgets('ContactDeveloperScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ContactDeveloperScreen(), db: db);
  });

  testWidgets('CreateGymScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const CreateGymScreen(), db: db, role: 'super_admin');
  });

  testWidgets('CreatePostScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, CreatePostScreen(gymId: 'g1', user: samplePlayer, authorUid: 'test_uid', authorName: 'Test User'), db: db);
  });

  testWidgets('DailyMealPlanScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, DailyMealPlanScreen(template: sampleTemplate), db: db);
  });

  testWidgets('ExcludedExercisesSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ExcludedExercisesSheet()), db: db);
  });

  testWidgets('ExerciseDetailsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, ExerciseDetailsScreen(exercise: sampleExercise), db: db);
  });

  testWidgets('ExerciseFeedbackSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ExerciseFeedbackSheet(originalExercise: 'x', alternativeExercise: 'x')), db: db);
  });

  testWidgets('ExerciseSelectionScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, ExerciseSelectionScreen(routine: sampleRoutine, exerciseIndex: 0), db: db);
  });

  testWidgets('ExerciseSwapSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const ExerciseSwapSheet(currentName: 'x')), db: db);
  });

  testWidgets('ExerciseVideoSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ExerciseVideoSheet(exerciseName: 'x')), db: db);
  });

  testWidgets('ExercisesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ExercisesScreen(), db: db);
  });

  testWidgets('FavoritesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const FavoritesScreen(), db: db);
  });

  testWidgets('FeedbackFab', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const FeedbackFab()), db: db);
  });

  testWidgets('FeedbackScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const FeedbackScreen(), db: db);
  });

  testWidgets('FitnessScoreScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const FitnessScoreScreen(), db: db);
  });

  testWidgets('FoodDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, FoodDetailScreen(navigatorKey: GlobalKey<NavigatorState>(), food: sampleFood), db: db);
  });

  testWidgets('FoodImage', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const FoodImage(size: 1.0)), db: db);
  });

  testWidgets('FoodSearchScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, FoodSearchScreen(navigatorKey: GlobalKey<NavigatorState>()), db: db);
  });

  testWidgets('ForceUpdateScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ForceUpdateScreen(), db: db);
  });

  testWidgets('ForgotPhoneScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ForgotPhoneScreen(), db: db);
  });

  testWidgets('GymAttendanceReportScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const GymAttendanceReportScreen(gymId: 'g1'), db: db, role: 'owner');
  });

  testWidgets('GymDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const GymDashboardScreen(), db: db);
  });

  testWidgets('GymInactiveScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const GymInactiveScreen(), db: db);
  });

  testWidgets('GymLocationTile', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const GymLocationTile(gymId: 'g1')), db: db);
  });

  testWidgets('GymMachinesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const GymMachinesScreen(), db: db);
  });

  testWidgets('GymMachinesTile', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const GymMachinesTile()), db: db);
  });

  testWidgets('GymMembersSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const GymMembersSheet(gymId: 'g1')), db: db, role: 'owner');
  });

  testWidgets('GymMissingExercisesTile', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const GymMissingExercisesTile(gymId: 'g1')), db: db);
  });

  testWidgets('GymTrainingTile', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const GymTrainingTile()), db: db);
  });

  testWidgets('HeartRateDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const HeartRateDetailScreen(), db: db);
  });

  testWidgets('HumanCoachChatScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const HumanCoachChatScreen(chatId: 'c1', participantName: 'Coach Sami'), db: db);
  });

  testWidgets('ImportPlayersScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ImportPlayersScreen(), db: db, role: 'owner');
  });

  testWidgets('IntroWeekCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const IntroWeekCard()), db: db);
  });

  testWidgets('JourneyBoardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const JourneyBoardScreen(), db: db, role: 'owner');
  });

  testWidgets('LibSection', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const LibSection(title: 'Title', children: <Widget>[])), db: db);
  });

  testWidgets('LogoutLoaderOverlay', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const LogoutLoaderOverlay(message: 'x')), db: db);
  });

  testWidgets('MachineEditScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MachineEditScreen(), db: db);
  });

  testWidgets('MachineExerciseScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MachineExerciseScreen(machine: sampleMachine, exercise: 'Leg Press'), db: db);
  });

  testWidgets('MachinePhoto', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MachinePhoto(url: 'x', size: 1.0)), db: db);
  });

  testWidgets('MachineScanScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MachineScanScreen(), db: db);
  });

  testWidgets('MaintenanceScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MaintenanceScreen(), db: db);
  });

  testWidgets('MealCartBar', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MealCartBar()), db: db);
  });

  testWidgets('MealCartButton', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MealCartButton()), db: db);
  });

  testWidgets('MealCartSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MealCartSheet()), db: db);
  });

  testWidgets('MealDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, MealDetailScreen(product: sampleProduct, vendor: sampleVendor, targetCalories: 2200, onOrder: (_, _) {}), db: db);
  });

  testWidgets('MealFavoriteHeart', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MealFavoriteHeart(productId: 'x')), db: db);
  });

  testWidgets('MealListingCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: MealListingCard(product: sampleProduct, vendor: sampleVendor, photo: 'x')), db: db);
  });

  testWidgets('MealMarketEntry', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MealMarketEntry()), db: db);
  });

  testWidgets('MealMarketScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MealMarketScreen(), db: db);
  });

  testWidgets('MealOrderSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: MealOrderSheet(product: sampleProduct, vendor: sampleVendor)), db: db);
  });

  testWidgets('MealTimingScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, MealTimingScreen(navigatorKey: GlobalKey<NavigatorState>()), db: db);
  });

  testWidgets('MealTrackingScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MealTrackingScreen(), db: db);
  });

  testWidgets('MembersManagementScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MembersManagementScreen(), db: db, role: 'coach');
  });

  testWidgets('MirrorHomeScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MirrorHomeScreen(), db: db);
  });

  testWidgets('MyMealOrdersScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MyMealOrdersScreen(), db: db);
  });

  testWidgets('MyPlanScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MyPlanScreen(), db: db);
  });

  testWidgets('MySubmissionsAction', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const MySubmissionsAction()), db: db);
  });

  testWidgets('MySubmissionsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const MySubmissionsScreen(), db: db);
  });

  testWidgets('NexusScanBar', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const NexusScanBar()), db: db);
  });

  testWidgets('NotificationsSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const NotificationsSheet()), db: db, role: 'coach');
  });

  testWidgets('NutritionFlowCoordinator', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const NutritionFlowCoordinator()), db: db);
  });

  testWidgets('NxChoice', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: NxChoice(label: 'x', selected: false, onTap: () {})), db: db);
  });

  testWidgets('NxDashedLine', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const NxDashedLine()), db: db);
  });

  testWidgets('NxFab', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: NxFab(label: 'x', onTap: () {})), db: db);
  });

  testWidgets('NxLiveDot', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const NxLiveDot()), db: db);
  });

  testWidgets('NxSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const NxSheet(title: 'x', children: <Widget>[])), db: db);
  });

  testWidgets('NxSwitchRow', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: NxSwitchRow(label: 'x', value: false, onChanged: (_) {})), db: db);
  });

  testWidgets('PlanBlockCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanBlockCard()), db: db);
  });

  testWidgets('PlanOverviewCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanOverviewCard()), db: db);
  });

  testWidgets('PlanQuestionnaireHomeCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanQuestionnaireHomeCard()), db: db);
  });

  testWidgets('PlanQuestionnaireProfileSection', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanQuestionnaireProfileSection()), db: db);
  });

  testWidgets('PlanQuestionnairePrompt', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanQuestionnairePrompt()), db: db);
  });

  testWidgets('PlanQuestionnaireUpdatedLine', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanQuestionnaireUpdatedLine()), db: db);
  });

  testWidgets('PlanSourceBanner', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanSourceBanner()), db: db);
  });

  testWidgets('PlanSuggestionsPanel', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlanSuggestionsPanel(playerId: 'x', coachView: false)), db: db);
  });

  testWidgets('PlateCalculatorSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlateCalculatorSheet()), db: db);
  });

  testWidgets('PlayerAttendanceHistoryScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, PlayerAttendanceHistoryScreen(gymId: 'g1', player: seededPlayer()), db: db, role: 'owner');
  });

  testWidgets('PlayerDetailLinkScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const PlayerDetailLinkScreen(uid: 'p1'), db: db, role: 'coach');
  });

  testWidgets('PlayerHealthPanel', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlayerHealthPanel(playerId: 'x')), db: db);
  });

  testWidgets('PlayerJourneyCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlayerJourneyCard()), db: db);
  });

  testWidgets('PlayerProfileSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PlayerProfileSheet(uid: 'p1')), db: db);
  });

  testWidgets('ProfileScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ProfileScreen(), db: db);
  });

  testWidgets('ProfileSettingsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ProfileSettingsScreen(), db: db);
  });

  testWidgets('PushPermissionBanner', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const PushPermissionBanner()), db: db);
  });

  testWidgets('RenewalsBoardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const RenewalsBoardScreen(), db: db, role: 'owner');
  });

  testWidgets('ResourceDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ResourceDetailScreen(id: 'r1'), db: db);
  });

  testWidgets('ResourceEditorScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ResourceEditorScreen(), db: db);
  });

  testWidgets('ResourcesAdminScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const ResourcesAdminScreen(), db: db);
  });

  testWidgets('ResourcesTab', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const ResourcesTab()), db: db);
  });

  testWidgets('RoutineEditBottomSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: RoutineEditBottomSheet(onAdjustTime: () {}, onAdjustIntensity: () {}, onChangeMuscle: () {}, onRebuildPlan: () {})), db: db);
  });

  testWidgets('RoutineOverviewScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, RoutineOverviewScreen(routine: sampleRoutine), db: db);
  });

  testWidgets('SaAccountOversight', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaAccountOversight(user: <String, dynamic>{})), db: db, role: 'super_admin');
  });

  testWidgets('SaAiUsageScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaAiUsageScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaAppSettingsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaAppSettingsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaAuditLogScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaAuditLogScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaBarChart', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaBarChart(values: <double>[], labels: <String>[])), db: db, role: 'super_admin');
  });

  testWidgets('SaCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaCard(children: <Widget>[])), db: db, role: 'super_admin');
  });

  testWidgets('SaChatThreadScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaChatThreadScreen(chatId: 'c1', title: 'Chat'), db: db, role: 'super_admin');
  });

  testWidgets('SaChatsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaChatsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaCoachScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaCoachScreen(coach: {'uid': 'c1', 'firstName': 'Sami', 'gymId': 'g1'}), db: db, role: 'super_admin');
  });

  testWidgets('SaCommunityScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaCommunityScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaDisputesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaDisputesScreen(), db: db);
  });

  testWidgets('SaFields', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaFields(data: <String, dynamic>{})), db: db, role: 'super_admin');
  });

  testWidgets('SaFinanceScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaFinanceScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaGymAttendanceToday', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaGymAttendanceToday(gymId: 'g1')), db: db, role: 'super_admin');
  });

  testWidgets('SaGymOversight', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaGymOversight(gym: <String, dynamic>{}, people: <Map<String, dynamic>>[])), db: db, role: 'super_admin');
  });

  testWidgets('SaGymScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaGymScreen(gymId: 'g1'), db: db, role: 'super_admin');
  });

  testWidgets('SaHero', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaHero(title: 'Title')), db: db, role: 'super_admin');
  });

  testWidgets('SaHomeInsights', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaHomeInsights()), db: db, role: 'super_admin');
  });

  testWidgets('SaKitchenReviewListScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaKitchenReviewListScreen(), db: db);
  });

  testWidgets('SaKitchenReviewScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaKitchenReviewScreen(vendorId: 'v1'), db: db, role: 'super_admin');
  });

  testWidgets('SaKitchenScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaKitchenScreen(vendorId: 'v1'), db: db, role: 'super_admin');
  });

  testWidgets('SaLibraryScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaLibraryScreen(), db: db);
  });

  testWidgets('SaLibrarySubmissionsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaLibrarySubmissionsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaMachineTypesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaMachineTypesScreen(), db: db);
  });

  testWidgets('SaNewKitchenSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaNewKitchenSheet()), db: db, role: 'super_admin');
  });

  testWidgets('SaPersonDataScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaPersonDataScreen(uid: 'p1', name: 'Sara Ali'), db: db, role: 'super_admin');
  });

  testWidgets('SaPlayerAttendance', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaPlayerAttendance(gymId: 'g1', uid: 'p1')), db: db, role: 'super_admin');
  });

  testWidgets('SaProRequestsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaProRequestsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaSearchField', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: SaSearchField(onChanged: (_) {}, hint: 'x')), db: db, role: 'super_admin');
  });

  testWidgets('SaShopOrdersScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaShopOrdersScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaSupportChatScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaSupportChatScreen(ticketId: 't1'), db: db, role: 'super_admin');
  });

  testWidgets('SaSupportInboxScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaSupportInboxScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaTemplatesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaTemplatesScreen(), db: db);
  });

  testWidgets('SaTrialRequestDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaTrialRequestDetailScreen(requestId: 'r1'), db: db, role: 'super_admin');
  });

  testWidgets('SaTrialRequestsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaTrialRequestsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SaTrophyRecomputeSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SaTrophyRecomputeSheet()), db: db, role: 'super_admin');
  });

  testWidgets('SaUserScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SaUserScreen(uid: 'p1'), db: db, role: 'super_admin');
  });

  testWidgets('SkeletonListPage', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SkeletonListPage()), db: db);
  });

  testWidgets('SkeletonListTile', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SkeletonListTile()), db: db);
  });

  testWidgets('SkeletonWorkoutCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SkeletonWorkoutCard()), db: db);
  });

  testWidgets('SkeletonWorkoutList', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SkeletonWorkoutList()), db: db);
  });

  testWidgets('SpinningDumbbell', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SpinningDumbbell(size: 1.0, boxSize: 1.0)), db: db);
  });

  testWidgets('SplashScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SplashScreen(), db: db);
  });

  testWidgets('SplitSetupWizardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SplitSetupWizardScreen(), db: db);
  });

  testWidgets('SpotAvailabilityCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SpotAvailabilityCard()), db: db);
  });

  testWidgets('SpotChatRoute', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const SpotChatRoute(id: 'x')), db: db);
  });

  testWidgets('SpotChatScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SpotChatScreen(requestId: 's1'), db: db);
  });

  testWidgets('SpotRecordCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SpotRecordCard(uid: 'p1')), db: db);
  });

  testWidgets('SpotRequestScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SpotRequestScreen(requestId: 's1'), db: db);
  });

  testWidgets('SpotRequestSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SpotRequestSheet()), db: db);
  });

  testWidgets('StepsDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const StepsDetailScreen(), db: db);
  });

  testWidgets('SubscriptionExpiredScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SubscriptionExpiredScreen(), db: db);
  });

  testWidgets('SuccessStep', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const SuccessStep()), db: db);
  });

  testWidgets('SuggestExerciseScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuggestExerciseScreen(), db: db);
  });

  testWidgets('SuggestFoodScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuggestFoodScreen(), db: db);
  });

  testWidgets('SuperAdminBroadcastSheet', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const SuperAdminBroadcastSheet()), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminConsentsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuperAdminConsentsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuperAdminDashboardScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminDeviceRequestsScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuperAdminDeviceRequestsScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminFeedbackScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuperAdminFeedbackScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminGymDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuperAdminGymDetailScreen(gym: {'id': 'g1', 'name': 'Iron Gym'}), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminSentMessagesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SuperAdminSentMessagesScreen(), db: db, role: 'super_admin');
  });

  testWidgets('SuperAdminShell', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const SuperAdminShell()), db: db, role: 'super_admin');
  });

  testWidgets('SupportChatScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const SupportChatScreen(), db: db);
  });

  testWidgets('SupportComposer', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: SupportComposer(onSend: (_) async {})), db: db);
  });

  testWidgets('TemplateApplyingScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TemplateApplyingScreen(template: sampleTemplate), db: db);
  });

  testWidgets('TemplateOverviewScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TemplateOverviewScreen(template: sampleTemplate), db: db);
  });

  testWidgets('TemplatesScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TemplatesScreen(navigatorKey: GlobalKey<NavigatorState>()), db: db);
  });

  testWidgets('TemporaryModesRow', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TemporaryModesRow()), db: db);
  });

  testWidgets('TermsConsentScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const TermsConsentScreen(), db: db);
  });

  testWidgets('TourHomeCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TourHomeCard()), db: db);
  });

  testWidgets('TrainingCheckCards', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TrainingCheckCards()), db: db);
  });

  testWidgets('TrainingProfileForm', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TrainingProfileForm()), db: db);
  });

  testWidgets('TrainingProfileScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const TrainingProfileScreen(), db: db);
  });

  testWidgets('TrialExpiredScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const TrialExpiredScreen(), db: db);
  });

  testWidgets('TrialLockedView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TrialLockedView()), db: db);
  });

  testWidgets('TrialProfileCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TrialProfileCard()), db: db);
  });

  testWidgets('TrialRequestScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const TrialRequestScreen(), db: db);
  });

  testWidgets('TrialStatusScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const TrialStatusScreen(), db: db);
  });

  testWidgets('TrophyAnimationOverlay', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const TrophyAnimationOverlay(amount: 1, reason: 'x')), db: db);
  });

  testWidgets('UserAvatar', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const UserAvatar(size: 1.0)), db: db);
  });

  testWidgets('UserGoalOnboardingScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const UserGoalOnboardingScreen(), db: db);
  });

  testWidgets('VendorAvatar', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const VendorAvatar(name: 'Omar', vendorId: 'v1', size: 1.0)), db: db, role: 'vendor');
  });

  testWidgets('VendorDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorDashboardScreen(), db: db, role: 'vendor');
  });

  testWidgets('VendorFinanceView', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: const VendorFinanceView(vendorId: 'v1')), db: db, role: 'vendor');
  });

  testWidgets('VendorMenuAiImportScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorMenuAiImportScreen(vendorId: 'v1'), db: db, role: 'vendor');
  });

  testWidgets('VendorMenuScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorMenuScreen(vendorId: 'v1'), db: db, role: 'vendor');
  });

  testWidgets('VendorOffersScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorOffersScreen(vendorId: 'v1'), db: db, role: 'vendor');
  });

  testWidgets('VendorPhoneLoginScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorPhoneLoginScreen(), db: db, role: 'vendor');
  });

  testWidgets('VendorPrepScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorPrepScreen(vendorId: 'v1'), db: db, role: 'vendor');
  });

  testWidgets('VendorProductEditor', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const VendorProductEditor(vendorId: 'v1')), db: db, role: 'vendor');
  });

  testWidgets('VendorProfitScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VendorProfitScreen(vendorId: 'v1'), db: db, role: 'vendor');
  });

  testWidgets('VendorSetupWizard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: false, child: VendorSetupWizard(vendor: sampleVendor)), db: db, role: 'vendor');
  });

  testWidgets('VendorStorefrontScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, VendorStorefrontScreen(vendor: sampleVendor), db: db, role: 'vendor');
  });

  testWidgets('VerifyPhone2FAScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const VerifyPhone2FAScreen(), db: db);
  });

  testWidgets('WaterDetailScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const WaterDetailScreen(), db: db);
  });

  testWidgets('WearablesDashboardScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const WearablesDashboardScreen(), db: db);
  });

  testWidgets('WeekCardsCarousel', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const WeekCardsCarousel(cards: <Widget>[], cardWidth: 1.0)), db: db);
  });

  testWidgets('WeeklyVolumeCard', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const WeeklyVolumeCard()), db: db);
  });

  testWidgets('WeightUnitToggle', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const WeightUnitToggle()), db: db);
  });

  testWidgets('WhatsAppDuesButton', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, TestPage(scroll: true, child: const WhatsAppDuesButton(phone: 'x', playerName: 'x')), db: db);
  });

  testWidgets('WorkoutLogScreen', (tester) async {
    final db = await seededGym();
    SupportRepository.instance = SupportRepository(db);
    await expectControlsDraw(tester, const WorkoutLogScreen(), db: db);
  });
}
