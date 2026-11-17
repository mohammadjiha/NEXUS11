part of '../coach_plan_screen.dart';

extension _CoachPlanScreenStateRoundButton on _CoachPlanScreenState {
  /// Circular icon button on the page fill — the same one the metric detail
  /// screens use for their back arrow.
  Widget _roundButton(DuoIcon icon, VoidCallback? onTap) {
    final enabled = onTap != null;
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: enabled ? Hp.cardShadow : const [],
        ),
        alignment: Alignment.center,
        child: AppGlyph(
          icon,
          size: NxIconSize.sm,
          color: enabled ? _kInk : Hp.faint,
        ),
      ),
    );
  }

  /// Not a dead end: the plan is the coach's to write, so the one useful
  /// thing to offer is a way to ask them. It used to be an icon and two
  /// lines, with the chat button hidden in the header's corner.
  Widget _buildEmptyState(BuildContext context, {VoidCallback? onChat}) {
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          NxSpace.xl,
          NxSpace.xl,
          NxSpace.xl,
          14.h,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 24.w,
              height: 24.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: Hp.cardShadow,
              ),
              alignment: Alignment.center,
              child: AppGlyph(
                PhosphorIconsDuotone.forkKnife,
                size: NxIconSize.lg,
                color: Hp.orangeText,
              ),
            ),
            SizedBox(height: NxSpace.lg),
            Text(
              'no_coach_plan_yet'.tr(context),
              style: Hp.title,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: NxSpace.xs),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 72.w),
              child: Text(
                'coach_will_set_plan'.tr(context),
                style: Hp.body.copyWith(color: Hp.muted),
                textAlign: TextAlign.center,
              ),
            ),
            if (onChat != null) ...[
              SizedBox(height: NxSpace.xl),
              Pressable(
                onTap: onChat,
                child: Container(
                  height: 12.w,
                  padding: EdgeInsets.symmetric(horizontal: NxSpace.xl),
                  decoration: BoxDecoration(
                    color: Hp.orange,
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: Hp.orangeShadow,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.chatCircle,
                        size: NxIconSize.sm,
                        color: Hp.onOrange,
                      ),
                      SizedBox(width: NxSpace.xs),
                      Text(
                        L.t('Message your coach', 'راسل مدرّبك'),
                        style: Hp.heading.copyWith(color: Hp.onOrange),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPlan(BuildContext context, CoachNutritionPlan plan) {
    final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
    final trackingAsync = ref.watch(todayMealTrackingProvider(uid));
    final tracking = trackingAsync.asData?.value;

    return Stack(
      children: [
        SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 14.h),
          child: Column(
            children: [
              _buildCoachCard(context, plan),
              _buildTodayProgress(context, plan, tracking),
              // Directly under the calorie figure it is ranked against, so
              // the offer reads as "something that fits this number" rather
              // than an ad for food. Hides itself when no kitchen is open.
              const MealMarketEntry(),
              _buildCoachNote(context, plan),
              _buildMealsSection(context, plan, tracking),
            ],
          ),
        ),
        // Follow button
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(5.w, 4.h, 5.w, 5.h),
            decoration: BoxDecoration(
              // Fades to the page colour, which is now white. It was still
              // fading to #F5F5F7 — a grey band across the bottom of a white
              // page.
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.white, Colors.white.withValues(alpha: 0.0)],
                stops: const [0.68, 1.0],
              ),
            ),
            child: ElevatedButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => const MealTrackingScreen()),
              ),
              style: ElevatedButton.styleFrom(
                // Was dark green. Green is the "completed" colour throughout
                // the app — this button STARTS the tracking, so it belongs to
                // the brand, not to the done state.
                backgroundColor: Hp.orange,
                minimumSize: Size(double.infinity, 6.5.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
                elevation: 0,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.checkCircle,
                    color: Hp.onOrange,
                    size: 18.sp,
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    'follow_coach_plan'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.onOrange,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCoachCard(BuildContext context, CoachNutritionPlan plan) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'assigned_by'.tr(context),
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: _kMuted,
              letterSpacing: 0.7,
            ),
          ),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              // Was a 👨‍💼 emoji. Every coach got the same one, drawn by the
              // system font — so it identified nothing and matched nothing.
              Container(
                width: 14.w,
                height: 14.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.user,
                  size: 24.sp,
                  color: Hp.orangeText,
                ),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.coachName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 19.sp,
                        fontWeight: FontWeight.w900,
                        color: _kInk,
                        letterSpacing: -0.5,
                        height: 1.2,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      plan.coachDesc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: _kMuted,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 2.5.h),
          // Four figures on one white strip, inset into the card — the same
          // treatment the workout screens use for their stats row.
          Container(
            padding: EdgeInsets.symmetric(vertical: 1.6.h, horizontal: 2.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildMacroStat(
                  '${plan.computedCalories}',
                  'KCAL',
                  Hp.orange,
                ),
                // Blue / orange / red are the macro identity colours used by
                // the plan builder's sliders. Kept so the same nutrient reads
                // the same colour on both screens.
                _buildMacroStat(
                  '${plan.computedProtein.toStringAsFixed(0)}g',
                  'PROTEIN',
                  NexusPalette.protein,
                ),
                _buildMacroStat(
                  '${plan.computedCarbs.toStringAsFixed(0)}g',
                  'CARBS',
                  NexusPalette.carbs,
                ),
                _buildMacroStat(
                  '${plan.computedFat.toStringAsFixed(0)}g',
                  'FAT',
                  NexusPalette.fat,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMacroStat(String val, String lbl, Color color) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: color,
          ),
          // Tajawal ships no Latin digits; without a forced strut the fallback
          // face sits high and the four figures don't share a baseline.
          strutStyle: StrutStyle(
            fontSize: 16.sp,
            forceStrutHeight: true,
            height: 1.0,
            leading: 0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        SizedBox(height: 0.4.h),
        Text(
          lbl,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: _kMuted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildTodayProgress(
      BuildContext context, CoachNutritionPlan plan, DailyMealTracking? tracking) {
    final total = plan.meals.length;
    if (total == 0) return const SizedBox.shrink();

    final done = tracking == null
        ? 0
        : tracking.meals.where((m) => m.completed).length;
    final rate = total > 0 ? done / total : 0.0;

    final allDone = done >= total;

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                // These two strings were hardcoded English — they stayed
                // "Today's Progress" and "2 / 5 meals" with the app in Arabic.
                L.t("Today's progress", 'تقدّم اليوم'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: _kInk,
                ),
              ),
              Text(
                L.t('$done of $total meals', '$done من $total وجبات'),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  // Green only once the day is actually finished. Painting the
                  // counter green at 0/5 called an untouched plan a success.
                  color: allDone ? _kGreen : _kMuted,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: rate,
              minHeight: 8,
              backgroundColor: Hp.line,
              valueColor: AlwaysStoppedAnimation<Color>(
                allDone ? _kGreen : Hp.orange,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCoachNote(BuildContext context, CoachNutritionPlan plan) {
    if (plan.coachNote.isEmpty) return const SizedBox.shrink();

    final timeLabel =
        'Updated ${DateFormat('MMM d').format(plan.updatedAt)}';

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // An orange quote mark makes it read as the coach speaking
              // rather than as one more grey block of body text.
              AppGlyph(PhosphorIconsDuotone.quotes, size: 17.sp, color: Hp.orangeText),
              SizedBox(width: 1.5.w),
              Expanded(
                child: Text(
                  timeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: _kMuted,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            // The surrounding quote characters are gone: the icon above says
            // the same thing, and doubling it looked like a typo in Arabic,
            // where the marks sit on the wrong side of the text.
            plan.coachNote,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: _kInk,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
