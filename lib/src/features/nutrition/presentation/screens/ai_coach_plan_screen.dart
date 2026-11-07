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

/// Turns a raw plan-generation error (often a full Cloud Functions exception
/// with a nested JSON body and Dart stack trace) into a short, friendly
/// message. The Gemini backend occasionally returns a 503/UNAVAILABLE "model
/// is currently experiencing high demand" error — that's a transient,
/// expected condition (not a bug), so it gets its own clearer message telling
/// the player to just try again shortly instead of a generic error.
String _friendlyPlanError(Object error, BuildContext context) {
  final msg = error.toString();
  final isBusy = msg.contains('503') ||
      msg.contains('UNAVAILABLE') ||
      msg.contains('high demand') ||
      msg.contains('overloaded');
  return (isBusy ? 'ai_plan_busy_error' : 'ai_plan_generic_error').tr(context);
}

/// Base notification id for the AI plan's automatic meal reminders.
///
/// Fixed and index-derived (base + meal position) rather than timestamp-based,
/// so regenerating the plan REPLACES yesterday's reminders instead of stacking
/// a fresh set on top of them. Sits above the bundled-plan ids (0-9) and below
/// the coach-plan block (200+).
const int _kAiPlanAlarmIdBase = 300;

/// Signature of the plan whose reminders are already scheduled, so a rebuild
/// (scrolling, locale change, keyboard) doesn't reschedule on every frame.
String? _scheduledAiPlanSignature;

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


  Widget _buildAiBox(String summary, BuildContext context) {
    return _AiSummaryCard(summary: summary);
  }

  /// Today's targets: calories in the ring, the three macros beside it, and a
  /// quiet strip of the day's extras underneath. The workout focus used to sit
  /// in that strip as a fourth "number" and wrapped onto four lines; it now
  /// has its own one-line row at the top of the card.
  Widget _buildSummaryRing(AICoachPlan plan, BuildContext context) {
    int currentCalories = 0;
    for (final m in plan.meals) {
      currentCalories += m.eatenCalories;
    }
    int caloriesLeft = plan.totalCalories - currentCalories;
    if (caloriesLeft < 0) caloriesLeft = 0;
    final calPct = plan.totalCalories == 0
        ? 0.0
        : (currentCalories / plan.totalCalories).clamp(0.0, 1.0);

    double pct(int current, int target) =>
        target == 0 ? 0 : (current / target).clamp(0.0, 1.0);

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.fromLTRB(4.w, 2.2.h, 4.w, 2.h),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'todays_targets'.tr(context),
            style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink),
          ),
          if (plan.workoutFocus.trim().isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Hp.orangeBg,
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.barbell, size: 14.sp, color: Hp.orange),
                  SizedBox(width: 2.w),
                  Text(
                    'todays_workout'.tr(context),
                    style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.muted),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      plan.workoutFocus,
                      style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ],
          SizedBox(height: 2.h),
          Row(
            children: [
              SizedBox(
                width: 30.w,
                height: 30.w,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: Size(30.w, 30.w),
                      painter: _CalorieRingPainter(progress: calPct),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$caloriesLeft',
                          style: TextStyle(fontSize: 22.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.5, height: 1),
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          'left_text'.tr(context),
                          style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, color: Hp.muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$currentCalories / ${plan.totalCalories} kcal',
                      style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    ),
                    SizedBox(height: 1.6.h),
                    _buildMacroBar('protein_title'.tr(context), plan.protein.current, plan.protein.target, pct(plan.protein.current, plan.protein.target), NexusPalette.protein),
                    SizedBox(height: 1.2.h),
                    _buildMacroBar('carbs_title'.tr(context), plan.carbs.current, plan.carbs.target, pct(plan.carbs.current, plan.carbs.target), NexusPalette.carbs),
                    SizedBox(height: 1.2.h),
                    _buildMacroBar('fat_title'.tr(context), plan.fat.current, plan.fat.target, pct(plan.fat.current, plan.fat.target), NexusPalette.fat),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Row(
            children: [
              _buildStatChip(PhosphorIconsDuotone.trendDown, '${plan.calorieDeficit}', 'deficit_upper'.tr(context)),
              SizedBox(width: 2.w),
              _buildStatChip(PhosphorIconsDuotone.fire, '${plan.caloriesBurned}', 'burned_upper'.tr(context)),
              SizedBox(width: 2.w),
              _buildStatChip(PhosphorIconsDuotone.drop, '${plan.waterLiters}L', 'water_upper'.tr(context)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatChip(DuoIcon icon, String val, String lbl) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 2.w),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppGlyph(icon, size: 13.sp, color: Hp.orange),
                SizedBox(width: 1.w),
                Flexible(
                  child: Text(
                    val,
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            SizedBox(height: 0.3.h),
            Text(
              lbl,
              style: TextStyle(fontSize: 11.5.sp, fontWeight: FontWeight.w600, color: Hp.muted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMacroBar(String name, int current, int target, double pctVal, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 2.w,
              height: 2.w,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            SizedBox(width: 1.5.w),
            Expanded(
              child: Text(name, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.inkSoft)),
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: '$current', style: const TextStyle(color: Hp.ink, fontWeight: FontWeight.w800)),
                  TextSpan(text: ' / ${target}g', style: const TextStyle(color: Hp.muted, fontWeight: FontWeight.w600)),
                ],
              ),
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 12.sp),
            ),
          ],
        ),
        SizedBox(height: 0.6.h),
        ClipRRect(
          borderRadius: BorderRadius.circular(1.h),
          child: LinearProgressIndicator(
            value: pctVal,
            backgroundColor: Hp.fill,
            color: color,
            minHeight: 0.7.h,
          ),
        ),
      ],
    );
  }

  Widget _buildMealsSection(AICoachPlan plan, WidgetRef ref, BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      clipBehavior: Clip.antiAlias,
      decoration: Hp.card,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.2.h, 4.w, 1.2.h),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'ai_suggested_meals'.tr(context),
                    style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () => ref.read(aiCoachPlanProvider.notifier).refreshPlan(),
                  child: Text(
                    'refresh_text'.tr(context),
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600, color: Hp.blueText),
                  ),
                ),
              ],
            ),
          ),
          ...plan.meals.asMap().entries.map((entry) {
            final idx = entry.key;
            final meal = entry.value;
            final isLast = idx == plan.meals.length - 1;
            final isPostWorkout = meal.name.toLowerCase().contains('post');

            final mealRow = _buildMealRow(
              context: context,
              ref: ref,
              idx: idx,
              meal: meal,
              iconBg: isPostWorkout ? Hp.goodBg : Hp.fill,
              color: isPostWorkout ? Hp.good : Hp.blueText,
              border: !isPostWorkout, // If post-workout, we handle border differently
              foods: [
                for (var f = 0; f < meal.foods.length; f++)
                  _buildFoodItem(
                    food: meal.foods[f],
                    color: isPostWorkout ? Hp.good : Hp.blueText,
                    onToggle: () => ref.read(aiCoachPlanProvider.notifier).toggleFoodEaten(idx, f),
                  ),
              ],
            );

            if (isPostWorkout) {
              return Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Hp.good, width: 0.5),
                  borderRadius: isLast
                      ? BorderRadius.only(bottomLeft: Radius.circular(4.5.w), bottomRight: Radius.circular(4.5.w))
                      : BorderRadius.zero,
                ),
                child: Column(
                  children: [
                    mealRow,
                    Padding(
                      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 2.h),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          'anabolic_window'.tr(context),
                          style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.good),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            return mealRow;
          }),
        ],
      ),
    );
  }

  Widget _buildMealRow({
    required BuildContext context,
    required WidgetRef ref,
    required int idx,
    required AIPlanMeal meal,
    required Color iconBg,
    required Color color,
    required List<Widget> foods,
    bool border = true,
  }) {
    return Container(
      decoration: border ? const BoxDecoration(border: Border(top: BorderSide(color: Hp.line, width: 0.5))) : null,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                // Foods are ticked one by one below; only a meal with no food
                // list keeps a tick of its own.
                if (meal.foods.isEmpty)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: 3.w),
                    child: _tickBox(
                      checked: meal.isEaten,
                      color: color,
                      onTap: () => ref.read(aiCoachPlanProvider.notifier).toggleMealEaten(idx),
                    ),
                  ),
                Container(
                  width: 10.w, height: 10.w,
                  decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(2.5.w)),
                  alignment: Alignment.center,
                  child: Text(meal.icon, style: TextStyle(fontSize: 19.sp)),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      TimeOfDay initialTime = TimeOfDay.now();
                      final timeStr = meal.time.toUpperCase();
                      final match = RegExp(r'(\d{1,2}):(\d{1,2})\s*(AM|PM)?').firstMatch(timeStr);
                      if (match != null) {
                        int hour = int.parse(match.group(1)!);
                        final minute = int.parse(match.group(2)!);
                        final ampm = match.group(3);
                        if (ampm == 'PM' && hour != 12) hour += 12;
                        if (ampm == 'AM' && hour == 12) hour = 0;
                        // A stored time like "25:70" keeps the current time.
                        if (hour < 24 && minute < 60) {
                          initialTime = TimeOfDay(hour: hour, minute: minute);
                        }
                      }

                      final selectedTime = await showTimePicker(
                        context: context,
                        initialTime: initialTime,
                      );

                      if (selectedTime != null && context.mounted) {
                        // Format time to "08:00 AM" style
                        final hour = selectedTime.hour == 0 ? 12 : (selectedTime.hour > 12 ? selectedTime.hour - 12 : selectedTime.hour);
                        final ampm = selectedTime.hour >= 12 ? 'PM' : 'AM';
                        final minuteStr = selectedTime.minute.toString().padLeft(2, '0');
                        final hourStr = hour.toString().padLeft(2, '0');
                        // BUG FIX: this was `const newTimeStr = r'$hourStr:$minuteStr $ampm';`
                        // — a raw string, so it saved the literal text
                        // "$hourStr:$minuteStr $ampm" instead of the actual
                        // picked time. The `r` prefix let it compile as a
                        // `const` (raw strings don't interpolate, so no
                        // "non-const in const" error), which is exactly why
                        // it went unnoticed instead of failing to build.
                        final newTimeStr = '$hourStr:$minuteStr $ampm';

                        unawaited(ref.read(aiCoachPlanProvider.notifier).updateMealTime(idx, newTimeStr));
                      }
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${meal.name} - ${meal.time}',
                                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            SizedBox(width: 1.5.w),
                            AppGlyph(PhosphorIconsDuotone.pencilSimple, size: 12.sp, color: Hp.muted),
                          ],
                        ),
                        SizedBox(height: 0.2.h),
                        Text(
                          meal.macros,
                          style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () async {
                    try {
                      final timeStr = meal.time.toUpperCase();
                      int hour = 8;
                      int minute = 0;
                      final match = RegExp(r'(\d+):(\d+)\s*(AM|PM)?').firstMatch(timeStr);
                      if (match != null) {
                        hour = int.parse(match.group(1)!);
                        minute = int.parse(match.group(2)!);
                        final ampm = match.group(3);
                        if (ampm == 'PM' && hour != 12) hour += 12;
                        if (ampm == 'AM' && hour == 12) hour = 0;
                      }
                      await AlarmService().scheduleMealAlarm(
                        id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
                        title: '${'time_for'.tr(context)} ${meal.name}!',
                        body: meal.macros,
                        time: TimeOfDay(hour: hour, minute: minute),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${'alarm_set_for'.tr(context)} ${meal.name} at ${meal.time}!')),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${'error_scheduling_alarm'.tr(context)} $e')),
                        );
                      }
                    }
                  },
                  child: Container(
                    width: 9.w, height: 9.w,
                    decoration: BoxDecoration(
                      color: Hp.orangeBg,
                      borderRadius: BorderRadius.circular(2.5.w),
                    ),
                    alignment: Alignment.center,
                    child: AppGlyph(PhosphorIconsDuotone.alarm, color: color, size: 15.sp),
                  ),
                ),
              ],
            ),
          ),
          ...foods,
        ],
      ),
    );
  }

  Widget _tickBox({required bool checked, required Color color, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 7.w,
        height: 7.w,
        decoration: BoxDecoration(
          color: checked ? color : Colors.transparent,
          borderRadius: BorderRadius.circular(1.5.w),
          border: Border.all(color: checked ? color : Hp.faint, width: 1.5),
        ),
        alignment: Alignment.center,
        child: checked ? AppGlyph(PhosphorIconsDuotone.check, color: Colors.white, size: 15.sp) : null,
      ),
    );
  }

  Widget _buildFoodItem({required AIPlanFood food, required Color color, required VoidCallback onToggle}) {
    final eaten = food.isEaten;
    final name = food.name;
    final macros = food.macros;
    final cal = '${food.calories}';
    return InkWell(
      onTap: onToggle,
      child: Container(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.5.h),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Hp.line, width: 0.5))),
      child: Opacity(
      opacity: eaten ? 0.55 : 1,
      child: Row(
        children: [
          _tickBox(checked: eaten, color: color, onTap: onToggle),
          SizedBox(width: 3.w),
          Text(food.emoji, style: TextStyle(fontSize: 22.sp)),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                    decoration: eaten ? TextDecoration.lineThrough : null,
                    decorationColor: Hp.muted,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: 0.2.h),
                Text(
                  macros,
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: 2.w),
          Text(
            '$cal kcal',
            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      ),
      ),
    );
  }
}

/// The coach's note, cut to three lines with a "read more" toggle — the full
/// paragraph pushed the targets card halfway down the screen.
class _AiSummaryCard extends StatefulWidget {
  final String summary;
  const _AiSummaryCard({required this.summary});

  @override
  State<_AiSummaryCard> createState() => _AiSummaryCardState();
}

class _AiSummaryCardState extends State<_AiSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final textStyle = TextStyle(fontSize: 13.sp, color: Hp.inkSoft, height: 1.45);
    final span = TextSpan(
      style: textStyle,
      children: [
        TextSpan(text: 'ai_coach_colon'.tr(context), style: const TextStyle(fontWeight: FontWeight.w800, color: Hp.ink)),
        TextSpan(text: widget.summary),
      ],
    );

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.orangeBg,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 8.w,
            height: 8.w,
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: BorderRadius.circular(2.5.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.sparkle, color: Colors.white, size: 14.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final painter = TextPainter(
                  text: span,
                  maxLines: 3,
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: constraints.maxWidth);
                final overflows = painter.didExceedMaxLines;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      span,
                      maxLines: _expanded ? null : 3,
                      overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                    ),
                    if (overflows) ...[
                      SizedBox(height: 0.6.h),
                      GestureDetector(
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          (_expanded ? 'ai_plan_show_less' : 'ai_plan_read_more').tr(context),
                          style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.orange),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// A single indigo arc for calories eaten against the day's target.
class _CalorieRingPainter extends CustomPainter {
  final double progress;

  _CalorieRingPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 2.2.w;
    final center = Offset(size.width / 2, size.height / 2);
    final rect = Rect.fromCircle(center: center, radius: size.width / 2 - strokeWidth / 2);

    final track = Paint()
      ..color = Hp.fill
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(rect, 0, 2 * math.pi, false, track);

    if (progress <= 0) return;
    final arc = Paint()
      ..color = Hp.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, progress * 2 * math.pi, false, arc);
  }

  @override
  bool shouldRepaint(covariant _CalorieRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
