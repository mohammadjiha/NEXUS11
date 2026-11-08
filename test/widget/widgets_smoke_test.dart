// Widgets that screens are built from (panels, sheets, cards, tiles) shown
// on their own, on a signed-in account of the role that uses them, in a gym
// with people in it (Firestore and Auth are fakes). Each must build and lay out without throwing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/design/nexus_components.dart';
import 'package:nexus/src/core/units/weight_unit.dart';
import 'package:nexus/src/core/widgets/ad_banner_widget.dart';
import 'package:nexus/src/core/widgets/ad_native_widget.dart';
import 'package:nexus/src/core/widgets/app_back_button.dart';
import 'package:nexus/src/core/widgets/logout_loader.dart';
import 'package:nexus/src/core/widgets/push_permission_banner.dart';
import 'package:nexus/src/core/widgets/skeleton.dart';
import 'package:nexus/src/core/widgets/spinning_dumbbell.dart';
import 'package:nexus/src/core/widgets/whatsapp_dues_button.dart';
import 'package:nexus/src/features/achievements/presentation/achievements_section.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_more_view.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_notifications_view.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_players_view.dart';
import 'package:nexus/src/features/admin/presentation/views/admin_subscription_plans_view.dart';
import 'package:nexus/src/features/admin/presentation/widgets/gym_members_sheet.dart';
import 'package:nexus/src/features/app_tour/app_tour_gate.dart';
import 'package:nexus/src/features/buddy/presentation/buddy_card.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_messages_view.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_notifications_view.dart';
import 'package:nexus/src/features/coach/presentation/screens/coach_players_view.dart';
import 'package:nexus/src/features/coach/presentation/screens/members_management_screen.dart';
import 'package:nexus/src/features/coach/presentation/screens/notifications_sheet.dart';
import 'package:nexus/src/features/coach/presentation/widgets/coach_player_training_tab.dart';
import 'package:nexus/src/features/coach/presentation/widgets/coach_priority_list.dart';
import 'package:nexus/src/features/coaching/presentation/widgets/chat_attachments.dart';
import 'package:nexus/src/features/community/presentation/widgets/player_profile_sheet.dart';
import 'package:nexus/src/features/feedback/presentation/feedback_fab.dart';
import 'package:nexus/src/features/gamification/presentation/widgets/trophy_animation_dialog.dart';
import 'package:nexus/src/features/journey/journey_widgets.dart';
import 'package:nexus/src/features/library_submissions/presentation/my_submissions_screen.dart';
import 'package:nexus/src/features/library_submissions/presentation/widgets/lib_form.dart';
import 'package:nexus/src/features/machines/presentation/gym_machines_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_exercise_screen.dart';
import 'package:nexus/src/features/machines/presentation/nexus_scan_bar.dart';
import 'package:nexus/src/features/meal_vendors/presentation/providers/meal_favorites_provider.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/meal_market_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_screen.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_setup_wizard.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/meal_cart.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/meal_market_entry.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/vendor_avatar.dart';
import 'package:nexus/src/features/meal_vendors/presentation/widgets/vendor_finance.dart';
import 'package:nexus/src/features/nutrition/presentation/screens/nutrition_flow_coordinator.dart';
import 'package:nexus/src/features/nutrition/providers/food_image_provider.dart';
import 'package:nexus/src/features/payment/presentation/screens/payment_checkout_step.dart';
import 'package:nexus/src/features/payment/presentation/screens/payment_success_step.dart';
import 'package:nexus/src/features/profile/data/avatar_catalog.dart';
import 'package:nexus/src/features/profile/presentation/widgets/body_data_sheet.dart';
import 'package:nexus/src/features/profile/presentation/widgets/body_data_status.dart';
import 'package:nexus/src/features/resources/presentation/screens/resources_tab.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/ai_coach_flow_coordinator.dart';
import 'package:nexus/src/features/smart_workout/presentation/screens/gym_training_screen.dart';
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
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_charts.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_data_views.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_gym_oversight.dart';
import 'package:nexus/src/features/super_admin/presentation/oversight/sa_home_insights.dart';
import 'package:nexus/src/features/super_admin/presentation/screens/super_admin_dashboard_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_attendance.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_kitchen_screen.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_trophy_recompute_sheet.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/sa_ui.dart';
import 'package:nexus/src/features/super_admin/presentation/shell/super_admin_shell.dart';
import 'package:nexus/src/features/support/support_chat.dart';
import 'package:nexus/src/features/trial/presentation/trial_gate.dart';
import 'package:nexus/src/features/trial/presentation/trial_profile_card.dart';

import 'helpers/open_screen.dart';
import 'helpers/sample_models.dart';
import 'helpers/seeded_gym.dart';

void main() {
  testWidgets('NxSheet builds', (tester) async {
    await openWidget(tester, const NxSheet(title: 'x', children: <Widget>[]), db: await seededGym());
  });

  testWidgets('NxChoice builds', (tester) async {
    await openWidget(tester, NxChoice(label: 'x', selected: false, onTap: () {}), db: await seededGym());
  });

  testWidgets('NxSwitchRow builds', (tester) async {
    await openWidget(tester, NxSwitchRow(label: 'x', value: false, onChanged: (_) {}), db: await seededGym());
  });

  testWidgets('NxFab builds', (tester) async {
    await openWidget(tester, NxFab(label: 'x', onTap: () {}), db: await seededGym());
  });

  testWidgets('NxDashedLine builds', (tester) async {
    await openWidget(tester, const NxDashedLine(), db: await seededGym());
  });

  testWidgets('NxLiveDot builds', (tester) async {
    await openWidget(tester, const NxLiveDot(), db: await seededGym());
  });

  testWidgets('WeightUnitToggle builds', (tester) async {
    await openWidget(tester, const WeightUnitToggle(), db: await seededGym());
  });

  testWidgets('AdBannerWidget builds', (tester) async {
    await openWidget(tester, const AdBannerWidget(), db: await seededGym());
  });

  testWidgets('AdNativeWidget builds', (tester) async {
    await openWidget(tester, const AdNativeWidget(), db: await seededGym());
  });

  testWidgets('AppBackButton builds', (tester) async {
    await openWidget(tester, const AppBackButton(), db: await seededGym());
  });

  testWidgets('LogoutLoaderOverlay builds', (tester) async {
    await openWidget(tester, const LogoutLoaderOverlay(message: 'x'), db: await seededGym());
  });

  testWidgets('PushPermissionBanner builds', (tester) async {
    await openWidget(tester, const PushPermissionBanner(), db: await seededGym());
  });

  testWidgets('SkeletonWorkoutCard builds', (tester) async {
    await openWidget(tester, const SkeletonWorkoutCard(), db: await seededGym());
  });

  testWidgets('SkeletonWorkoutList builds', (tester) async {
    await openWidget(tester, const SkeletonWorkoutList(), db: await seededGym());
  });

  testWidgets('SkeletonListTile builds', (tester) async {
    await openWidget(tester, const SkeletonListTile(), db: await seededGym());
  });

  testWidgets('SkeletonListPage builds', (tester) async {
    await openWidget(tester, const SkeletonListPage(), db: await seededGym());
  });

  testWidgets('SpinningDumbbell builds', (tester) async {
    await openWidget(tester, const SpinningDumbbell(size: 1.0, boxSize: 1.0), db: await seededGym());
  });

  testWidgets('WhatsAppDuesButton builds', (tester) async {
    await openWidget(tester, const WhatsAppDuesButton(phone: 'x', playerName: 'x'), db: await seededGym());
  });

  testWidgets('AchievementsSummaryCard builds', (tester) async {
    await openWidget(tester, const AchievementsSummaryCard(), db: await seededGym());
  });

  testWidgets('AchievementsSection builds', (tester) async {
    await openWidget(tester, const AchievementsSection(), db: await seededGym());
  });

  testWidgets('AdminMoreView builds', (tester) async {
    await openWidget(tester, const AdminMoreView(), db: await seededGym(), scroll: false, role: 'owner');
  });

  testWidgets('AdminNotificationsView builds', (tester) async {
    await openWidget(tester, const AdminNotificationsView(), db: await seededGym(), scroll: false, role: 'owner');
  });

  testWidgets('AdminPlayersView builds', (tester) async {
    await openWidget(tester, const AdminPlayersView(), db: await seededGym(), scroll: false, role: 'owner');
  });

  testWidgets('AdminSubscriptionPlansView builds', (tester) async {
    await openWidget(tester, const AdminSubscriptionPlansView(gymId: 'g1'), db: await seededGym(), scroll: false, role: 'owner');
  });

  testWidgets('GymMembersSheet builds', (tester) async {
    await openWidget(tester, const GymMembersSheet(gymId: 'g1'), db: await seededGym(), scroll: false, role: 'owner');
  });

  testWidgets('AppTourGate builds', (tester) async {
    await openWidget(tester, const AppTourGate(), db: await seededGym());
  });

  testWidgets('TourHomeCard builds', (tester) async {
    await openWidget(tester, const TourHomeCard(), db: await seededGym());
  });

  testWidgets('BuddyCard builds', (tester) async {
    await openWidget(tester, const BuddyCard(), db: await seededGym());
  });

  testWidgets('CoachMessagesView builds', (tester) async {
    await openWidget(tester, const CoachMessagesView(), db: await seededGym(), scroll: false, role: 'coach');
  });

  testWidgets('CoachNotificationsView builds', (tester) async {
    await openWidget(tester, const CoachNotificationsView(), db: await seededGym(), scroll: false, role: 'coach');
  });

  testWidgets('CoachPlayersView builds', (tester) async {
    await openWidget(tester, const CoachPlayersView(), db: await seededGym(), scroll: false, role: 'coach');
  });

  testWidgets('AddPlayerForm builds', (tester) async {
    await openWidget(tester, const AddPlayerForm(), db: await seededGym(), role: 'coach');
  });

  testWidgets('NotificationsSheet builds', (tester) async {
    await openWidget(tester, const NotificationsSheet(), db: await seededGym(), role: 'coach');
  });

  testWidgets('CoachPlayerTrainingTab builds', (tester) async {
    await openWidget(tester, CoachPlayerTrainingTab(player: samplePlayer), db: await seededGym(), role: 'coach');
  });

  testWidgets('CoachPriorityList builds', (tester) async {
    await openWidget(tester, const CoachPriorityList(), db: await seededGym(), role: 'coach');
  });

  testWidgets('ChatVideoCard builds', (tester) async {
    await openWidget(tester, const ChatVideoCard(exerciseName: 'x'), db: await seededGym());
  });

  testWidgets('ChatScoreCard builds', (tester) async {
    await openWidget(tester, const ChatScoreCard(), db: await seededGym());
  });

  testWidgets('ChatNewPlanCard builds', (tester) async {
    await openWidget(tester, ChatNewPlanCard(onTap: () {}), db: await seededGym());
  });

  testWidgets('ChatActionNote builds', (tester) async {
    await openWidget(tester, const ChatActionNote(text: 'x'), db: await seededGym());
  });

  testWidgets('PlayerProfileSheet builds', (tester) async {
    await openWidget(tester, const PlayerProfileSheet(uid: 'p1'), db: await seededGym());
  });

  testWidgets('FeedbackFab builds', (tester) async {
    await openWidget(tester, const FeedbackFab(), db: await seededGym());
  });

  testWidgets('TrophyAnimationOverlay builds', (tester) async {
    await openWidget(tester, const TrophyAnimationOverlay(amount: 1, reason: 'x'), db: await seededGym());
  });

  testWidgets('CoachJourneyCard builds', (tester) async {
    await openWidget(tester, CoachJourneyCard(player: samplePlayer), db: await seededGym());
  });

  testWidgets('PlayerJourneyCard builds', (tester) async {
    await openWidget(tester, const PlayerJourneyCard(), db: await seededGym());
  });

  testWidgets('MySubmissionsAction builds', (tester) async {
    await openWidget(tester, const MySubmissionsAction(), db: await seededGym());
  });

  testWidgets('LibSection builds', (tester) async {
    await openWidget(tester, const LibSection(title: 'Title', children: <Widget>[]), db: await seededGym());
  });

  testWidgets('GymMachinesTile builds', (tester) async {
    await openWidget(tester, const GymMachinesTile(), db: await seededGym());
  });

  testWidgets('MachinePhoto builds', (tester) async {
    await openWidget(tester, const MachinePhoto(url: 'x', size: 1.0), db: await seededGym());
  });

  testWidgets('CoachVideoPlayer builds', (tester) async {
    await openWidget(tester, const CoachVideoPlayer(url: 'x'), db: await seededGym());
  });

  testWidgets('NexusScanBar builds', (tester) async {
    await openWidget(tester, const NexusScanBar(), db: await seededGym());
  });

  testWidgets('MealFavoriteHeart builds', (tester) async {
    await openWidget(tester, const MealFavoriteHeart(productId: 'x'), db: await seededGym());
  });

  testWidgets('MealListingCard builds', (tester) async {
    await openWidget(tester, MealListingCard(product: sampleProduct, vendor: sampleVendor, photo: 'x'), db: await seededGym());
  });

  testWidgets('MealOrderSheet builds', (tester) async {
    await openWidget(tester, MealOrderSheet(product: sampleProduct, vendor: sampleVendor), db: await seededGym());
  });

  testWidgets('VendorProductEditor builds', (tester) async {
    await openWidget(tester, const VendorProductEditor(vendorId: 'v1'), db: await seededGym(), role: 'vendor');
  });

  testWidgets('VendorSetupWizard builds', (tester) async {
    await openWidget(tester, VendorSetupWizard(vendor: sampleVendor), db: await seededGym(), scroll: false, role: 'vendor');
  });

  testWidgets('MealCartButton builds', (tester) async {
    await openWidget(tester, const MealCartButton(), db: await seededGym());
  });

  testWidgets('MealCartBar builds', (tester) async {
    await openWidget(tester, const MealCartBar(), db: await seededGym());
  });

  testWidgets('MealCartSheet builds', (tester) async {
    await openWidget(tester, const MealCartSheet(), db: await seededGym());
  });

  testWidgets('MealMarketEntry builds', (tester) async {
    await openWidget(tester, const MealMarketEntry(), db: await seededGym());
  });

  testWidgets('VendorAvatar builds', (tester) async {
    await openWidget(tester, const VendorAvatar(name: 'Omar', vendorId: 'v1', size: 1.0), db: await seededGym(), role: 'vendor');
  });

  testWidgets('VendorFinanceView builds', (tester) async {
    await openWidget(tester, const VendorFinanceView(vendorId: 'v1'), db: await seededGym(), scroll: false, role: 'vendor');
  });

  testWidgets('NutritionFlowCoordinator builds', (tester) async {
    await openWidget(tester, const NutritionFlowCoordinator(), db: await seededGym(), scroll: false);
  });

  testWidgets('FoodImage builds', (tester) async {
    await openWidget(tester, const FoodImage(size: 1.0), db: await seededGym());
  });

  testWidgets('CheckoutStep builds', (tester) async {
    await openWidget(tester, CheckoutStep(onBack: () {}, onNext: () {}), db: await seededGym());
  });

  testWidgets('SuccessStep builds', (tester) async {
    await openWidget(tester, const SuccessStep(), db: await seededGym(), scroll: false);
  });

  testWidgets('UserAvatar builds', (tester) async {
    await openWidget(tester, const UserAvatar(size: 1.0), db: await seededGym());
  });

  testWidgets('BodyDataSheet builds', (tester) async {
    await openWidget(tester, const BodyDataSheet(), db: await seededGym());
  });

  testWidgets('BodyDataStatusPill builds', (tester) async {
    await openWidget(tester, BodyDataStatusPill(player: samplePlayer), db: await seededGym());
  });

  testWidgets('BodyDataSummaryRow builds', (tester) async {
    await openWidget(tester, BodyDataSummaryRow(player: samplePlayer), db: await seededGym());
  });

  testWidgets('ResourcesTab builds', (tester) async {
    await openWidget(tester, const ResourcesTab(), db: await seededGym());
  });

  testWidgets('AiCoachFlowCoordinator builds', (tester) async {
    await openWidget(tester, const AiCoachFlowCoordinator(), db: await seededGym(), scroll: false);
  });

  testWidgets('GymTrainingTile builds', (tester) async {
    await openWidget(tester, const GymTrainingTile(), db: await seededGym());
  });

  testWidgets('AiTextBody builds', (tester) async {
    await openWidget(tester, const AiTextBody(title: 'Title', kind: 'x', facts: <String, dynamic>{}, fallback: 'x'), db: await seededGym());
  });

  testWidgets('ExcludedExercisesSheet builds', (tester) async {
    await openWidget(tester, const ExcludedExercisesSheet(), db: await seededGym());
  });

  testWidgets('ExerciseFeedbackSheet builds', (tester) async {
    await openWidget(tester, const ExerciseFeedbackSheet(originalExercise: 'x', alternativeExercise: 'x'), db: await seededGym());
  });

  testWidgets('ExerciseSwapSheet builds', (tester) async {
    await openWidget(tester, const ExerciseSwapSheet(currentName: 'x'), db: await seededGym(), scroll: false);
  });

  testWidgets('ExerciseVideoSheet builds', (tester) async {
    await openWidget(tester, const ExerciseVideoSheet(exerciseName: 'x'), db: await seededGym());
  });

  testWidgets('GymMissingExercisesTile builds', (tester) async {
    await openWidget(tester, const GymMissingExercisesTile(gymId: 'g1'), db: await seededGym());
  });

  testWidgets('IntroWeekCard builds', (tester) async {
    await openWidget(tester, const IntroWeekCard(), db: await seededGym());
  });

  testWidgets('PlanBlockCard builds', (tester) async {
    await openWidget(tester, const PlanBlockCard(), db: await seededGym());
  });

  testWidgets('PlanOverviewCard builds', (tester) async {
    await openWidget(tester, const PlanOverviewCard(), db: await seededGym());
  });

  testWidgets('PlanQuestionnairePrompt builds', (tester) async {
    await openWidget(tester, const PlanQuestionnairePrompt(), db: await seededGym());
  });

  testWidgets('PlanQuestionnaireHomeCard builds', (tester) async {
    await openWidget(tester, const PlanQuestionnaireHomeCard(), db: await seededGym());
  });

  testWidgets('PlanQuestionnaireProfileSection builds', (tester) async {
    await openWidget(tester, const PlanQuestionnaireProfileSection(), db: await seededGym());
  });

  testWidgets('PlanQuestionnaireUpdatedLine builds', (tester) async {
    await openWidget(tester, const PlanQuestionnaireUpdatedLine(), db: await seededGym());
  });

  testWidgets('PlanSourceBanner builds', (tester) async {
    await openWidget(tester, const PlanSourceBanner(), db: await seededGym());
  });

  testWidgets('PlanSuggestionsPanel builds', (tester) async {
    await openWidget(tester, const PlanSuggestionsPanel(playerId: 'x', coachView: false), db: await seededGym());
  });

  testWidgets('PlateCalculatorSheet builds', (tester) async {
    await openWidget(tester, const PlateCalculatorSheet(), db: await seededGym());
  });

  testWidgets('PlayerHealthPanel builds', (tester) async {
    await openWidget(tester, const PlayerHealthPanel(playerId: 'x'), db: await seededGym());
  });

  testWidgets('RoutineEditBottomSheet builds', (tester) async {
    await openWidget(tester, RoutineEditBottomSheet(onAdjustTime: () {}, onAdjustIntensity: () {}, onChangeMuscle: () {}, onRebuildPlan: () {}), db: await seededGym());
  });

  testWidgets('TemporaryModesRow builds', (tester) async {
    await openWidget(tester, const TemporaryModesRow(), db: await seededGym());
  });

  testWidgets('TrainingCheckCards builds', (tester) async {
    await openWidget(tester, const TrainingCheckCards(), db: await seededGym());
  });

  testWidgets('TrainingProfileForm builds', (tester) async {
    await openWidget(tester, const TrainingProfileForm(), db: await seededGym());
  });

  testWidgets('WeekCardsCarousel builds', (tester) async {
    await openWidget(tester, const WeekCardsCarousel(cards: <Widget>[], cardWidth: 1.0), db: await seededGym());
  });

  testWidgets('WeeklyVolumeCard builds', (tester) async {
    await openWidget(tester, const WeeklyVolumeCard(), db: await seededGym());
  });

  testWidgets('AutoAttendanceCard builds', (tester) async {
    await openWidget(tester, const AutoAttendanceCard(), db: await seededGym());
  });

  testWidgets('SpotRecordCard builds', (tester) async {
    await openWidget(tester, const SpotRecordCard(uid: 'p1'), db: await seededGym());
  });

  testWidgets('SpotChatRoute builds', (tester) async {
    await openWidget(tester, const SpotChatRoute(id: 'x'), db: await seededGym(), scroll: false);
  });

  testWidgets('SpotAvailabilityCard builds', (tester) async {
    await openWidget(tester, const SpotAvailabilityCard(), db: await seededGym());
  });

  testWidgets('SpotRequestSheet builds', (tester) async {
    await openWidget(tester, const SpotRequestSheet(), db: await seededGym());
  });

  testWidgets('GymLocationTile builds', (tester) async {
    await openWidget(tester, const GymLocationTile(gymId: 'g1'), db: await seededGym());
  });

  testWidgets('SaAccountOversight builds', (tester) async {
    await openWidget(tester, const SaAccountOversight(user: <String, dynamic>{}), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaBarChart builds', (tester) async {
    await openWidget(tester, const SaBarChart(values: <double>[], labels: <String>[]), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaFields builds', (tester) async {
    await openWidget(tester, const SaFields(data: <String, dynamic>{}), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaGymOversight builds', (tester) async {
    await openWidget(tester, const SaGymOversight(gym: <String, dynamic>{}, people: <Map<String, dynamic>>[]), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaHomeInsights builds', (tester) async {
    await openWidget(tester, const SaHomeInsights(), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SuperAdminBroadcastSheet builds', (tester) async {
    await openWidget(tester, const SuperAdminBroadcastSheet(), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaGymAttendanceToday builds', (tester) async {
    await openWidget(tester, const SaGymAttendanceToday(gymId: 'g1'), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaPlayerAttendance builds', (tester) async {
    await openWidget(tester, const SaPlayerAttendance(gymId: 'g1', uid: 'p1'), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaNewKitchenSheet builds', (tester) async {
    await openWidget(tester, const SaNewKitchenSheet(), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaTrophyRecomputeSheet builds', (tester) async {
    await openWidget(tester, const SaTrophyRecomputeSheet(), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaHero builds', (tester) async {
    await openWidget(tester, const SaHero(title: 'Title'), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaCard builds', (tester) async {
    await openWidget(tester, const SaCard(children: <Widget>[]), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SaSearchField builds', (tester) async {
    await openWidget(tester, SaSearchField(onChanged: (_) {}, hint: 'x'), db: await seededGym(), role: 'super_admin');
  });

  testWidgets('SuperAdminShell builds', (tester) async {
    await openWidget(tester, const SuperAdminShell(), db: await seededGym(), scroll: false, role: 'super_admin');
  });

  testWidgets('SupportComposer builds', (tester) async {
    await openWidget(tester, SupportComposer(onSend: (_) async {}), db: await seededGym());
  });

  testWidgets('TrialLockedView builds', (tester) async {
    await openWidget(tester, const TrialLockedView(), db: await seededGym());
  });

  testWidgets('TrialProfileCard builds', (tester) async {
    await openWidget(tester, const TrialProfileCard(), db: await seededGym());
  });

}
