import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../nutrition/data/coach_nutrition_repository.dart';
import '../../../nutrition/data/daily_meal_tracking_repository.dart';
import '../../../nutrition/domain/models/coach_nutrition_plan.dart';

class MealTrackingScreen extends ConsumerWidget {
  const MealTrackingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
    if (uid == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final planAsync = ref.watch(coachNutritionPlanProvider(uid));
    final trackingAsync = ref.watch(todayMealTrackingProvider(uid));

    final today = DateFormat('EEEE, MMM d').format(DateTime.now());

    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        shadowColor: const Color(0x1A000000),
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: AppGlyph(PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
              size: 20.sp, color: Ax.ink),
        ),
        title: Column(
          children: [
            Text(
              "Today's Meals",
              style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink),
            ),
            Text(
              today,
              style:
                  TextStyle(fontSize: 12.5.sp, color: Ax.muted),
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: planAsync.when(
        loading: () => const SkeletonListPage(count: 5),
        error: (e, _) => Center(child: Text('error_with_detail'.trP(context, {'e': e}))),
        data: (plan) {
          if (plan == null || plan.meals.isEmpty) {
            return Center(
              child: Text(
                'no_coach_plan_yet'.tr(context),
                style: TextStyle(fontSize: 14.sp, color: Ax.muted),
              ),
            );
          }

          final tracking = trackingAsync.asData?.value;
          final mealNames = plan.meals.map((m) => m.name).toList();
          final done = tracking == null
              ? 0
              : tracking.meals.where((m) => m.completed).length;
          final total = plan.meals.length;

          return Column(
            children: [
              // ── Progress bar ────────────────────────────────────────────
              Container(
                margin: EdgeInsets.all(4.w),
                padding:
                    EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          done == total && total > 0
                              ? '🎉 All meals done!'
                              : '$done of $total meals completed',
                          style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: done == total && total > 0
                                  ? Ax.good
                                  : Ax.ink),
                        ),
                        Text(
                          '${(done / total * 100).round()}%',
                          style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.good),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.2.h),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: total > 0 ? done / total : 0,
                        minHeight: 10,
                        backgroundColor: Ax.line,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            Ax.good),
                      ),
                    ),
                  ],
                ),
              ),
              // Between "3 of 5 meals completed" and the meals themselves —
              // the moment a player is looking at what they still owe the
              // plan today, which is when a ready meal is worth offering.
              const MealMarketEntry(),
              // ── Meals list ──────────────────────────────────────────────
              Expanded(
                child: ListView.separated(
                  padding:
                      EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
                  itemCount: plan.meals.length,
                  separatorBuilder: (_, _) => SizedBox(height: 1.5.h),
                  itemBuilder: (ctx, i) {
                    final meal = plan.meals[i];
                    final isCompleted = tracking != null &&
                        i < tracking.meals.length &&
                        tracking.meals[i].completed;

                    return _MealTrackCard(
                      meal: meal,
                      mealIdx: i,
                      playerUid: uid,
                      mealNames: mealNames,
                      isCompleted: isCompleted,
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ─── Single meal tracking card ────────────────────────────────────────────────
class _MealTrackCard extends ConsumerWidget {
  final CoachMeal meal;
  final int mealIdx;
  final String playerUid;
  final List<String> mealNames;
  final bool isCompleted;

  const _MealTrackCard({
    required this.meal,
    required this.mealIdx,
    required this.playerUid,
    required this.mealNames,
    required this.isCompleted,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: isCompleted ? Ax.goodBg : Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(
          color:
              isCompleted ? Ax.good : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          // ── Meal header ──────────────────────────────────────────────
          Padding(
            padding: EdgeInsets.all(4.w),
            child: Row(
              children: [
                Container(
                  width: 12.w,
                  height: 12.w,
                  decoration: BoxDecoration(
                    color: isCompleted
                        ? Ax.goodBg
                        : Ax.fill,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  alignment: Alignment.center,
                  child: Text(meal.icon,
                      style: TextStyle(fontSize: 24.sp)),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meal.name,
                        style: TextStyle(
                            fontSize: 19.sp,
                            fontWeight: FontWeight.w800,
                            color: isCompleted
                                ? Ax.goodText
                                : Ax.ink),
                      ),
                      if (meal.time.isNotEmpty) ...[
                        SizedBox(height: 0.3.h),
                        Row(
                          children: [
                            AppGlyph(PhosphorIconsDuotone.clock,
                                size: 13.sp,
                                color: Ax.muted),
                            SizedBox(width: 1.w),
                            Text(meal.time,
                                style: TextStyle(
                                    fontSize: 12.5.sp,
                                    color: Ax.muted)),
                          ],
                        ),
                      ],
                      SizedBox(height: 0.3.h),
                      Text(
                        '${meal.totalCalories} kcal · P:${meal.totalProtein.toStringAsFixed(0)}g · C:${meal.totalCarbs.toStringAsFixed(0)}g · F:${meal.totalFat.toStringAsFixed(0)}g',
                        style: TextStyle(
                            fontSize: 12.5.sp,
                            color: Ax.muted),
                      ),
                    ],
                  ),
                ),
                // ── Check button ───────────────────────────────────────
                GestureDetector(
                  onTap: () async {
                    try {
                      await ref.read(dailyMealTrackingRepositoryProvider).toggleMeal(
                        playerUid: playerUid, mealIdx: mealIdx, mealNames: mealNames,
                      );
                    } catch (_) {
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text(
                          'تعذّر تحديث الوجبة. افتح الخطة مجدداً وحاول مرة ثانية.')),
                      );
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 14.w,
                    height: 14.w,
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? Ax.good
                          : Colors.transparent,
                      border: Border.all(
                        color: isCompleted
                            ? Ax.good
                            : Ax.faint,
                        width: 2,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: isCompleted
                        ? AppGlyph(PhosphorIconsDuotone.check,
                            color: Colors.white, size: 18.sp)
                        : null,
                  ),
                ),
              ],
            ),
          ),
          // ── Foods ────────────────────────────────────────────────────
          if (meal.foods.isNotEmpty)
            Container(
              margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 2.h),
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: isCompleted
                    ? Ax.goodBg.withValues(alpha: 0.4)
                    : Ax.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Column(
                children: meal.foods
                    .map((f) => Padding(
                          padding: EdgeInsets.symmetric(vertical: 0.5.h),
                          child: Row(
                            children: [
                              Text(f.emoji,
                                  style: TextStyle(fontSize: 19.sp)),
                              SizedBox(width: 2.w),
                              Expanded(
                                child: Text(
                                  f.amount.isNotEmpty
                                      ? '${f.name} — ${f.amount}'
                                      : f.name,
                                  style: TextStyle(
                                      fontSize: 14.sp,
                                      color: Ax.inkSoft),
                                ),
                              ),
                              Text(
                                '${f.calories} kcal',
                                style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w600,
                                    color: Ax.muted),
                              ),
                            ],
                          ),
                        ))
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }
}
