import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/utils/subscription_action.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../nutrition/services/alarm_service.dart';
import '../../models/routine_model.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/coach_session_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../widgets/plan_source_banner.dart';
import '../widgets/routine_edit_bottom_sheet.dart';
import 'workout_log_screen.dart';
import '../../../../core/services/reminder_defaults.dart';
import '../../../../core/widgets/pressable.dart';

class SmartWorkoutHomeScreen extends ConsumerWidget {
  const SmartWorkoutHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(workoutHistoryProvider);
    CompletedSession? completedSessionToday;
    if (history.isNotEmpty) {
      final last = history.first;
      if (last.timestampIso != null) {
        try {
          final t = last.timestamp!.toLocal();
          final now = DateTime.now();
          if (t.year == now.year && t.month == now.month && t.day == now.day) {
            completedSessionToday = last;
          }
        } catch (_) {}
      }
    }

    final routinesAsync = ref.watch(msRoutinesProvider);
    final generatedPlan = ref.watch(generatedPlanProvider);
    final generatedRoutines = ref.watch(generatedRoutinesProvider);

    final setupData = ref.watch(splitSetupDataProvider).value;
    final planStartDate = setupData?.planStartDate ?? DateTime.now();
    final now = DateTime.now();
    final differenceInDays = DateTime(now.year, now.month, now.day)
        .difference(
          DateTime(planStartDate.year, planStartDate.month, planStartDate.day),
        )
        .inDays;
    final todayIndex = differenceInDays >= 0 ? (differenceInDays % 7) : 0;

    final today = generatedPlan.isNotEmpty ? generatedPlan[todayIndex] : null;
    final routineId = today?.assignedRoutineId;

    // Find the current routine to pass its category to the provider
    final routine = routinesAsync.maybeWhen(
      data: (routines) => routineId != null
          ? (generatedRoutines[routineId] ??
                routines.firstWhere(
                  (r) => r.id == routineId,
                  orElse: () => routines.first,
                ))
          : null,
      orElse: () => null,
    );

    final recoveryScore = ref.watch(
      recoveryScoreProvider(routine?.category ?? 'General'),
    );
    final userModel = ref.watch(currentUserModelProvider).asData?.value;

    // Coach-assigned session (different device than the coach's, so the
    // reminder has to be (re)scheduled locally here whenever it changes).
    final coachSession = ref.watch(coachSessionStreamProvider).asData?.value;
    ref.listen(coachSessionStreamProvider, onError: (error, _) =>
        debugPrint('SmartWorkoutHome: coach session stream failed: $error'),
        (previous, next) {
      final session = next.asData?.value;
      if (session == null) {
        AlarmService().cancelAlarm(CoachSession.alarmId);
        return;
      }
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      AlarmService().scheduleOneTimeAlarm(
        id: CoachSession.alarmId,
        title: isAr ? '⏰ جلستك مع الكوتش' : '⏰ Your coach session',
        body: session.note?.isNotEmpty ?? false
            ? session.note!
            : (isAr
                  ? 'حان وقت جلستك المجدولة مع الكوتش'
                  : "It's time for your scheduled coach session"),
        dateTime: session.sessionAt,
      );
    });

    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final createdAt = userModel?.createdAt ?? DateTime.now();

    // Custom formatted date
    final joinedDateStr = DateFormat('MMM d').format(createdAt).toUpperCase();
    final memberSinceStr = isArabic
        ? 'تاريخ التسجيل: $joinedDateStr'
        : 'MEMBER SINCE $joinedDateStr';

    final planPrefs =
        ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header now runs under the status bar, so the clock and battery
      // have to flip to white. Scoped to this screen via AnnotatedRegion rather
      // than set globally, so the other tabs keep their dark icons.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
      backgroundColor: Colors.white,
      // No top SafeArea: the orange panel is meant to bleed behind the status
      // bar so header and status bar read as one surface. It takes the inset
      // itself via MediaQuery below.
      body: SafeArea(
        top: false,
        bottom: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.only(bottom: 12.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (coachSession != null &&
                  coachSession.sessionAt.isAfter(DateTime.now()))
                _buildCoachSessionBanner(context, coachSession),
              // Greeting
              // ── Header ───────────────────────────────────────────────────
              // One orange panel holding the greeting, the actions and the
              // week strip. Every handler inside is untouched — only the
              // surface under them changed.
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: kBrandOrange,
                  borderRadius: BorderRadiusDirectional.only(
                    bottomStart: Radius.circular(7.w),
                    bottomEnd: Radius.circular(7.w),
                  ),
                ),
                padding: EdgeInsetsDirectional.only(
                  start: 4.4.w,
                  end: 4.4.w,
                  top: MediaQuery.paddingOf(context).top + 1.4.h,
                  bottom: 2.5.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            memberSinceStr,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withValues(alpha: 0.75),
                              letterSpacing: 0.5,
                            ),
                          ),
                          SizedBox(height: 0.4.h),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              // A screen title, not a greeting. The dashboard
                              // tab already says hello by name; repeating it on
                              // every tab is noise, and it pushed the header
                              // wider than the week strip below it.
                              L.t('My Workouts', 'تماريني'),
                              style: TextStyle(
                                fontSize: 20.sp,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        // My Log — full workout history (always available).
                        Pressable(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const WorkoutLogScreen(),
                            ),
                          ),
                          child: Container(
                            width: 11.w,
                            height: 11.w,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.20),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.history_rounded,
                              color: Colors.white,
                              size: 20.sp,
                            ),
                          ),
                        ),
                        if (!planPrefs.lockedByCoach) ...[
                          SizedBox(width: 2.w),
                          // Edit Plan
                          Pressable(
                            onTap: () {
                              final setupData = ref
                                  .read(splitSetupDataProvider)
                                  .value;
                              if (setupData != null &&
                                  setupData.planStartDate != null) {
                                final startDate = setupData.planStartDate!;
                                final startOfPlan = DateTime(
                                  startDate.year,
                                  startDate.month,
                                  startDate.day,
                                );
                                final endOfPlan = startOfPlan.add(
                                  const Duration(days: 7),
                                );
                                final now = DateTime.now();

                                if (now.isAfter(
                                      startOfPlan.subtract(
                                        const Duration(days: 1),
                                      ),
                                    ) &&
                                    now.isBefore(endOfPlan)) {
                                  final history = ref.read(
                                    workoutHistoryProvider,
                                  );
                                  final hasCompletedSession = history.any((
                                    session,
                                  ) {
                                    if (session.timestampIso == null)
                                      return false;
                                    try {
                                      final sessionDate = DateTime.parse(
                                        session.timestampIso!,
                                      );
                                      return sessionDate.isAfter(
                                        startOfPlan.subtract(
                                          const Duration(seconds: 1),
                                        ),
                                      );
                                    } catch (_) {
                                      return false;
                                    }
                                  });

                                  if (hasCompletedSession) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'already_started_week'.tr(context),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        backgroundColor: const Color(
                                          0xFF1C1C1E,
                                        ),
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        margin: EdgeInsets.all(4.w),
                                      ),
                                    );
                                    return;
                                  }
                                }
                              }
                              ref
                                  .read(splitSetupStatusProvider.notifier)
                                  .resetSetup();
                            },
                            child: Container(
                              width: 11.w,
                              height: 11.w,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.20),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.tune_rounded,
                                color: Colors.white,
                                size: 20.sp,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
                    SizedBox(height: 2.6.h),
                    _buildWeekStrip(context, generatedPlan, todayIndex),
                  ],
                ),
              ),

              // Plan source: choose / switch between coach plan and own plan.
              const PlanSourceBanner(),

              // Today Card
              routinesAsync.when(
                data: (routines) {
                  if (routines.isEmpty) return const SizedBox();
                  if (completedSessionToday != null)
                    return _buildTodayCompletedCard(
                      completedSessionToday,
                      context,
                    );

                  final planPrefs =
                      ref.watch(planSourceProvider).asData?.value ??
                      const PlanPrefs();

                  // ── COACH PLAN ─────────────────────────────────────────────
                  // Fully independent of the player's own split — show the
                  // coach's workout for the REAL weekday. Never gated by the
                  // self plan's day/rest schedule (that gating was the "mixing":
                  // a coach workout hidden on the self plan's rest day, etc.).
                  if (planPrefs.isCoach) {
                    const wd = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
                    // Resolved through the player's swaps, not the raw
                    // calendar weekday. Rescheduling used to be invisible on a
                    // coach plan: the sheet saved the swap and this line kept
                    // asking for today's real weekday, so the card never moved.
                    //
                    // The coach's WORKOUTS are untouched — only which day they
                    // land on moves, and only for this player.
                    final coachSwaps = ref
                            .watch(splitSetupDataProvider)
                            .value
                            ?.swappedDates ??
                        const <String, String>{};
                    final effToday =
                        effectiveWorkoutDate(coachSwaps, DateTime.now());
                    // effectiveCoachPlanProvider, not coachPlanProvider:
                    // the player's own edits are laid over the coach's days.
                    final coachRoutine = ref
                        .watch(effectiveCoachPlanProvider)
                        .routineFor(wd[effToday.weekday - 1]);
                    if (coachRoutine != null) {
                      return _buildTodayCard(
                        context,
                        ref,
                        coachRoutine,
                        recoveryScore,
                        fromCoach: true,
                      );
                    }
                    // Coach didn't assign a workout for today → rest day.
                    return _buildRestDayCard(context, ref);
                  }

                  // ── SELF PLAN ──────────────────────────────────────────────
                  // The player's own generated plan only — coach data untouched.
                  final setupDataData = ref.read(splitSetupDataProvider).value;
                  final planStartDateData =
                      setupDataData?.planStartDate ?? DateTime.now();
                  final nowData = DateTime.now();
                  final diffData =
                      DateTime(nowData.year, nowData.month, nowData.day)
                          .difference(
                            DateTime(
                              planStartDateData.year,
                              planStartDateData.month,
                              planStartDateData.day,
                            ),
                          )
                          .inDays;
                  final indexData = diffData >= 0 ? (diffData % 7) : 0;
                  final today = generatedPlan.isNotEmpty
                      ? generatedPlan[indexData]
                      : null;

                  if (today == null ||
                      today.isRest ||
                      today.assignedRoutineId == null) {
                    return _buildRestDayCard(context, ref);
                  }

                  // Custom: the player logs the day's chosen muscles through a
                  // restricted Quick Log (must train exactly those muscles).
                  if (setupDataData?.splitType == 'custom') {
                    return _buildCustomDayCard(context, today.categories);
                  }

                  final routine =
                      generatedRoutines[today.assignedRoutineId] ??
                      routines.firstWhere(
                        (r) => r.id == today.assignedRoutineId,
                        orElse: () => routines.first,
                      );
                  return _buildTodayCard(context, ref, routine, recoveryScore);
                },
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (err, stack) => Center(
                  child: Text("${'error_loading_routines'.tr(context)}: $err"),
                ),
              ),

              SizedBox(height: 2.h),

              // Upcoming Strip
              _buildUpcomingStrip(ref, context),

              SizedBox(height: 2.h),

              // History Strip
              _buildHistoryStrip(ref, context),
            ],
          ),
        ),
      ),
      ),
    );
  }

  /// The CURRENT CALENDAR WEEK across the top of the header, Saturday first.
  ///
  /// It used to be a rolling seven days starting today, which meant the row
  /// re-flowed every morning and never matched a week anyone recognises: on a
  /// Wednesday it read WED-THU-FRI-SAT-SUN-MON-TUE, with two different weeks
  /// side by side and no visible boundary between them.
  ///
  /// Now it is one week, Saturday through Friday, the way the calendar runs
  /// here. Today keeps its white highlight but no longer sits at the left
  /// edge; it moves across the row as the week passes, and the row rolls over
  /// to the next Saturday once Friday is done.
  ///
  /// Read-only. Selecting a day would mean introducing a "viewed day" separate
  /// from "today", and every card below is built around today.
  Widget _buildWeekStrip(
    BuildContext context,
    List<WorkoutDay> generatedPlan,
    int todayIndex,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    const daysEn = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    const daysAr = ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'];

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // Back up to this week's Saturday.
    //
    // DateTime.weekday is 1=Mon … 6=Sat, 7=Sun, so Saturday is 6 and the
    // distance back to it is (weekday + 1) % 7: Sat→0, Sun→1, Mon→2 … Fri→6.
    final weekStart = today.subtract(Duration(days: (today.weekday + 1) % 7));

    // Where today sits inside the plan's own 7-day cycle. The strip's first
    // chip is `daysFromToday` behind it, and the cycle wraps — so a chip for a
    // past day this week still shows the right dot.
    final planLen = generatedPlan.isEmpty ? 1 : generatedPlan.length;

    return SizedBox(
      height: 9.h,
      child: Row(
        children: List.generate(7, (offset) {
          final date = weekStart.add(Duration(days: offset));
          final isToday = date == today;

          // Signed distance from today, mapped onto the plan cycle. The extra
          // `+ planLen` keeps the modulo non-negative for the days that have
          // already passed — Dart's % on a negative left operand returns a
          // non-negative result, but being explicit costs nothing and says so.
          final daysFromToday = date.difference(today).inDays;
          final planIndex =
              ((todayIndex + daysFromToday) % planLen + planLen) % planLen;

          // Empty plan → no dots, but the dates still render. A player on a
          // coach plan has no generatedPlan at all and must not see a blank row.
          final planDay =
              generatedPlan.isEmpty ? null : generatedPlan[planIndex];
          final trains = planDay != null && !planDay.isRest;

          // Days already gone this week. The old strip started at today, so a
          // past day could not appear in it at all; a fixed Sat–Fri week means
          // half the row is behind the player by Wednesday, and a row where
          // yesterday looks exactly like tomorrow is a row you have to read
          // twice to find today in.
          final isPast = date.isBefore(today);

          return Expanded(
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: 0.6.w),
              decoration: BoxDecoration(
                color: isToday
                    ? Colors.white
                    : Colors.white.withValues(alpha: isPast ? 0.07 : 0.16),
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    isAr
                        ? daysAr[date.weekday - 1]
                        : daysEn[date.weekday - 1],
                    style: TextStyle(
                      fontSize: 9.5.sp,
                      fontWeight: FontWeight.w700,
                      color: isToday
                          ? kBrandOrange.withValues(alpha: 0.75)
                          : Colors.white.withValues(alpha: isPast ? 0.4 : 0.75),
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    '${date.day}',
                    // Same strut treatment as the wizard's day tiles: Tajawal
                    // ships no Latin digits, so the numeral comes from a
                    // fallback face whose descent would otherwise push it high.
                    strutStyle: StrutStyle(
                      fontSize: 15.sp,
                      height: 1.0,
                      leading: 0,
                      forceStrutHeight: true,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                      leadingDistribution: TextLeadingDistribution.even,
                      color: isToday
                          ? kBrandOrange
                          : Colors.white.withValues(alpha: isPast ? 0.45 : 1),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  // A dot marks a training day; a rest day gets a transparent
                  // one of the same size so the numerals stay on one baseline.
                  Container(
                    width: 1.4.w,
                    height: 1.4.w,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: !trains
                          ? Colors.transparent
                          : (isToday
                                ? kBrandOrange
                                : Colors.white.withValues(alpha: 0.9)),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildCoachSessionBanner(BuildContext context, CoachSession session) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final timeStr = DateFormat('EEE, MMM d · h:mm a').format(session.sessionAt);
    return Container(
      margin: EdgeInsetsDirectional.only(start: 4.4.w, end: 4.4.w, bottom: 2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: Icon(Icons.alarm_rounded, color: Colors.white, size: 18.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isAr ? 'جلستك مع الكوتش' : 'Your coach session',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  timeStr,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRestDayCard(BuildContext context, WidgetRef ref) {
    // Same anatomy as a timeline row below — icon square, title, sub-line — so
    // today reads as part of the same schedule rather than a separate banner.
    // It is bigger and carries a "TODAY" tag; that is the only difference.
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return _todayShell(
      context: context,
      tag: 'today_ai_coach_plan'.tr(context),
      icon: Icons.nightlight_round,
      iconColor: const Color(0xFF34C759),
      title: 'rest_day'.tr(context),
      subtitle: 'rest_day_desc'.tr(context),
      // A rest day used to carry no action whatsoever, which made the day swap
      // a one-way door: the moment today became a rest day, the pencil that
      // opens the scheduler went with the training card, and there was no way
      // to move the workout back or send it somewhere else.
      extra: Padding(
        padding: EdgeInsets.only(top: 2.h),
        child: Pressable(
          behavior: HitTestBehavior.opaque,
          onTap: () => RoutineEditBottomSheet.showReschedule(context, ref),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 1.6.h),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.swap_horiz_rounded,
                  size: 17.sp,
                  color: kBrandOrange,
                ),
                SizedBox(width: 2.w),
                Text(
                  isArabic ? 'تبديل اليوم' : 'Swap the day',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: kBrandOrange,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The shared frame for whatever today happens to be.
  ///
  /// Light surface, orange TODAY tag, rounded icon tile — matching the schedule
  /// cards underneath. [extra] is where a training day hangs its stats row and
  /// start button; a rest day passes nothing.
  Widget _todayShell({
    required BuildContext context,
    required String tag,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    Widget? extra,
    // Orange for a day still ahead of you; green once it's done. The pill is
    // the only thing that changes colour — the card itself stays identical so
    // today keeps reading as one card whatever state it's in.
    Color tagColor = kBrandOrange,
    String? tagLabel,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F5F7),
        borderRadius: BorderRadius.circular(5.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 2.6.w,
                  vertical: 0.4.h,
                ),
                decoration: BoxDecoration(
                  color: tagColor,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  tagLabel ?? L.t('TODAY', 'اليوم'),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF8E8E93),
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.8.h),
          Row(
            children: [
              Container(
                width: 14.w,
                height: 14.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Icon(icon, color: iconColor, size: 24.sp),
              ),
              SizedBox(width: 3.4.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Two lines, not one. Routine names run long ("Shoulders
                    // & Arms", "Full Body Strength") and a single clipped line
                    // hid the half that identified the session.
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 23.sp,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF0D0D0F),
                        letterSpacing: -0.5,
                        height: 1.15,
                      ),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF6E6E73),
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (extra != null) extra,
        ],
      ),
    );
  }

  // Shown when the player follows their coach's plan and today is a coach
  // training day, but the coach hasn't added exercises for it yet — instead
  // of silently showing the auto-generated plan under a "coach" label.
  Widget _buildCoachPendingCard(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return _todayShell(
      context: context,
      tag: isArabic ? 'خطة مدرّبك 🧑‍🏫' : "YOUR COACH'S PLAN 🧑‍🏫",
      icon: Icons.hourglass_empty_rounded,
      iconColor: kBrandOrange,
      title: isArabic ? 'لسا ما حط تمارين' : 'Not set yet',
      subtitle: isArabic
          ? 'مدرّبك حدّد اليوم كيوم تمرين، بس لسا ما ضاف التمارين.'
          : "Your coach marked today as a training day but hasn't added exercises yet.",
    );
  }

  Widget _buildTodayCard(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
    int recoveryScore, {
    bool fromCoach = false,
  }) {
    int totalSets = routine.exercises.fold(0, (sum, ex) => sum + ex.sets);
    int estTime = totalSets * 3; // Approx 3 mins per set including rest
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final lockedByCoach =
        ref.watch(planSourceProvider).asData?.value.lockedByCoach ?? false;
    final canEditRoutine = !fromCoach || !lockedByCoach;

    return _todayShell(
      context: context,
      tag: fromCoach
          ? (isArabic ? 'خطة مدرّبك 🧑‍🏫' : "YOUR COACH'S PLAN 🧑‍🏫")
          : 'today_ai_coach_plan'.tr(context),
      icon: Icons.fitness_center_rounded,
      iconColor: kBrandOrange,
      title: routine.routineName,
      subtitle: routine.description,
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 2.h),

          // ── Stats ────────────────────────────────────────────────────────
          // Four figures on one light row instead of the old black slab. Same
          // numbers, same order.
          Container(
            padding: EdgeInsets.symmetric(vertical: 1.6.h, horizontal: 2.w),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStat(
                  routine.exercises.length.toString(),
                  'exercises'.tr(context),
                ),
                _buildStat(
                  '$estTime ${'min'.tr(context)}',
                  'est_time'.tr(context),
                ),
                _buildStat('~480', 'calories'.tr(context)),
                _buildStat(totalSets.toString(), 'sets'.tr(context)),
              ],
            ),
          ),
          SizedBox(height: 1.6.h),

          // ── Recovery + muscle group ──────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.2.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '$recoveryScore%',
                        style: TextStyle(
                          fontSize: 17.sp,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFF34C759),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Expanded(
                        child: Text(
                          'recovery'.tr(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF8E8E93),
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      // The bar the old badge carried, kept — a bare percentage
                      // reads as a score, the bar says how full it is.
                      Container(
                        width: 10.w,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E5EA),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          width: (recoveryScore / 100) * 10.w,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFF34C759),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 3.4.w,
                  vertical: 1.2.h,
                ),
                decoration: BoxDecoration(
                  color: kBrandOrange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Text(
                  routine.category,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: kBrandOrange,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),

          // ── First exercise + "N more" ────────────────────────────────────
          ...routine.exercises
              .take(1)
              .map(
                (ex) => Padding(
                  padding: EdgeInsets.only(bottom: 1.2.h),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Color(0xFF34C759),
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 2.5.w),
                      Expanded(
                        child: Text(
                          ex.name,
                          style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF0D0D0F),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        '${ex.sets}${'sets_label'.tr(context)} × ${ex.reps}',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8E8E93),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          if (routine.exercises.length > 1)
            Pressable(
              onTap: () => _showRoutineDetails(context, routine),
              child: Padding(
                padding: EdgeInsets.only(bottom: 1.4.h),
                child: Text(
                  '+${routine.exercises.length - 1} ${'more_exercises'.tr(context)}',
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    color: kBrandOrange,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),

          // ── Actions ──────────────────────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: Pressable(
                  onTap: () {
                    runIfSubscriptionActive(ref, context, () {
                      context.push(
                        '/active-session',
                        extra: {
                          'routine': routine,
                          'source': fromCoach ? 'coach' : 'self',
                        },
                      );
                    });
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.8.h),
                    decoration: BoxDecoration(
                      color: kBrandOrange,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 18.sp,
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          'start_workout'.tr(context),
                          style: TextStyle(
                            fontSize: 17.5.sp,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Editing the WORKOUT is what a coach lock forbids.
              //
              // Moving the workout to another DAY is not editing it — the
              // exercises, sets and reps stay exactly as the coach wrote them;
              // only which day the player does them on changes. A lock that
              // also froze the calendar meant a player who could not train
              // Wednesday had no option but to miss the session entirely,
              // which serves nobody: the coach loses the workout, not just
              // the day.
              //
              // So the pencil (full editor) still obeys the lock, and a
              // dedicated swap button takes its place when locked.
              SizedBox(width: 2.w),
              Pressable(
                onTap: () {
                  if (canEditRoutine) {
                    RoutineEditBottomSheet.show(context, ref, routine);
                  } else {
                    RoutineEditBottomSheet.showReschedule(context, ref);
                  }
                },
                child: Container(
                  width: 13.w,
                  height: 13.w,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    canEditRoutine
                        ? Icons.edit_outlined
                        : Icons.swap_horiz_rounded,
                    color: const Color(0xFF3A3A3C),
                    size: 16.sp,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStat(String val, String lbl) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: const Color(0xFF0D0D0F),
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          lbl,
          style: TextStyle(
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF8E8E93),
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }

  Widget _buildCustomDayCard(BuildContext context, List<String> dayMuscles) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final label = dayMuscles.isEmpty
        ? (isArabic ? 'يوم تمرين' : 'Workout')
        : dayMuscles.join(' + ');
    return Pressable(
      onTap: () => context.push('/quick-log', extra: dayMuscles),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.4.w),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.2.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(
            color: const Color(0xFFD1D1D6),
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(
                color: const Color(0xFFF5F5F7),
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: Icon(
                Icons.add_rounded,
                color: kBrandOrange,
                size: 20.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${isArabic ? 'تسجيل تمرين' : 'Log workout'} — $label',
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF1C1C1E),
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    isArabic
                        ? 'لازم تختار كل عضلات اليوم'
                        : 'Train all of today\'s muscles',
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: const Color(0xFF8E8E93),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: const Color(0xFFD1D1D6),
              size: 14.sp,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickLog(BuildContext context) {
    return Pressable(
      onTap: () {
        // Need BuildContext, we are inside a widget that has it but we should pass it or use ConsumerWidget context
      },
      child: Builder(
        builder: (context) {
          return GestureDetector(
            onTap: () => context.push('/quick-log'),
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: 4.4.w),
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4.w),
                border: Border.all(
                  color: const Color(0xFFD1D1D6),
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F7),
                      borderRadius: BorderRadius.circular(2.5.w),
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      color: kBrandOrange,
                      size: 20.sp,
                    ),
                  ),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'quick_log_free_session'.tr(context),
                          style: TextStyle(
                            fontSize: 17.sp,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1C1C1E),
                          ),
                        ),
                        SizedBox(height: 0.3.h),
                        Text(
                          'train_what_you_want'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: const Color(0xFF8E8E93),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: const Color(0xFFC7C7CC),
                    size: 18.sp,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHistoryStrip(WidgetRef ref, BuildContext context) {
    final history = ref.watch(workoutHistoryProvider);

    final now = DateTime.now();
    final offsetFromSaturday = (now.weekday + 1) % 7;
    final startOfWeek = now.subtract(Duration(days: offsetFromSaturday));
    final startOfWeekDate = DateTime(
      startOfWeek.year,
      startOfWeek.month,
      startOfWeek.day,
    );

    final List<CompletedSession> filteredHistory = [];
    final Set<String> seenRoutines = {};

    for (final item in history) {
      if (item.timestamp != null) {
        final sDate = item.timestamp!;
        final sDay = DateTime(sDate.year, sDate.month, sDate.day);

        // Include only sessions from the current week
        if (!sDay.isBefore(startOfWeekDate)) {
          // Deduplicate by routine name
          if (!seenRoutines.contains(item.routineName)) {
            filteredHistory.add(item);
            seenRoutines.add(item.routineName);
          }
        }
      }
    }

    // ── Missed scheduled sessions (coach plan) ────────────────────────────────
    // A coach-plan training day earlier THIS WEEK with no session logged on
    // that date shows up here as a gray "missed" card, so a skipped day is
    // visible instead of silently vanishing (today's own workout lives in the
    // big card above and is never "missed" until the day ends).
    final planPrefs =
        ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();
    final coachPlan = ref.watch(effectiveCoachPlanProvider);
    final missed = <Map<String, dynamic>>[];
    const wd = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    if (planPrefs.isCoach && coachPlan.isNotEmpty) {
      for (int i = 1; i <= 6; i++) {
        final d = now.subtract(Duration(days: i));
        final day = DateTime(d.year, d.month, d.day);
        if (day.isBefore(startOfWeekDate)) break;
        // Same resolution as the card above — otherwise a day the player
        // deliberately moved would be reported back to them as missed.
        final effDay = effectiveWorkoutDate(
          ref.watch(splitSetupDataProvider).value?.swappedDates ??
              const <String, String>{},
          day,
        );
        final routine = coachPlan.routineFor(wd[effDay.weekday - 1]);
        if (routine == null) continue;
        final played = history.any((h) => h.isOnLocalDate(day));
        if (!played) {
          missed.add({
            'day': day,
            'routineName': routine.routineName,
            'routineId': routine.id,
            'dayName': wd[day.weekday - 1],
          });
        }
      }
    } else {
      // Self / AI plan: the same "you skipped this" surface, driven by the
      // player's own chosen training weekdays. Previously missed cards only
      // ever appeared in coach mode, so a skipped day on a self-built split
      // vanished silently instead of being called out.
      final setup = ref.watch(splitSetupDataProvider).value;
      final trainingDays = setup?.trainingDays ?? const <String>[];
      final plan = ref.watch(generatedPlanProvider);
      if (trainingDays.isNotEmpty) {
        for (int i = 1; i <= 6; i++) {
          final d = now.subtract(Duration(days: i));
          final day = DateTime(d.year, d.month, d.day);
          if (day.isBefore(startOfWeekDate)) break;
          final dayKey = wd[day.weekday - 1];
          if (!trainingDays.contains(dayKey)) continue;
          final played = history.any((h) => h.isOnLocalDate(day));
          if (played) continue;

          // Resolve the routine this weekday is actually assigned. The plan
          // repeats weekly, so the entry for this weekday names the session
          // that was missed ("Upper Body") instead of a generic label.
          WorkoutDay? planned;
          for (final pd in plan) {
            if (pd.dayName == dayKey && !pd.isRest) {
              planned = pd;
              break;
            }
          }
          final muscles = setup?.customDayMuscles[dayKey] ?? const <String>[];
          missed.add({
            'day': day,
            'routineName': planned?.assignedRoutineName ??
                planned?.title ??
                (muscles.isNotEmpty
                    ? muscles.join(' · ')
                    : L.t('Workout', 'تمرين')),
            'routineId': planned?.assignedRoutineId,
            'dayName': dayKey,
          });
        }
      }
    }

    // Merge completed + missed, newest first.
    final entries = <Map<String, dynamic>>[
      for (final s in filteredHistory)
        {
          'type': 'done',
          'session': s,
          'day': s.timestamp!,
        },
      for (final m in missed) {'type': 'missed', ...m},
    ]..sort((a, b) => (b['day'] as DateTime).compareTo(a['day'] as DateTime));

    if (entries.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: 4.4.w),
        child: Text(
          'no_recent_sessions'.tr(context),
          style: TextStyle(fontSize: 13.sp, color: const Color(0xFF8E8E93)),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(context, 'recent_sessions'.tr(context)),
        SizedBox(height: 1.5.h),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 4.4.w),
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            final locale = Localizations.localeOf(context).languageCode;
            final isLast = index == entries.length - 1;

            // ── Missed ────────────────────────────────────────────────────
            if (entry['type'] == 'missed') {
              final day = entry['day'] as DateTime;
              final missedRoutineId = entry['routineId'] as String?;
              return _timelineRow(
                context: context,
                // A missed day has no completion time — it never happened. The
                // gutter shows the date instead of a clock that would be a
                // fabrication.
                time: DateFormat('d/M').format(day),
                subLabel: DateFormat('EEE', locale).format(day).toUpperCase(),
                icon: Icons.close_rounded,
                title: '${entry['routineName']}',
                chips: ['session_missed_label'.tr(context)],
                accent: const Color(0xFFFF3B30),
                isLast: isLast,
                onTap: () {
                  // Read-only peek at what the skipped session contained —
                  // same view-only mode the upcoming cards open in.
                  if (missedRoutineId == null) return;
                  final all = [
                    ...ref.read(resolvedRoutinesProvider),
                    ...ref.read(msRoutinesProvider).asData?.value ??
                        const <RoutineModel>[],
                  ];
                  RoutineModel? routine;
                  for (final r in all) {
                    if (r.id == missedRoutineId) {
                      routine = r;
                      break;
                    }
                  }
                  if (routine == null) return;
                  context.push(
                    '/active-session',
                    extra: {
                      'routine': routine,
                      'isViewOnly': true,
                      'scheduledDay': entry['dayName'],
                    },
                  );
                },
              );
            }

            // ── Completed ─────────────────────────────────────────────────
            final item = entry['session'] as CompletedSession;
            // The one place in this screen with a genuinely per-row time: the
            // moment the session was actually finished.
            final finishedAt = item.timestamp!.toLocal();

            return _timelineRow(
              context: context,
              time: DateFormat('HH:mm').format(finishedAt),
              // Viewer-locale day label ("SAT 11") derived from the timestamp —
              // the stored dayName string is frozen in whatever language logged
              // it, and appending the date's day again used to render
              // "SAT 11 11".
              subLabel: item.localDayLabel(locale),
              icon: Icons.check_rounded,
              title: item.routineName,
              chips: [
                '${item.completedSets} ${'sets'.tr(context).toLowerCase()}',
                '${item.durationMinutes} ${'min'.tr(context)}',
              ],
              accent: const Color(0xFF34C759),
              isLast: isLast,
            );
          },
        ),
      ],
    );
  }

  Widget _buildUpcomingStrip(WidgetRef ref, BuildContext context) {
    final generatedPlan = ref.watch(generatedPlanProvider);
    final routinesAsync = ref.watch(msRoutinesProvider);
    final generatedRoutines = ref.watch(generatedRoutinesProvider);
    // Coach mode: preview the coach's workouts for the upcoming days too.
    final planPrefs =
        ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();
    // The coach's days WITH this player's edits over them, so the strip agrees
    // with the card the player will actually open.
    final coachPlan = ref.watch(effectiveCoachPlanProvider);

    // Future training days. The coach plan has its OWN weekly schedule, so in
    // coach mode we build the preview straight from the coach's assigned
    // weekdays over the next 7 days — never from the player's own split (that
    // overlay was the "mixing"). In self mode we use the player's own plan.
    // Upcoming sessions stay inside the CURRENT week (Saturday → Friday).
    // Previously this ran a rolling 7 days from today, so late in the week it
    // filled up with next week's dates — the plan appeared to skip ahead
    // instead of finishing the week the user is actually in.
    const wd = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final now = DateTime.now();
    final offsetFromSaturday = (now.weekday + 1) % 7;
    final daysLeftThisWeek = 6 - offsetFromSaturday; // 0 on Friday

    final List<WorkoutDay> futureDays;
    if (planPrefs.isCoach) {
      final out = <WorkoutDay>[];
      // TOMORROW through the end of this week. Today is deliberately NOT in
      // this strip: its one home is the big playable card above — putting it
      // here too duplicated it, opened as view-only when tapped, and kept
      // showing after it was already played.
      final stripSwaps =
          ref.watch(splitSetupDataProvider).value?.swappedDates ??
              const <String, String>{};
      for (int i = 1; i <= daysLeftThisWeek; i++) {
        final date = now.add(Duration(days: i));
        // The workout that will actually run on `date`…
        final effDate = effectiveWorkoutDate(stripSwaps, date);
        final r = coachPlan.routineFor(wd[effDate.weekday - 1]);
        if (r != null) {
          out.add(WorkoutDay(
            // …but still labelled with the REAL day, which is where the
            // player will show up. Naming it after the swap source would put
            // "WED" on a card sitting under Sunday's date.
            dayName: wd[date.weekday - 1],
            date: DateFormat('MMM d').format(date),
            title: r.routineName,
            categories: const [],
          ));
        }
      }
      futureDays = out;
    } else {
      // Same window for the self/AI plan: only weekdays that still fall
      // between tomorrow and this week's Friday.
      final remainingKeys = <String>{
        for (int i = 1; i <= daysLeftThisWeek; i++)
          wd[now.add(Duration(days: i)).weekday - 1],
      };
      futureDays = generatedPlan
          .skip(1)
          .where((d) =>
              !d.isRest &&
              d.assignedRoutineId != null &&
              remainingKeys.contains(d.dayName))
          .toList();
    }

    if (futureDays.isEmpty) {
      return const SizedBox();
    }

    // The player's own reminder hour — a real setting, not an invented time.
    // It is ONE hour for the whole plan, so every upcoming row shows it; that
    // is genuinely when the app will nudge them.
    final setup = ref.watch(splitSetupDataProvider).value;
    final reminder = _reminderClock(setup?.reminderHour, setup?.reminderMinute);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(context, 'upcoming_sessions'.tr(context)),
        SizedBox(height: 1.5.h),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 4.4.w),
          itemCount: futureDays.length,
          itemBuilder: (context, index) {
            final day = futureDays[index];
            return routinesAsync.when(
              data: (routines) {
                final coachRoutine = planPrefs.isCoach
                    ? coachPlan.routineFor(day.dayName)
                    : null;
                final routine =
                    coachRoutine ??
                    generatedRoutines[day.assignedRoutineId] ??
                    routines.firstWhere(
                      (r) => r.id == day.assignedRoutineId,
                      orElse: () => routines.first,
                    );

                int totalSets = routine.exercises.fold(
                  0,
                  (sum, ex) => sum + ex.sets,
                );
                int estTime = totalSets * 3;

                return _timelineRow(
                  context: context,
                  time: reminder,
                  subLabel: '${day.dayName} ${day.date.split(' ').last}',
                  icon: Icons.fitness_center_rounded,
                  title: routine.routineName,
                  chips: [
                    '$totalSets ${'sets'.tr(context).toLowerCase()}',
                    '$estTime ${'min'.tr(context)}',
                  ],
                  isLast: index == futureDays.length - 1,
                  onTimeTap: () => _pickReminderTime(context, ref),
                  onTap: () {
                    context.push(
                      '/active-session',
                      extra: {
                        'routine': routine,
                        'isViewOnly': true,
                        'scheduledDay': day.dayName,
                      },
                    );
                  },
                );
              },
              loading: () => const SizedBox(),
              error: (_, __) => const SizedBox(),
            );
          },
        ),
      ],
    );
  }

  // ── Timeline pieces ─────────────────────────────────────────────────────────

  /// "18:00" from the player's saved reminder, or the app-wide default.
  ///
  /// Mirrors split_setup_provider's own fallback (ReminderDefaults.workoutTime)
  /// so the row never shows a time the alarm would not actually fire at.
  String _reminderClock(int? hour, int? minute) {
    final h = hour ?? ReminderDefaults.workoutTime.hour;
    final m = minute ?? ReminderDefaults.workoutTime.minute;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  /// Opens a time picker and re-arms the weekly workout reminders.
  ///
  /// This is the ONE reminder hour the plan has — SplitSetupData carries a
  /// single reminderHour/reminderMinute, not one per weekday — so editing it
  /// from any row moves every upcoming row. The sheet title says so outright
  /// rather than letting the player discover it by surprise.
  ///
  /// setReminderTime already persists the value AND calls
  /// _rescheduleWorkoutAlarms, which cancels every weekday slot and re-schedules
  /// one per training day. Nothing here schedules anything itself.
  Future<void> _pickReminderTime(BuildContext context, WidgetRef ref) async {
    final setup = ref.read(splitSetupDataProvider).value;
    final initial = TimeOfDay(
      hour: setup?.reminderHour ?? ReminderDefaults.workoutTime.hour,
      minute: setup?.reminderMinute ?? ReminderDefaults.workoutTime.minute,
    );

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: L.t(
        'Workout reminder — applies to every training day',
        'تذكير التمرين — يسري على كل أيام التمرين',
      ),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: Theme.of(ctx).colorScheme.copyWith(
            primary: kBrandOrange,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null || !context.mounted) return;

    await ref
        .read(splitSetupDataProvider.notifier)
        .setReminderTime(
          picked,
          // Localised here because the notifier has no BuildContext.
          title: L.t('Workout time!', 'وقت التمرين!'),
          body: L.t(
            "It's time for today's training session — let's go!",
            'حان وقت تمرين اليوم — يلا نبدأ!',
          ),
        );

    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          L.t(
            'Reminder set for ${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')} on every training day.',
            'تم ضبط التذكير على ${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')} في كل يوم تمرين.',
          ),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18.sp,
          fontWeight: FontWeight.w900,
          color: const Color(0xFF0D0D0F),
          letterSpacing: -0.3,
        ),
      ),
    );
  }

  /// One row of the schedule timeline: clock gutter, dashed connector, card.
  Widget _timelineRow({
    required BuildContext context,
    required String time,
    required String subLabel,
    required IconData icon,
    required String title,
    required List<String> chips,
    required bool isLast,
    Color accent = kBrandOrange,
    VoidCallback? onTap,
    /// Non-null makes the clock editable. Null leaves it a plain label — which
    /// is what a completed or missed session needs, since its time already
    /// happened and cannot be scheduled.
    VoidCallback? onTimeTap,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Gutter ────────────────────────────────────────────────────────
          SizedBox(
            width: 15.w,
            child: Column(
              children: [
                Pressable(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTimeTap,
                  child: Column(
                    children: [
                      Container(
                        width: 8.w,
                        height: 8.w,
                        decoration: BoxDecoration(
                          // Tappable rows get the brand tint so the clock reads
                          // as a control, not a label. Past sessions keep the
                          // grey disc — their time is history, not a setting.
                          color: onTimeTap == null
                              ? const Color(0xFFF5F5F7)
                              : kBrandOrange.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          onTimeTap == null
                              ? Icons.schedule_rounded
                              : Icons.edit_calendar_rounded,
                          size: 13.sp,
                          color: onTimeTap == null
                              ? const Color(0xFF8E8E93)
                              : kBrandOrange,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        time,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: onTimeTap == null
                              ? const Color(0xFF3A3A3C)
                              : kBrandOrange,
                        ),
                      ),
                    ],
                  ),
                ),
                // The connector runs from under the clock to the next row.
                // Expanded inside an IntrinsicHeight Row makes it exactly as
                // tall as the card beside it, whatever that card's height.
                if (!isLast)
                  Expanded(
                    child: CustomPaint(
                      painter: _DashedLinePainter(),
                      child: const SizedBox(width: 1),
                    ),
                  ),
              ],
            ),
          ),

          // ── Card ──────────────────────────────────────────────────────────
          Expanded(
            child: Pressable(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Container(
                margin: EdgeInsets.only(bottom: 1.6.h),
                padding: EdgeInsets.all(3.4.w),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(4.5.w),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Icon(icon, size: 18.sp, color: accent),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF0D0D0F),
                              letterSpacing: -0.2,
                              height: 1.2,
                            ),
                          ),
                          SizedBox(height: 0.6.h),
                          Row(
                            children: [
                              for (var i = 0; i < chips.length; i++) ...[
                                if (i > 0) ...[
                                  SizedBox(width: 1.6.w),
                                  Text(
                                    '·',
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      color: const Color(0xFFB0B0B5),
                                    ),
                                  ),
                                  SizedBox(width: 1.6.w),
                                ],
                                Flexible(
                                  child: Text(
                                    chips[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5.sp,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF6E6E73),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      subLabel,
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF8E8E93),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRoutineDetails(BuildContext context, RoutineModel routine) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _buildRoutineDetailsSheet(context, routine),
    );
  }

  Widget _buildRoutineDetailsSheet(BuildContext context, RoutineModel routine) {
    return Container(
      height: 78.h,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A grab handle, not a black slab: the sheet is white throughout now,
          // so the header no longer needs to announce itself as a separate
          // surface.
          Container(
            padding: EdgeInsets.fromLTRB(5.w, 1.6.h, 5.w, 2.h),
            child: Column(
              children: [
                Container(
                  width: 12.w,
                  height: 0.5.h,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5E5EA),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                SizedBox(height: 2.h),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 3.w,
                              vertical: 0.4.h,
                            ),
                            decoration: BoxDecoration(
                              color: kBrandOrange.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              routine.category,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w800,
                                color: kBrandOrange,
                              ),
                            ),
                          ),
                          SizedBox(height: 1.h),
                          Text(
                            routine.routineName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 22.sp,
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF0D0D0F),
                              letterSpacing: -0.4,
                              height: 1.15,
                            ),
                          ),
                          SizedBox(height: 0.6.h),
                          Text(
                            '${routine.exercises.length} ${'exercises'.tr(context)}',
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8E8E93),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Pressable(
                      onTap: () => Navigator.pop(context),
                      child: Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF5F5F7),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: const Color(0xFF3A3A3C),
                          size: 16.sp,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              // Extra bottom padding + the device's bottom inset so the last
              // exercise never hides under the phone's navigation bar.
              padding: EdgeInsets.fromLTRB(
                5.w,
                5.w,
                5.w,
                5.w + 4.h + MediaQuery.of(context).viewPadding.bottom,
              ),
              itemCount: routine.exercises.length,
              itemBuilder: (ctx, idx) {
                final ex = routine.exercises[idx];
                return Container(
                  margin: EdgeInsets.only(bottom: 1.4.h),
                  padding: EdgeInsets.all(3.4.w),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F5F7),
                    borderRadius: BorderRadius.circular(4.5.w),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10.w,
                        height: 10.w,
                        decoration: BoxDecoration(
                          color: kBrandOrange,
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${idx + 1}',
                          // Same strut fix as everywhere else: Tajawal has no
                          // Latin digits, so the numeral comes from a fallback
                          // face and would otherwise sit high in its box.
                          strutStyle: StrutStyle(
                            fontSize: 14.sp,
                            height: 1.0,
                            leading: 0,
                            forceStrutHeight: true,
                            leadingDistribution:
                                TextLeadingDistribution.even,
                          ),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                            leadingDistribution:
                                TextLeadingDistribution.even,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      SizedBox(width: 3.5.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ex.name,
                              // Exercise names in this library run very long
                              // ("Decline Smith Machine Bench Press Video
                              // Exercise Guide") — one line clipped most of it.
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF0D0D0F),
                                height: 1.25,
                              ),
                            ),
                            SizedBox(height: 0.6.h),
                            Text(
                              '${ex.sets} ${'sets_label'.tr(context)} × ${ex.reps}',
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF8E8E93),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Today, once it's finished.
  ///
  /// Runs through the same [_todayShell] as an upcoming or rest day, so the
  /// card keeps its shape and only its colour and contents change. It used to
  /// be a black slab with emoji chips, which made the finished state look like
  /// a different screen from the one the player was on a minute earlier.
  Widget _buildTodayCompletedCard(
    CompletedSession session,
    BuildContext context,
  ) {
    const green = Color(0xFF34C759);
    return _todayShell(
      context: context,
      tagColor: green,
      tagLabel: L.t('DONE', 'تم'),
      tag: 'today_workout_completed'.tr(context),
      icon: Icons.check_rounded,
      iconColor: green,
      title: session.routineName,
      subtitle: 'crushed_workout_desc'.tr(context),
      extra: Column(
        children: [
          SizedBox(height: 2.h),
          Row(
            children: [
              Expanded(
                child: _buildMiniStat(
                  Icons.schedule_rounded,
                  '${session.durationMinutes}m',
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: _buildMiniStat(
                  Icons.repeat_rounded,
                  '${session.completedSets}/${session.totalSets}',
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: _buildMiniStat(
                  Icons.local_fire_department_rounded,
                  '~${session.completedSets * 15} kcal',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(IconData icon, String text) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 1.w, vertical: 1.6.h),
      decoration: BoxDecoration(
        // White on the card's #F5F5F7 — the same inset treatment the training
        // day's stats row uses, rather than a translucent overlay.
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16.sp, color: kBrandOrange),
          SizedBox(width: 1.5.w),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF0D0D0F),
              ),
              // Tajawal ships no Latin digits, so "63" falls back to another
              // face and floats high without a forced strut.
              strutStyle: StrutStyle(
                fontSize: 14.sp,
                forceStrutHeight: true,
                height: 1.0,
                leading: 0,
                leadingDistribution: TextLeadingDistribution.even,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// The dotted connector running down the schedule timeline's gutter.
///
/// Drawn rather than composed from a Column of dots so it fills whatever height
/// the row beside it happens to be — card heights vary with the title's length.
class _DashedLinePainter extends CustomPainter {
  static const double _dash = 3;
  static const double _gap = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFD1D1D6)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    final x = size.width / 2;
    var y = 0.0;
    while (y < size.height) {
      canvas.drawLine(Offset(x, y), Offset(x, (y + _dash).clamp(0, size.height)), paint);
      y += _dash + _gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) => false;
}
