part of '../ai_tracking_screen.dart';

extension _AiTrackingScreenStateAiMealPlanSection on _AiTrackingScreenState {
  Widget _aiMealPlanSection(BuildContext context) {
    final plan = ref.watch(aiMealPlanProvider).asData?.value ?? const AiMealPlan();
    final ticks = ref.watch(todayAiMealTicksProvider).asData?.value ?? const <int>[];
    final user = ref.read(authStateProvider).asData?.value;

    if (plan.isEmpty) {
      return Container(
        padding: EdgeInsets.all(5.w),
        decoration: _cardDeco,
        child: Row(
          children: [
            const AppGlyph(PhosphorIconsDuotone.forkKnife, color: _AiTrackingScreenState._gray),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                'ai_meal_plan_empty'.tr(context),
                style: TextStyle(
                  fontSize: 13.sp,
                  color: _AiTrackingScreenState._gray,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: Hp.warnBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${plan.totalCalories} ${L.t('kcal', 'سعرة')}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.warn,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '${plan.totalProtein}${L.t('g', 'غ')} ${'ai_protein'.tr(context)}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                '${ticks.length}/${plan.meals.length}',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: ticks.length == plan.meals.length
                      ? Hp.goodText
                      : Hp.muted,
                ),
              ),
            ],
          ),
          if (plan.note.isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              plan.note,
              textDirection: _AiTrackingScreenState._dirOf(plan.note),
              style: TextStyle(
                fontSize: 12.sp,
                color: _AiTrackingScreenState._gray,
                fontWeight: FontWeight.w500,
                height: 1.4,
              ),
            ),
          ],
          SizedBox(height: 1.5.h),
          ...List.generate(plan.meals.length, (i) {
            final meal = plan.meals[i];
            final done = ticks.contains(i);
            return GestureDetector(
              onTap: user == null
                  ? null
                  : () async {
                      // Ticking the LAST meal of the day → ask for a quick
                      // review (energy, hunger, issues). It is stored on
                      // today's mealtrack doc and feeds the next analysis.
                      final willComplete = !done &&
                          ticks.length + 1 == plan.meals.length;
                      final repo = ref.read(aiTrackingRepositoryProvider);
                      await repo.toggleAiMeal(
                        uid: user.uid,
                        mealIndex: i,
                        totalMeals: plan.meals.length,
                      );
                      if (willComplete && mounted && context.mounted) {
                        final review = await showAiReviewSheet(
                          context,
                          title: 'ai_review_meals_title'.tr(context),
                        );
                        if (review != null) {
                          await repo.setMealDayReview(
                            uid: user.uid,
                            rating: review['rating'] as int?,
                            review: review['review'] as String?,
                          );
                        }
                      }
                    },
              child: Container(
                margin: EdgeInsets.only(bottom: 1.h),
                padding: EdgeInsets.all(3.w),
                // White inside a grey card, not grey on grey. The row used
                // to reuse the page background, which was the same value as
                // the card it sits in — so the meals had no edges at all.
                decoration: BoxDecoration(
                  color: done ? Hp.goodBg : Hp.fill,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8.w,
                      height: 8.w,
                      decoration: BoxDecoration(
                        color: done ? _AiTrackingScreenState._green : Hp.surface,
                        shape: BoxShape.circle,
                        border: done
                            ? null
                            : Border.all(color: Hp.faint, width: 2),
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.check,
                        size: 15.sp,
                        color: done ? Colors.white : Colors.transparent,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  meal.name,
                                  textDirection: _AiTrackingScreenState._dirOf(meal.name),
                                  style: TextStyle(
                                    fontSize: 13.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: _AiTrackingScreenState._ink,
                                  ),
                                ),
                              ),
                              Text(
                                meal.time,
                                style: TextStyle(
                                  fontSize: 11.5.sp,
                                  color: _AiTrackingScreenState._gray,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            meal.items,
                            textDirection: _AiTrackingScreenState._dirOf(meal.items),
                            style: TextStyle(
                              fontSize: 12.sp,
                              color: _AiTrackingScreenState._gray,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            '${meal.calories} ${L.t('kcal', 'سعرة')} · ${meal.protein}${L.t('g', 'غ')} ${'ai_protein'.tr(context)}',
                            style: TextStyle(
                              fontSize: 11.5.sp,
                              color: Hp.warn,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _recentAiSessionsSection(BuildContext context) {
    final sessionsAsync = ref.watch(recentAiSessionsProvider);
    final sessions = sessionsAsync.asData?.value ?? const [];
    if (sessions.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(_AiTrackingScreenState._tSessions,
            icon: PhosphorIconsDuotone.clockCounterClockwise,
            count: sessions.length > 5 ? 5 : sessions.length),
        Container(
          decoration: _cardDeco,
          child: Column(
            children: sessions.take(5).map((s) {
              final date =
                  (s['timestampIso'] as String?)?.split('T').first ?? '';
              return ListTile(
                dense: true,
                leading: Container(
                  width: 10.w,
                  height: 10.w,
                  decoration: BoxDecoration(
                    color: Hp.goodBg,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: const AppGlyph(PhosphorIconsDuotone.check,
                      color: Hp.goodText, size: 18),
                ),
                title: Text(
                  '${s['routineName'] ?? ''}',
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: _AiTrackingScreenState._ink,
                  ),
                ),
                subtitle: Text(
                  '$date · ${s['completedSets'] ?? 0}/${s['totalSets'] ?? 0} · ${s['durationMinutes'] ?? 0} ${L.t('min', 'د')}',
                  style: TextStyle(fontSize: 12.sp, color: _AiTrackingScreenState._gray),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
