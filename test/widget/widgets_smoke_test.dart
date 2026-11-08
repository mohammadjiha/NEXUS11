// Widgets that screens are built from (panels, sheets, cards, tiles) shown
// on their own, on a signed-in account with Firestore and Auth replaced by
// fakes. Each must build and lay out without throwing.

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
import 'package:nexus/src/features/machines/presentation/gym_machines_screen.dart';
import 'package:nexus/src/features/machines/presentation/machine_exercise_screen.dart';
import 'package:nexus/src/features/machines/presentation/nexus_scan_bar.dart';
import 'package:nexus/src/features/meal_vendors/presentation/providers/meal_favorites_provider.dart';
import 'package:nexus/src/features/meal_vendors/presentation/screens/vendor_menu_screen.dart';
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
import 'package:nexus/src/features/smart_workout/presentation/widgets/weekly_volume_card.dart';
import 'package:nexus/src/features/spotter/auto_attendance.dart';
import 'package:nexus/src/features/spotter/spot_chat_screen.dart';
import 'package:nexus/src/features/spotter/spotter_widgets.dart';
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
import 'package:nexus/src/features/user/models/user_model.dart';

import 'helpers/open_screen.dart';
import 'helpers/test_helpers.dart';

final UserModel _player = fakeUser(gymId: 'g1');

void main() {
  testWidgets('NxChoice builds', (tester) async {
    await openWidget(tester, NxChoice(label: 'x', selected: false, onTap: () {}));
  });

  testWidgets('NxSwitchRow builds', (tester) async {
    await openWidget(tester, NxSwitchRow(label: 'x', value: false, onChanged: (_) {}));
  });

  testWidgets('NxFab builds', (tester) async {
    await openWidget(tester, NxFab(label: 'x', onTap: () {}));
  });

  testWidgets('NxDashedLine builds', (tester) async {
    await openWidget(tester, const NxDashedLine());
  });

  testWidgets('NxLiveDot builds', (tester) async {
    await openWidget(tester, const NxLiveDot());
  });

  testWidgets('WeightUnitToggle builds', (tester) async {
    await openWidget(tester, const WeightUnitToggle());
  });

  testWidgets('AdBannerWidget builds', (tester) async {
    await openWidget(tester, const AdBannerWidget());
  });

  testWidgets('AdNativeWidget builds', (tester) async {
    await openWidget(tester, const AdNativeWidget());
  });

  testWidgets('AppBackButton builds', (tester) async {
    await openWidget(tester, const AppBackButton());
  });

  testWidgets('LogoutLoaderOverlay builds', (tester) async {
    await openWidget(tester, const LogoutLoaderOverlay(message: 'x'));
  });

  testWidgets('PushPermissionBanner builds', (tester) async {
    await openWidget(tester, const PushPermissionBanner());
  });

  testWidgets('SkeletonWorkoutCard builds', (tester) async {
    await openWidget(tester, const SkeletonWorkoutCard());
  });

  testWidgets('SkeletonWorkoutList builds', (tester) async {
    await openWidget(tester, const SkeletonWorkoutList());
  });

  testWidgets('SkeletonListTile builds', (tester) async {
    await openWidget(tester, const SkeletonListTile());
  });

  testWidgets('SkeletonListPage builds', (tester) async {
    await openWidget(tester, const SkeletonListPage());
  });

  testWidgets('SpinningDumbbell builds', (tester) async {
    await openWidget(tester, const SpinningDumbbell(size: 1.0, boxSize: 1.0));
  });

  testWidgets('AchievementsSummaryCard builds', (tester) async {
    await openWidget(tester, const AchievementsSummaryCard());
  });

  testWidgets('AchievementsSection builds', (tester) async {
    await openWidget(tester, const AchievementsSection());
  });

  testWidgets('AdminMoreView builds', (tester) async {
    await openWidget(tester, const AdminMoreView(), scroll: false);
  });

  testWidgets('AdminNotificationsView builds', (tester) async {
    await openWidget(tester, const AdminNotificationsView(), scroll: false);
  });

  testWidgets('AdminPlayersView builds', (tester) async {
    await openWidget(tester, const AdminPlayersView(), scroll: false);
  });

  testWidgets('AdminSubscriptionPlansView builds', (tester) async {
    await openWidget(tester, const AdminSubscriptionPlansView(gymId: 'g1'), scroll: false);
  });

  testWidgets('GymMembersSheet builds', (tester) async {
    await openWidget(tester, const GymMembersSheet(gymId: 'g1'), scroll: false);
  });

  testWidgets('AppTourGate builds', (tester) async {
    await openWidget(tester, const AppTourGate());
  });

  testWidgets('TourHomeCard builds', (tester) async {
    await openWidget(tester, const TourHomeCard());
  });

  testWidgets('BuddyCard builds', (tester) async {
    await openWidget(tester, const BuddyCard());
  });

  testWidgets('CoachMessagesView builds', (tester) async {
    await openWidget(tester, const CoachMessagesView(), scroll: false);
  });

  testWidgets('CoachNotificationsView builds', (tester) async {
    await openWidget(tester, const CoachNotificationsView(), scroll: false);
  });

  testWidgets('CoachPlayersView builds', (tester) async {
    await openWidget(tester, const CoachPlayersView(), scroll: false);
  });

  testWidgets('AddPlayerForm builds', (tester) async {
    await openWidget(tester, const AddPlayerForm());
  });

  testWidgets('NotificationsSheet builds', (tester) async {
    await openWidget(tester, const NotificationsSheet());
  });

  testWidgets('CoachPlayerTrainingTab builds', (tester) async {
    await openWidget(tester, CoachPlayerTrainingTab(player: _player));
  });

  testWidgets('CoachPriorityList builds', (tester) async {
    await openWidget(tester, const CoachPriorityList());
  });

  testWidgets('ChatVideoCard builds', (tester) async {
    await openWidget(tester, const ChatVideoCard(exerciseName: 'x'));
  });

  testWidgets('ChatScoreCard builds', (tester) async {
    await openWidget(tester, const ChatScoreCard());
  });

  testWidgets('ChatNewPlanCard builds', (tester) async {
    await openWidget(tester, ChatNewPlanCard(onTap: () {}));
  });

  testWidgets('ChatActionNote builds', (tester) async {
    await openWidget(tester, const ChatActionNote(text: 'x'));
  });

  testWidgets('PlayerProfileSheet builds', (tester) async {
    await openWidget(tester, const PlayerProfileSheet(uid: 'p1'));
  });

  testWidgets('FeedbackFab builds', (tester) async {
    await openWidget(tester, const FeedbackFab());
  });

  testWidgets('TrophyAnimationOverlay builds', (tester) async {
    await openWidget(tester, const TrophyAnimationOverlay(amount: 1, reason: 'x'));
  });

  testWidgets('CoachJourneyCard builds', (tester) async {
    await openWidget(tester, CoachJourneyCard(player: _player));
  });

  testWidgets('PlayerJourneyCard builds', (tester) async {
    await openWidget(tester, const PlayerJourneyCard());
  });

  testWidgets('MySubmissionsAction builds', (tester) async {
    await openWidget(tester, const MySubmissionsAction());
  });

  testWidgets('GymMachinesTile builds', (tester) async {
    await openWidget(tester, const GymMachinesTile());
  });

  testWidgets('MachinePhoto builds', (tester) async {
    await openWidget(tester, const MachinePhoto(url: 'x', size: 1.0));
  });

  testWidgets('CoachVideoPlayer builds', (tester) async {
    await openWidget(tester, const CoachVideoPlayer(url: 'x'));
  });

  testWidgets('NexusScanBar builds', (tester) async {
    await openWidget(tester, const NexusScanBar());
  });

  testWidgets('MealFavoriteHeart builds', (tester) async {
    await openWidget(tester, const MealFavoriteHeart(productId: 'x'));
  });

  testWidgets('VendorProductEditor builds', (tester) async {
    await openWidget(tester, const VendorProductEditor(vendorId: 'v1'));
  });

  testWidgets('MealCartButton builds', (tester) async {
    await openWidget(tester, const MealCartButton());
  });

  testWidgets('MealCartBar builds', (tester) async {
    await openWidget(tester, const MealCartBar());
  });

  testWidgets('MealCartSheet builds', (tester) async {
    await openWidget(tester, const MealCartSheet());
  });

  testWidgets('MealMarketEntry builds', (tester) async {
    await openWidget(tester, const MealMarketEntry());
  });

  testWidgets('VendorAvatar builds', (tester) async {
    await openWidget(tester, const VendorAvatar(name: 'Omar', vendorId: 'v1', size: 1.0));
  });

  testWidgets('VendorFinanceView builds', (tester) async {
    await openWidget(tester, const VendorFinanceView(vendorId: 'v1'), scroll: false);
  });

  testWidgets('NutritionFlowCoordinator builds', (tester) async {
    await openWidget(tester, const NutritionFlowCoordinator(), scroll: false);
  });

  testWidgets('FoodImage builds', (tester) async {
    await openWidget(tester, const FoodImage(size: 1.0));
  });

  testWidgets('CheckoutStep builds', (tester) async {
    await openWidget(tester, CheckoutStep(onBack: () {}, onNext: () {}));
  });

  testWidgets('SuccessStep builds', (tester) async {
    await openWidget(tester, const SuccessStep(), scroll: false);
  });

  testWidgets('UserAvatar builds', (tester) async {
    await openWidget(tester, const UserAvatar(size: 1.0));
  });

  testWidgets('BodyDataSheet builds', (tester) async {
    await openWidget(tester, const BodyDataSheet());
  });

  testWidgets('BodyDataStatusPill builds', (tester) async {
    await openWidget(tester, BodyDataStatusPill(player: _player));
  });

  testWidgets('BodyDataSummaryRow builds', (tester) async {
    await openWidget(tester, BodyDataSummaryRow(player: _player));
  });

  testWidgets('ResourcesTab builds', (tester) async {
    await openWidget(tester, const ResourcesTab());
  });

  testWidgets('AiCoachFlowCoordinator builds', (tester) async {
    await openWidget(tester, const AiCoachFlowCoordinator(), scroll: false);
  });

  testWidgets('GymTrainingTile builds', (tester) async {
    await openWidget(tester, const GymTrainingTile());
  });

  testWidgets('ExcludedExercisesSheet builds', (tester) async {
    await openWidget(tester, const ExcludedExercisesSheet());
  });

  testWidgets('ExerciseFeedbackSheet builds', (tester) async {
    await openWidget(tester, const ExerciseFeedbackSheet(originalExercise: 'x', alternativeExercise: 'x'));
  });

  testWidgets('ExerciseSwapSheet builds', (tester) async {
    await openWidget(tester, const ExerciseSwapSheet(currentName: 'x'), scroll: false);
  });

  testWidgets('ExerciseVideoSheet builds', (tester) async {
    await openWidget(tester, const ExerciseVideoSheet(exerciseName: 'x'));
  });

  testWidgets('GymMissingExercisesTile builds', (tester) async {
    await openWidget(tester, const GymMissingExercisesTile(gymId: 'g1'));
  });

  testWidgets('IntroWeekCard builds', (tester) async {
    await openWidget(tester, const IntroWeekCard());
  });

  testWidgets('PlanBlockCard builds', (tester) async {
    await openWidget(tester, const PlanBlockCard());
  });

  testWidgets('PlanOverviewCard builds', (tester) async {
    await openWidget(tester, const PlanOverviewCard());
  });

  testWidgets('PlanQuestionnairePrompt builds', (tester) async {
    await openWidget(tester, const PlanQuestionnairePrompt());
  });

  testWidgets('PlanQuestionnaireHomeCard builds', (tester) async {
    await openWidget(tester, const PlanQuestionnaireHomeCard());
  });

  testWidgets('PlanQuestionnaireProfileSection builds', (tester) async {
    await openWidget(tester, const PlanQuestionnaireProfileSection());
  });

  testWidgets('PlanQuestionnaireUpdatedLine builds', (tester) async {
    await openWidget(tester, const PlanQuestionnaireUpdatedLine());
  });

  testWidgets('PlanSourceBanner builds', (tester) async {
    await openWidget(tester, const PlanSourceBanner());
  });

  testWidgets('PlanSuggestionsPanel builds', (tester) async {
    await openWidget(tester, const PlanSuggestionsPanel(playerId: 'x', coachView: false));
  });

  testWidgets('PlateCalculatorSheet builds', (tester) async {
    await openWidget(tester, const PlateCalculatorSheet());
  });

  testWidgets('PlayerHealthPanel builds', (tester) async {
    await openWidget(tester, const PlayerHealthPanel(playerId: 'x'));
  });

  testWidgets('RoutineEditBottomSheet builds', (tester) async {
    await openWidget(tester, RoutineEditBottomSheet(onAdjustTime: () {}, onAdjustIntensity: () {}, onChangeMuscle: () {}, onRebuildPlan: () {}));
  });

  testWidgets('TemporaryModesRow builds', (tester) async {
    await openWidget(tester, const TemporaryModesRow());
  });

  testWidgets('TrainingCheckCards builds', (tester) async {
    await openWidget(tester, const TrainingCheckCards());
  });

  testWidgets('TrainingProfileForm builds', (tester) async {
    await openWidget(tester, const TrainingProfileForm());
  });

  testWidgets('WeeklyVolumeCard builds', (tester) async {
    await openWidget(tester, const WeeklyVolumeCard());
  });

  testWidgets('AutoAttendanceCard builds', (tester) async {
    await openWidget(tester, const AutoAttendanceCard());
  });

  testWidgets('SpotRecordCard builds', (tester) async {
    await openWidget(tester, const SpotRecordCard(uid: 'p1'));
  });

  testWidgets('SpotChatRoute builds', (tester) async {
    await openWidget(tester, const SpotChatRoute(id: 'x'), scroll: false);
  });

  testWidgets('SpotAvailabilityCard builds', (tester) async {
    await openWidget(tester, const SpotAvailabilityCard());
  });

  testWidgets('SpotRequestSheet builds', (tester) async {
    await openWidget(tester, const SpotRequestSheet());
  });

  testWidgets('GymLocationTile builds', (tester) async {
    await openWidget(tester, const GymLocationTile(gymId: 'g1'));
  });

  testWidgets('SaHomeInsights builds', (tester) async {
    await openWidget(tester, const SaHomeInsights());
  });

  testWidgets('SuperAdminBroadcastSheet builds', (tester) async {
    await openWidget(tester, const SuperAdminBroadcastSheet());
  });

  testWidgets('SaGymAttendanceToday builds', (tester) async {
    await openWidget(tester, const SaGymAttendanceToday(gymId: 'g1'));
  });

  testWidgets('SaPlayerAttendance builds', (tester) async {
    await openWidget(tester, const SaPlayerAttendance(gymId: 'g1', uid: 'p1'));
  });

  testWidgets('SaNewKitchenSheet builds', (tester) async {
    await openWidget(tester, const SaNewKitchenSheet());
  });

  testWidgets('SaTrophyRecomputeSheet builds', (tester) async {
    await openWidget(tester, const SaTrophyRecomputeSheet());
  });

  testWidgets('SaHero builds', (tester) async {
    await openWidget(tester, const SaHero(title: 'Title'));
  });

  testWidgets('SaSearchField builds', (tester) async {
    await openWidget(tester, SaSearchField(onChanged: (_) {}, hint: 'x'));
  });

  testWidgets('SuperAdminShell builds', (tester) async {
    await openWidget(tester, const SuperAdminShell(), scroll: false);
  });

  testWidgets('SupportComposer builds', (tester) async {
    await openWidget(tester, SupportComposer(onSend: (_) async {}));
  });

  testWidgets('TrialLockedView builds', (tester) async {
    await openWidget(tester, const TrialLockedView());
  });

  testWidgets('TrialProfileCard builds', (tester) async {
    await openWidget(tester, const TrialProfileCard());
  });

}
