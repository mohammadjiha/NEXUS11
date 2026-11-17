import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/ad_manager.dart';
import '../../../../core/services/reminder_defaults.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coaching/domain/models/ai_coach_plan.dart';
import '../../../coaching/providers/ai_coach_plan_provider.dart';
import '../../services/alarm_service.dart';
import '../widgets/nutrition_settings_sheet.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'ai_coach_plan_screen/ai_box.dart';
part 'ai_coach_plan_screen/food_item.dart';
part 'ai_coach_plan_screen/ai_summary_card.dart';

class AiCoachPlanScreen extends ConsumerWidget {
  final GlobalKey<NavigatorState> navigatorKey;

  const AiCoachPlanScreen({super.key, required this.navigatorKey});

  /// Schedules a daily reminder for every meal in the generated plan.
  ///
  /// The plan already carries a time per meal ('08:00 AM'), and the screen has
  /// always displayed it — but a reminder was only ever created if the player
  /// tapped the little bell next to each meal individually. Most never did, so
  /// the plan looked scheduled and silently wasn't.
  static Future<void> _scheduleAiPlanReminders(
    BuildContext context,
    AICoachPlan plan,
  ) async {
    final signature =
        plan.meals.map((m) => '${m.name}@${m.time}').join('|');
    if (signature == _scheduledAiPlanSignature) return;
    _scheduledAiPlanSignature = signature;

    // Localized before the loop — scheduling awaits platform channels, and
    // `context` must not be read across those awaits.
    final titlePrefix = 'time_for'.tr(context);

    for (var i = 0; i < plan.meals.length; i++) {
      final meal = plan.meals[i];
      // The plan's own time wins; the default only covers a meal the model
      // returned without a parseable clock.
      final time = ReminderDefaults.parseTime(meal.time) ??
          ReminderDefaults.mealTime(meal.name, index: i);

      await AlarmService().scheduleMealAlarm(
        id: _kAiPlanAlarmIdBase + i,
        title: '$titlePrefix ${meal.name}!',
        body: meal.macros,
        time: time,
        isAutomatic: true,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiPlanAsync = ref.watch(aiCoachPlanProvider);

    // Fires once when a plan arrives (and again only if the plan changes).
    ref.listen<AsyncValue<AICoachPlan?>>(aiCoachPlanProvider, (_, next) {
      final plan = next.asData?.value;
      if (plan == null || !context.mounted) return;
      unawaited(_scheduleAiPlanReminders(context, plan));
    });

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: GestureDetector(
          onTap: () => navigatorKey.currentState!.pop(),
          child: AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true, size: 16.sp, color: Hp.ink),
        ),
        title: Text(
          'ai_coach_plan'.tr(context),
          style: TextStyle(
            color: Hp.ink,
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        centerTitle: true,
        actions: [
          GestureDetector(
            onTap: () {
              NutritionSettingsSheet.show(context, navigatorKey.currentState!);
            },
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: 3.w),
              child: AppGlyph(PhosphorIconsDuotone.gear, color: Hp.ink, size: 20.sp),
            ),
          ),
          GestureDetector(
            onTap: () {
              ref.read(aiCoachPlanProvider.notifier).refreshPlan();
            },
            child: Padding(
              padding: EdgeInsetsDirectional.only(end: 4.w),
              child: AppGlyph(PhosphorIconsDuotone.arrowClockwise, color: Hp.ink, size: 20.sp),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            aiPlanAsync.when(
              data: (plan) {
                if (plan == null) {
                  return Center(child: Text('unable_generate_plan'.tr(context), style: TextStyle(fontSize: 12.5.sp)));
                }
                return SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: 24.h),
                  child: Column(
                    children: [
                      _buildAiBox(plan.summary, context),
                      _buildSummaryRing(plan, context),
                      _buildMealsSection(plan, ref, context),
                    ],
                  ),
                );
              },
              loading: () => Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircularProgressIndicator(),
                    SizedBox(height: 2.h),
                    Text('analyzing_profile_plan'.tr(context), style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                  ],
                ),
              ),
              error: (e, st) => Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6.w),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.warningCircle, size: 10.w, color: Hp.danger),
                      SizedBox(height: 2.h),
                      Text(
                        _friendlyPlanError(e, context),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                      ),
                      SizedBox(height: 2.h),
                      ElevatedButton.icon(
                        onPressed: () => ref.refresh(aiCoachPlanProvider),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Hp.ink,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const AppGlyph(PhosphorIconsDuotone.arrowClockwise, size: 18),
                        label: Text('retry'.tr(context), style: TextStyle(fontSize: 12.5.sp)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                // Lifts the button clear of the app's floating nav bar, which
                // sits over this screen — at 2.5.h it slid under the bar.
                // Same 11.h as the daily meal plan's button.
                padding: EdgeInsets.fromLTRB(4.w, 3.h, 4.w, 11.h),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Hp.ground,
                      Hp.ground.withValues(alpha: 0.0),
                    ],
                    stops: const [0.75, 1.0],
                  ),
                ),
                child: ElevatedButton(
                  onPressed: aiPlanAsync.isLoading || aiPlanAsync.value == null ? null : () async {
                    await ref.read(aiCoachPlanProvider.notifier).syncProgressToCloud();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('progress_saved_synced'.tr(context))),
                      );
                      final currentUser = ref.read(currentUserModelProvider).asData?.value;
                      AdManager().showInterstitialIfAppropriate(currentUser);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    minimumSize: Size(double.infinity, 6.5.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3.5.w)),
                    elevation: 0,
                    disabledBackgroundColor: Hp.line,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (aiPlanAsync.isLoading) ...[
                        SizedBox(
                          width: 16.sp,
                          height: 16.sp,
                          child: const Center(
                            child: CircularProgressIndicator(
                              color: Hp.onOrange,
                              strokeWidth: 2,
                            ),
                          ),
                        ),
                        SizedBox(width: 2.w),
                      ] else ...[
                        AppGlyph(PhosphorIconsDuotone.floppyDisk, color: Hp.onOrange, size: 16.sp),
                        SizedBox(width: 2.w),
                      ],
                      Text(
                        'save_progress'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.onOrange,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
