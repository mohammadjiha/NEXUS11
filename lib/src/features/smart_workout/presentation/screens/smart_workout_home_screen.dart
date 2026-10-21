import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../app_tour/tour_practice.dart';
import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/services/reminder_defaults.dart';
import '../../../../core/utils/subscription_action.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../machines/presentation/nexus_scan_bar.dart';
import '../../../nutrition/services/alarm_service.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../models/routine_model.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/coach_session_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/week_pool_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../providers/workout_slot_reminders_provider.dart';
import '../../services/week_pool_engine.dart';
import '../widgets/backup_week_sheet.dart';
import '../widgets/plan_overview_card.dart';
import '../widgets/plan_source_banner.dart';
import '../widgets/plan_suggestions_panel.dart';
import '../widgets/routine_edit_bottom_sheet.dart';
import '../widgets/training_check_cards.dart';
import '../widgets/week_cards_carousel.dart';
import '../widgets/weekly_volume_card.dart';
import '../widgets/workout_section_label.dart';
import 'workout_log_screen.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../spotter/spotter_widgets.dart';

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
        // The header is pinned: it stays put and the page scrolls beneath
        // it, under its rounded corners — laid out first so the list can
        // start where it ends, painted last so its shadow falls on the cards.
        child: CustomMultiChildLayout(
          delegate: _PinnedHeaderLayout(overlap: 7.w),
          children: [
            LayoutId(
              id: _PinnedHeaderLayout.body,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(top: 7.w + 1.h, bottom: 12.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  if (coachSession != null &&
                      coachSession.sessionAt.isAfter(DateTime.now()))
                    _buildCoachSessionBanner(context, coachSession),

                  // Plan source: choose / switch between coach plan and own plan.
                  const PlanSourceBanner(),

                  // Notes on the plan: health hold, an injury it works around,
                  // the training profile to finish, the weekly check-in.
                  KeyedSubtree(key: tourSectionKeys[TourPractice.wChecks], child: const TrainingCheckCards()),

                  // Today Card (lit by the app tour).
                  KeyedSubtree(
                    key: tourSectionKeys[TourPractice.wToday],
                    child: routinesAsync.when(
                    data: (routines) {
                      if (routines.isEmpty) return const SizedBox();

                      final planPrefs =
                          ref.watch(planSourceProvider).asData?.value ??
                          const PlanPrefs();

                      if (completedSessionToday != null) {
                        return _buildTodayCompletedCard(
                          completedSessionToday,
                          context,
                          followingCoach: planPrefs.isCoach,
                        );
                      }

                      // ── COACH PLAN ─────────────────────────────────────────────
                      // Fully independent of the player's own split — show the
                      // coach's workout for the REAL weekday. Never gated by the
                      // self plan's day/rest schedule (that gating was the "mixing":
                      // a coach workout hidden on the self plan's rest day, etc.).
                      if (planPrefs.isCoach) {
                        // The coach's week is a POOL now, not a timetable.
                        //
                        // This used to resolve today's weekday — through the
                        // player's day-swaps — into the one routine the coach had
                        // pinned there, and show a rest card when the coach had
                        // pinned nothing. Which day a workout sat on decided
                        // whether the player could do it at all, so changing your
                        // mind meant rescheduling the calendar.
                        //
                        // Now every untrained workout is offered on any day, and
                        // the swaps are gone with the timetable they edited.
                        final week = ref.watch(weekPoolProvider);
                        final remaining = ref.watch(remainingRoutinesProvider);

                        if (week.trainedToday) {
                          return _buildDoneForTodayCard(
                              context, ref, remaining.length);
                        }
                        if (remaining.isEmpty) {
                          return _buildRestDayCard(context, ref);
                        }
                        return _buildPickWorkoutCard(
                          context,
                          ref,
                          remaining,
                          recoveryScore,
                          fromCoach: true,
                        );
                      }

                      // ── SELF PLAN ──────────────────────────────────────────────
                      // Same pool rule as the coach branch above. The plan is a
                      // set of workouts for the week; which one happens today is
                      // the player's call, made today.
                      //
                      // What this replaces: (today - planStartDate) % 7 indexed
                      // into the plan to find "today's workout", so the answer
                      // depended on the date the plan was created — and a player
                      // who missed a day did not get that workout back, they got
                      // the next day's.
                      final setupDataData = ref.read(splitSetupDataProvider).value;
                      final week = ref.watch(weekPoolProvider);
                      final remaining = ref.watch(remainingRoutinesProvider);

                      // Custom split still logs through the restricted Quick Log
                      // — the player picks muscles, not a prebuilt routine, so
                      // there is no pool to choose from.
                      if (setupDataData?.splitType == 'custom') {
                        final todayDay = generatedPlan.isEmpty
                            ? null
                            : generatedPlan[DateTime.now().weekday % generatedPlan.length];
                        return _buildCustomDayCard(
                            context, todayDay?.categories ?? const []);
                      }

                      if (week.trainedToday) {
                        return _buildDoneForTodayCard(
                            context, ref, remaining.length);
                      }
                      if (remaining.isEmpty) {
                        return _buildRestDayCard(context, ref);
                      }
                      return _buildPickWorkoutCard(
                        context,
                        ref,
                        remaining,
                        recoveryScore,
                        fromCoach: false,
                      );
                    },
                    // The shape of what is coming, not a spinner in a gap.
                    //
                    // This is the card the screen exists for, and it waits on
                    // Firestore. A spinner here leaves a hole where the main
                    // content goes, and when the data lands everything below it
                    // jumps down. Blocks the size of the card hold the space and
                    // the page settles instead of rearranging itself.
                    loading: () => Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
                      child: const SkeletonWorkoutList(count: 2),
                    ),
                    error: (err, stack) => Center(
                      child: Text("${'error_loading_routines'.tr(context)}: $err"),
                    ),
                  )),

                  SizedBox(height: 1.h),

                  // «خطتك»: where they are in the 5-week block (the lighter
                  // week included) with a level-up offer when it's earned,
                  // a brand-new player's first week, the temporary
                  // situations, and when the plan data was last updated.
                  const PlanOverviewCard(),

                  // «أدوات الصالة»: NEXUS Scan and the spotting switch, side
                  // by side. Both need a gym.
                  if (userModel?.gymId?.isNotEmpty ?? false) ...[
                    WorkoutSectionLabel(L.t('Gym tools', 'أدوات الصالة')),
                    Padding(
                      padding: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.6.h),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: KeyedSubtree(
                                key: tourSectionKeys[TourPractice.wScan],
                                child: const NexusScanBar(tile: true),
                              ),
                            ),
                            SizedBox(width: 2.6.w),
                            // Take spot requests while in the gym (off unless
                            // the player turns it on).
                            const Expanded(
                              child: SpotAvailabilityCard(tile: true),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],

                  // Sets per muscle this week vs the plan, on the useful
                  // range for the player's level.
                  KeyedSubtree(key: tourSectionKeys[TourPractice.wVolume], child: const WeeklyVolumeCard()),

                  // Suggestions from the player's own sessions — shown here only
                  // for a player without a coach (a coach decides for the rest).
                  if (userModel != null)
                    PlanSuggestionsPanel(
                      playerId: userModel.uid,
                      coachView: false,
                    ),

                  SizedBox(height: 1.h),

                  // Upcoming Strip
                  KeyedSubtree(
                    // With the week's cards showing, only the backup offer
                    // is left here — not what the tour's «الجاي» describes.
                    key: _weekCardsShown(ref, planPrefs.isCoach)
                        ? null
                        : tourSectionKeys[TourPractice.wUpcoming],
                    child: _buildUpcomingStrip(ref, context),
                  ),

                  SizedBox(height: 2.h),

                  // History Strip
                  KeyedSubtree(
                    key: tourSectionKeys[TourPractice.wHistory],
                    child: _buildHistoryStrip(ref, context),
                  ),
                  ],
                ),
              ),
            ),
            LayoutId(
              id: _PinnedHeaderLayout.header,
              child: Container(
                  width: double.infinity,
                  // Navy, not orange: the "clean athletic" palette keeps one
                  // dark hero per screen, and orange for the things you press.
                  // A full orange panel made every orange button under it
                  // compete with the page itself.
                  decoration: BoxDecoration(
                    color: Ax.hero,
                    borderRadius: BorderRadiusDirectional.only(
                      bottomStart: Radius.circular(7.w),
                      bottomEnd: Radius.circular(7.w),
                    ),
                    boxShadow: Ax.heroShadow,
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
                                color: Ax.onHeroMuted,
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
                              key: tourSectionKeys[TourPractice.wLog],
                              width: 11.w,
                              height: 11.w,
                              decoration: const BoxDecoration(
                                color: Ax.heroRaised,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.history_rounded,
                                color: Colors.white,
                                size: 20.sp,
                              ),
                            ),
                          ),
                          // Only while the player is on their OWN plan.
                          //
                          // This button re-opens the split-setup wizard, which
                          // builds the player's own plan. lockedByCoach asked
                          // the wrong question — a player can be following
                          // their coach WITHOUT being locked to them — so the
                          // button showed on the coach's plan too, where
                          // pressing it edited a plan that was not on screen.
                          if (!planPrefs.isCoach && !planPrefs.lockedByCoach) ...[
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
                                      if (session.timestampIso == null) {
                                        return false;
                                      }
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
                                          backgroundColor: Ax.ink,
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
                                key: tourSectionKeys[TourPractice.wEdit],
                                width: 11.w,
                                height: 11.w,
                                decoration: const BoxDecoration(
                                  color: Ax.heroRaised,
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
                      _buildWeekProgress(context, ref),
                      SizedBox(height: 2.h),
                      KeyedSubtree(
                        key: tourSectionKeys[TourPractice.wWeek],
                        child: _buildWeekStrip(context, ref.watch(weekPoolProvider)),
                      ),
                    ],
                  ),
                ),
            ),
          ],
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
  ///
  /// Each chip now reports what the day WAS — a session, or a day that passed
  /// without one — instead of what the plan said it should be.
  Widget _buildWeekStrip(BuildContext context, WeekPool week) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    const daysEn = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    const daysAr = ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'];

    // Every chip's state comes from the week pool, which derives it from the
    // sessions actually logged. The strip used to project the plan's 7-day
    // cycle forward and dot the days it EXPECTED to be training days — a
    // prediction, shown as if it were fact, that stayed wrong all week once
    // the player trained on any other day.
    return SizedBox(
      height: 9.h,
      child: Row(
        children: List.generate(7, (offset) {
          final day = week.days[offset];
          final date = day.date;
          final isToday = day.outcome == DayOutcome.today;
          final isPast = day.outcome == DayOutcome.done ||
              day.outcome == DayOutcome.rest;

          return Expanded(
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: 0.6.w),
              decoration: BoxDecoration(
                // Today is the orange chip — the one warm thing on the navy.
                color: isToday
                    ? Ax.orange
                    : Colors.white.withValues(alpha: isPast ? 0.05 : 0.10),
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
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: isToday
                          ? Ax.ink.withValues(alpha: 0.75)
                          : Colors.white.withValues(alpha: isPast ? 0.45 : 0.75),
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
                          ? Ax.ink
                          : Colors.white.withValues(alpha: isPast ? 0.5 : 1),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  // What the day turned out to be, not what was planned for
                  // it. A filled dot is a session that happened; a hollow
                  // ring is a day that passed without one. Both occupy the
                  // same box so the numerals stay on one baseline.
                  SizedBox(
                    height: 1.6.w,
                    child: switch (day.outcome) {
                      DayOutcome.done => Container(
                          width: 1.6.w,
                          height: 1.6.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isToday
                                ? Ax.ink
                                : Ax.orange,
                          ),
                        ),
                      DayOutcome.rest => Container(
                          width: 1.6.w,
                          height: 1.6.w,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 0.6,
                            ),
                          ),
                        ),
                      // Today before training, and days still to come, are
                      // undecided — nothing to show yet.
                      DayOutcome.today || DayOutcome.upcoming =>
                        const SizedBox.shrink(),
                    },
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  /// «تمرّنت 2 من 4 هالأسبوع» and a segment per workout, on the header —
  /// the week's score at a glance, above the days it happened on.
  Widget _buildWeekProgress(BuildContext context, WidgetRef ref) {
    final total = ref.watch(weekRoutinesProvider).length;
    if (total == 0) return SizedBox(height: 0.6.h);
    final left = ref.watch(remainingRoutinesProvider).length;
    final doneCount = (total - left).clamp(0, total);
    return Padding(
      padding: EdgeInsets.only(top: 2.h),
      child: Row(
        children: [
          Text(
            L.t('Trained $doneCount of $total this week',
                'تمرّنت $doneCount من $total هالأسبوع'),
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Row(
              children: [
                for (int i = 0; i < total; i++) ...[
                  Expanded(
                    child: Container(
                      height: 0.7.h,
                      decoration: BoxDecoration(
                        color: i < doneCount
                            ? Ax.orange
                            : Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  if (i < total - 1) SizedBox(width: 1.w),
                ],
              ],
            ),
          ),
        ],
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
        color: Ax.ink,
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

  /// The week's remaining workouts, for the player to choose from.
  ///
  /// WHY A CHOICE AND NOT A SCHEDULE
  /// ───────────────────────────────
  /// This card used to name one workout — the one the plan pinned to today's
  /// weekday — and offer Start. If the player wanted to train something else,
  /// their only route was the day-swap sheet: reschedule the calendar in order
  /// to change their mind about one session.
  ///
  /// Now the week is a pool. Whatever is left is offered, the player picks,
  /// and the day takes its name from what they actually did.
  Widget _buildPickWorkoutCard(
    BuildContext context,
    WidgetRef ref,
    List<RoutineModel> remaining,
    int recoveryScore, {
    required bool fromCoach,
  }) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    // Only one left: no point making someone choose from a list of one.
    if (remaining.length == 1) {
      return _buildTodayCard(
        context, ref, remaining.first, recoveryScore, fromCoach: fromCoach);
    }

    // The week's workouts as cards to swipe through — what is left first,
    // the first one suggested for today, and the ones already trained this
    // week at the end, greyed with a tick.
    //
    // This used to be a «شو بدك تلعب اليوم؟» card listing the same workouts
    // that «باقي هالأسبوع» listed again under it. Each card now carries what
    // both did: start it, see its exercises, set its reminder.
    final week = ref.watch(weekPoolProvider);
    final all = ref.watch(weekRoutinesProvider);
    final done = List<RoutineModel>.from(all);
    for (final r in remaining) {
      final i = done.indexWhere((d) => d.id == r.id);
      if (i >= 0) done.removeAt(i);
    }
    final reminders = ref.watch(workoutSlotRemindersProvider);
    final openDays = week.days
        .where((d) =>
            d.outcome == DayOutcome.upcoming ||
            (d.outcome == DayOutcome.today && !week.trainedToday))
        .map((d) => d.date)
        .toList();
    final lockedByCoach =
        ref.watch(planSourceProvider).asData?.value.lockedByCoach ?? false;
    final canEdit = !fromCoach || !lockedByCoach;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkoutSectionLabel(
          isAr ? 'تمارين هالأسبوع' : "This week's workouts",
          trailing: fromCoach
              ? (isAr ? 'خطة مدرّبك' : "Your coach's plan")
              : (isAr
                  ? 'باقي ${remaining.length} · ${openDays.length} أيام'
                  : '${remaining.length} left · ${openDays.length} days'),
        ),
        WeekCardsCarousel(
          cardWidth: 76.w,
          cards: [
            for (int i = 0; i < remaining.length; i++)
              _weekWorkoutCard(
                context,
                ref,
                remaining[i],
                suggested: i == 0,
                recoveryScore: i == 0 ? recoveryScore : null,
                fromCoach: fromCoach,
                canEdit: canEdit,
                reminder: reminders[remaining[i].id],
                openDays: openDays,
              ),
            for (final r in done)
              _weekWorkoutCard(context, ref, r,
                  done: true, fromCoach: fromCoach, canEdit: false),
          ],
        ),
      ],
    );
  }

  /// Whether today's slot shows the week's cards (_buildPickWorkoutCard with
  /// two or more left) — the same tests the today slot makes, in its order.
  bool _weekCardsShown(WidgetRef ref, bool fromCoach) {
    final routines = ref.watch(msRoutinesProvider).asData?.value;
    if (routines == null || routines.isEmpty) return false;
    final history = ref.watch(workoutHistoryProvider);
    final last = history.isEmpty ? null : history.first.timestamp?.toLocal();
    final now = DateTime.now();
    if (last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day) {
      return false;
    }
    if (!fromCoach &&
        ref.watch(splitSetupDataProvider).value?.splitType == 'custom') {
      return false;
    }
    if (ref.watch(weekPoolProvider).trainedToday) return false;
    return ref.watch(remainingRoutinesProvider).length >= 2;
  }

  /// One workout of the week in the carousel: its name, its first
  /// exercises, and start. [done] greys it with a tick and no start.
  Widget _weekWorkoutCard(
    BuildContext context,
    WidgetRef ref,
    RoutineModel r, {
    bool suggested = false,
    bool done = false,
    int? recoveryScore,
    required bool fromCoach,
    required bool canEdit,
    DateTime? reminder,
    List<DateTime> openDays = const [],
  }) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final sets = r.exercises.fold<int>(0, (sum, e) => sum + e.sets);
    final minutes = sets * 3; // ~3 min a set with rest, as the today card.
    void start() {
      if (!fromCoach && !autoPlanMayStart(context, ref)) return;
      runIfSubscriptionActive(ref, context, () {
        context.push(
          '/active-session',
          extra: {'routine': r, 'source': fromCoach ? 'coach' : 'self'},
        );
      });
    }

    Widget pill(String text, Color fg, Color bg) => Container(
          padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.4.h),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
        );

    Widget circle(IconData icon, VoidCallback? onTap, {String? label}) =>
        Pressable(
          onTap: onTap,
          child: Container(
            width: 12.w,
            height: 12.w,
            decoration: const BoxDecoration(
              color: Ax.fill,
              shape: BoxShape.circle,
            ),
            child: label == null
                ? Icon(icon, color: Ax.inkSoft, size: 16.sp)
                : Center(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Ax.orangeText,
                        height: 1.1,
                      ),
                    ),
                  ),
          ),
        );

    final missed = reminder != null && reminder.isBefore(DateTime.now());

    return Pressable(
      onTap: () => _showRoutineDetails(context, r),
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: done ? Ax.ground : Colors.white,
          borderRadius: BorderRadius.circular(5.5.w),
          border: Border.all(
            color: suggested ? Ax.orange : Ax.line,
            width: suggested ? 2 : 1,
          ),
          boxShadow: done ? null : Ax.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (suggested)
                  pill(isAr ? 'مقترح اليوم' : 'Suggested today', Ax.ink,
                      Ax.orange)
                else if (done)
                  pill(isAr ? '✓ خلصته' : '✓ Done', Ax.goodText, Ax.goodBg),
                const Spacer(),
                if (recoveryScore != null)
                  Text(
                    isAr ? 'تعافي $recoveryScore%' : '$recoveryScore% recovered',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.good,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 1.2.h),
            Text(
              r.routineName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
                color: done ? Ax.muted : Ax.ink,
                letterSpacing: -0.3,
              ),
            ),
            SizedBox(height: 0.3.h),
            Text(
              isAr
                  ? '${r.exercises.length} تمارين · $sets جولة · ~$minutes د'
                  : '${r.exercises.length} exercises · $sets sets · ~$minutes min',
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w600,
                color: Ax.muted,
              ),
            ),
            if (!done) ...[
              SizedBox(height: 1.4.h),
              for (final ex in r.exercises.take(3))
                Padding(
                  padding: EdgeInsets.only(bottom: 0.8.h),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Ax.orange,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 2.4.w),
                      Expanded(
                        child: Text(
                          ex.shownName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Ax.ink,
                          ),
                        ),
                      ),
                      Text(
                        '${ex.sets}×${ex.reps}',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: Ax.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              if (r.exercises.length > 3)
                Text(
                  '+${r.exercises.length - 3} ${'more_exercises'.tr(context)}',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.orangeText,
                  ),
                ),
            ],
            const Spacer(),
            SizedBox(height: 1.6.h),
            if (done)
              Container(
                height: 12.w,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Ax.fill,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  isAr ? 'شوف تمارينه' : 'See its exercises',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.inkSoft,
                  ),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: start,
                      child: Container(
                        height: 12.w,
                        decoration: BoxDecoration(
                          color: kBrandOrange,
                          borderRadius: BorderRadius.circular(99),
                          boxShadow: Ax.orangeShadow,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.play_arrow_rounded,
                                color: Ax.onOrange, size: 18.sp),
                            SizedBox(width: 1.4.w),
                            Text(
                              'start_workout'.tr(context),
                              style: TextStyle(
                                fontSize: 15.5.sp,
                                fontWeight: FontWeight.w900,
                                // Navy on orange: 6:1. White was 2.8:1.
                                color: Ax.onOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // The reminder that «باقي هالأسبوع» used to set per row.
                  ...[
                    SizedBox(width: 2.w),
                    circle(
                      Icons.alarm_add_rounded,
                      openDays.isEmpty
                          ? null
                          : () => _pickSlotReminder(
                              context, ref, r, openDays, reminder),
                      label: reminder == null
                          ? null
                          : missed
                          ? L.t('Missed', 'فاتك')
                          : '${_dayShort(reminder, isAr)}\n${_hhmm(reminder)}',
                    ),
                  ],
                  if (canEdit) ...[
                    SizedBox(width: 2.w),
                    circle(
                      Icons.edit_outlined,
                      () => RoutineEditBottomSheet.show(context, ref, r),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  /// Shown once a session has been logged today.
  ///
  /// One workout a day, so the remaining ones are not offered again until
  /// tomorrow — but the count stays visible, because "3 left, 4 days to go"
  /// is the number the player is actually managing.
  Widget _buildDoneForTodayCard(
    BuildContext context,
    WidgetRef ref,
    int remainingCount,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return _todayShell(
      context: context,
      tag: isAr ? 'تمّ ✅' : 'DONE ✅',
      tagColor: Ax.goodText,
      icon: Icons.check_circle_rounded,
      iconColor: Ax.good,
      title: isAr ? 'خلصت تمرين اليوم 💪' : "Today's workout is done 💪",
      subtitle: remainingCount == 0
          ? (isAr
              ? 'خلصت كل تمارين الأسبوع'
              : "You've finished every workout this week")
          : (isAr
              ? 'باقي $remainingCount هالأسبوع'
              : '$remainingCount left this week'),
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
      iconColor: Ax.good,
      title: 'rest_day'.tr(context),
      subtitle: 'rest_day_desc'.tr(context),
      // No reschedule button any more. A rest day is now simply a day the
      // player has not trained on — there is no workout pinned to it to move
      // somewhere else, and every remaining workout is already offered on
      // every day. This card only appears once the week's pool is empty.
      extra: Padding(
        padding: EdgeInsets.only(top: 2.h),
        child: Pressable(
          onTap: () => context.push('/quick-log'),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 1.6.h),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Ax.fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.swap_horiz_rounded,
                  size: 17.sp,
                  color: Ax.orangeText,
                ),
                SizedBox(width: 2.w),
                Text(
                  isArabic ? 'تبديل اليوم' : 'Swap the day',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.orangeText,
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
    // Where this session came from, shown only when it is NOT the plan the
    // player is currently following — see _buildTodayCompletedCard.
    String? note,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.5.w),
        border: Border.all(color: Ax.line),
        boxShadow: Ax.cardShadow,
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
                    // Navy on the orange pill (6:1); white on the green one.
                    color: tagColor == kBrandOrange ? Ax.ink : Colors.white,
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
                    color: Ax.muted,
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
                  color: iconColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: Icon(
                  icon,
                  // The deeper orange for a glyph on a pale tile.
                  color: iconColor == kBrandOrange ? Ax.orangeText : iconColor,
                  size: 24.sp,
                ),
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
                        color: Ax.ink,
                        letterSpacing: -0.5,
                        height: 1.15,
                      ),
                    ),
                    if (note != null) ...[
                      SizedBox(height: 0.7.h),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.swap_horiz_rounded,
                              size: 13.sp, color: Ax.muted),
                          SizedBox(width: 1.4.w),
                          Flexible(
                            child: Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Ax.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    SizedBox(height: 0.6.h),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Ax.muted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?extra,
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
      iconColor: Ax.orangeText,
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
      iconColor: Ax.orangeText,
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
              color: Ax.fill,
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
                    color: Ax.fill,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '$recoveryScore%',
                        style: TextStyle(
                          fontSize: 17.sp,
                          fontWeight: FontWeight.w900,
                          color: Ax.good,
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
                            color: Ax.muted,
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
                          color: Ax.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          width: (recoveryScore / 100) * 10.w,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Ax.good,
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
                    color: Ax.orangeText,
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
                          color: Ax.good,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: 2.5.w),
                      Expanded(
                        child: Text(
                          ex.shownName,
                          style: TextStyle(
                            fontSize: 14.5.sp,
                            fontWeight: FontWeight.w700,
                            color: Ax.ink,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        '${ex.note == 'rehab' ? L.t('Rehab · ', 'تأهيل · ') : ''}${ex.sets}${'sets_label'.tr(context)} × ${ex.reps}',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: Ax.muted,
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
                    color: Ax.orangeText,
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
                    if (!fromCoach && !autoPlanMayStart(context, ref)) return;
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
                      boxShadow: Ax.orangeShadow,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          color: Ax.onOrange,
                          size: 18.sp,
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          'start_workout'.tr(context),
                          style: TextStyle(
                            fontSize: 17.5.sp,
                            fontWeight: FontWeight.w900,
                            // Navy on orange: 6:1. White was 2.8:1.
                            color: Ax.onOrange,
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
                // Only the editor now. The fallback used to open the
                // scheduler when a coach had locked editing — a way to move
                // the day when you could not change the workout. With no
                // timetable there is nothing to move, so a locked plan is
                // simply not editable.
                onTap: canEditRoutine
                    ? () => RoutineEditBottomSheet.show(context, ref, routine)
                    : null,
                child: Container(
                  width: 13.w,
                  height: 13.w,
                  decoration: const BoxDecoration(
                    color: Ax.fill,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    canEditRoutine
                        ? Icons.edit_outlined
                        : Icons.swap_horiz_rounded,
                    color: Ax.inkSoft,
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
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: Ax.ink,
          ),
        ),
        SizedBox(height: 0.3.h),
        Text(
          lbl,
          style: TextStyle(
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w700,
            color: Ax.muted,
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
            color: Ax.line,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 11.w,
              height: 11.w,
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: Icon(
                Icons.add_rounded,
                color: Ax.orangeText,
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
                      color: Ax.ink,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    isArabic
                        ? 'لازم تختار كل عضلات اليوم'
                        : 'Train all of today\'s muscles',
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: Ax.muted,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: Ax.line,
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
                  color: Ax.line,
                  strokeAlign: BorderSide.strokeAlignOutside,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: BorderRadius.circular(2.5.w),
                    ),
                    child: Icon(
                      Icons.add_rounded,
                      color: Ax.orangeText,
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
                            color: Ax.ink,
                          ),
                        ),
                        SizedBox(height: 0.3.h),
                        Text(
                          'train_what_you_want'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: Ax.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Ax.faint,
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

    // This list belongs to the plan the player is following, and only to it.
    //
    // It used to show every session in the week regardless of where the
    // workout came from, so a player on their own plan read a list of their
    // coach's workouts under a pool that had never contained them. The
    // "today" card above solved the same mix by labelling it; here the player
    // asked for the plans to be kept apart, so the list is filtered instead.
    //
    // A day trained on the OTHER plan therefore shows no row at all. It is
    // not added to restDays either — those come from weekPoolProvider, which
    // still counts every session, so a day you trained is never described as
    // rest. The day is simply absent: nothing from THIS plan happened on it.
    final followingCoach =
        (ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs())
            .isCoach;

    final List<CompletedSession> filteredHistory = [];
    for (final item in history) {
      if (item.timestamp == null) continue;
      if (item.isFromCoach != followingCoach) continue;

      final sDate = item.timestamp!;
      final sDay = DateTime(sDate.year, sDate.month, sDate.day);
      if (sDay.isBefore(startOfWeekDate)) continue;

      // Every session, not one per routine name.
      //
      // This used to keep the first session of each name and drop the rest,
      // which answered "which workouts did you touch this week" — but the
      // heading says RECENT SESSIONS, and the rows carry a finish time each.
      // Training Upper Body on Saturday and again on Tuesday is two sessions,
      // and hiding the second told a player who had trained that they had
      // not. A pool can hold the same workout twice on purpose, so this is
      // not even unusual.
      filteredHistory.add(item);
    }

    // Sessions only, newest first, side by side. Rest days used to get a row
    // each between them — four «راحة» rows on a quiet week, pushing the real
    // sessions down — and the header's week strip already marks them.
    final entries = filteredHistory
      ..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));

    final header = Padding(
      padding: EdgeInsetsDirectional.only(end: 2.w),
      child: Row(
        children: [
          Expanded(child: _sectionHeader(context, 'recent_sessions'.tr(context))),
          TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const WorkoutLogScreen()),
            ),
            style: TextButton.styleFrom(foregroundColor: Ax.blueText),
            child: Text(
              L.t('Full log', 'السجل الكامل'),
              style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (entries.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.4.w),
            child: Text(
              'no_recent_sessions'.tr(context),
              style: TextStyle(fontSize: 13.sp, color: Ax.muted),
            ),
          ),
        ],
      );
    }

    final locale = Localizations.localeOf(context).languageCode;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(4.4.w, 0.6.h, 4.4.w, 1.6.h),
          child: Row(
            children: [
              for (final item in entries)
                Container(
                  width: 40.w,
                  margin: EdgeInsetsDirectional.only(end: 2.6.w),
                  padding: EdgeInsets.all(3.6.w),
                  decoration: Ax.card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.check_circle_rounded,
                              size: 14.sp, color: Ax.good),
                          SizedBox(width: 1.4.w),
                          Expanded(
                            child: Text(
                              // Viewer-locale day label from the timestamp,
                              // and the time it was finished.
                              '${item.localDayLabel(locale)} · ${DateFormat('HH:mm').format(item.timestamp!.toLocal())}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Ax.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 0.8.h),
                      Text(
                        item.routineName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.ink,
                        ),
                      ),
                      SizedBox(height: 0.2.h),
                      Text(
                        '${item.completedSets} ${'sets'.tr(context).toLowerCase()} · ${item.durationMinutes} ${'min'.tr(context)}',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w700,
                          color: Ax.goodText,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// What is still left to train this week.
  ///
  /// WHY THERE ARE NO DATES HERE ANY MORE
  /// ────────────────────────────────────
  /// This used to project the plan onto tomorrow, the day after, and so on to
  /// Friday, and label each one with a weekday — a schedule the player had not
  /// agreed to and could not keep. Worse, the dates were generated from the
  /// plan's cycle rather than from anything real, so a row could read "WED 19"
  /// on a Tuesday the 22nd: a session in the future, dated in the past.
  ///
  /// A pool has no dates. These are the workouts left; the player does them
  /// when they come in. Each one is tappable and starts immediately, so this
  /// doubles as a second way into any of them.
  /// On the backup week: a line saying so, and the way back to the usual
  /// plan. Otherwise, with more workouts left than days: the offer to fold
  /// them into the days there are — and a quieter "busy week?" any time.
  Widget _buildBackupWeekRow(
    BuildContext context,
    WidgetRef ref,
    List<RoutineModel> remaining,
    List<DateTime> openDays,
  ) {
    final backup = ref.watch(backupWeekProvider);
    if (backup != null) {
      return Container(
        margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
        decoration: BoxDecoration(
          color: Ax.blueBg,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(
          children: [
            Icon(Icons.event_repeat_rounded, color: Ax.blueText, size: 17.sp),
            SizedBox(width: 2.5.w),
            Expanded(
              child: Text(
                L.t('Backup week — ${backup.sessions.length} merged sessions',
                    'جدول احتياطي — ${backup.sessions.length} حصص مدموجة'),
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.blueText,
                ),
              ),
            ),
            TextButton(
              onPressed: () => ref
                  .read(splitSetupDataProvider.notifier)
                  .setBackupWeek(const {}),
              child: Text(
                L.t('Usual plan', 'رجّع الأساسي'),
                style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      );
    }
    if (remaining.length < 2 || openDays.isEmpty) return const SizedBox.shrink();
    void open() => openBackupWeek(
          context,
          remaining: remaining,
          openDays: openDays,
        );
    if (remaining.length > openDays.length) {
      return Container(
        margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.2.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: Ax.orangeBg,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L.t('Not enough days for them all',
                  'ما في أيام كفاية لكلهم'),
              style: TextStyle(
                fontSize: 14.5.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
              ),
            ),
            SizedBox(height: 0.4.h),
            Text(
              L.t(
                '${remaining.length} workouts, ${openDays.length} days. We fold the key exercises into the days you have — never two sessions a day.',
                '${remaining.length} تمارين و${openDays.length} أيام. بنجمع أهم التمارين بالأيام اللي عندك — بدون حصتين بيوم.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Ax.inkSoft, height: 1.4),
            ),
            SizedBox(height: 1.h),
            FilledButton(
              onPressed: open,
              style: FilledButton.styleFrom(backgroundColor: Ax.orange),
              child: Text(
                L.t('Make a backup week', 'رتّبلي جدول احتياطي'),
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: 2.w, bottom: 0.4.h),
        child: TextButton.icon(
          onPressed: open,
          icon: Icon(Icons.event_busy_rounded, size: 15.sp),
          label: Text(
            L.t('Busy week? Make a backup', 'أسبوع مشغول؟ رتّب جدول احتياطي'),
            style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800),
          ),
          style: TextButton.styleFrom(foregroundColor: Ax.orangeText),
        ),
      ),
    );
  }

  Widget _buildUpcomingStrip(WidgetRef ref, BuildContext context) {
    final fromCoachPlan =
        ref.watch(planSourceProvider).asData?.value.isCoach ?? false;
    // The week's cards above already list these workouts, each with its
    // start and its reminder; here only the backup-week offer is left.
    final cardsAbove = _weekCardsShown(ref, fromCoachPlan);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final remaining = ref.watch(remainingRoutinesProvider);
    final week = ref.watch(weekPoolProvider);
    final fromCoach =
        ref.watch(planSourceProvider).asData?.value.isCoach ?? false;

    final reminders = ref.watch(workoutSlotRemindersProvider);

    // Retire reminders the week has overtaken: a workout already done, or
    // any reminder on a day that already has its one session. Checked
    // synchronously so the post-frame clean-up only runs when there is
    // something to clean — it changes state, and the rebuild then finds
    // nothing left and stops.
    final trainedDays = [
      for (final d in week.days)
        if (d.outcome == DayOutcome.done ||
            (d.outcome == DayOutcome.today && week.trainedToday))
          d.date,
    ];
    final remindersNotifier = ref.read(workoutSlotRemindersProvider.notifier);
    final stale = remindersNotifier.staleIds(
      remainingIds: {for (final r in remaining) r.id},
      trainedDays: trainedDays,
    );
    if (stale.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => remindersNotifier.clearAll(stale),
      );
    }

    if (remaining.isEmpty) return const SizedBox.shrink();

    // Days still available to train in, today included when it is unused.
    final openDays = week.days
        .where((d) =>
            d.outcome == DayOutcome.upcoming ||
            (d.outcome == DayOutcome.today && !week.trainedToday))
        .map((d) => d.date)
        .toList();
    final daysLeft = openDays.length;

    if (cardsAbove) {
      return fromCoach
          ? const SizedBox.shrink()
          : _buildBackupWeekRow(context, ref, remaining, openDays);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          context,
          isAr ? 'باقي هالأسبوع' : 'LEFT THIS WEEK',
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: 4.4.w, bottom: 1.h),
          child: Text(
            // The two numbers that actually matter: how much is left, and how
            // much room is left to do it in.
            week.trainedToday
                ? (isAr
                    ? '${remaining.length} تمارين · بتقدر تلعبهم بكرة'
                    : '${remaining.length} workouts · available tomorrow')
                : (isAr
                    ? '${remaining.length} تمارين · $daysLeft أيام متبقية'
                    : '${remaining.length} workouts · $daysLeft days left'),
            style: TextStyle(
              fontSize: 12.sp,
              color: Ax.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        // «الجدول الاحتياطي» — the own plan in a busy week.
        if (!fromCoach) _buildBackupWeekRow(context, ref, remaining, openDays),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: 4.4.w),
          itemCount: remaining.length,
          itemBuilder: (context, i) {
            final r = remaining[i];
            final sets = r.exercises.fold<int>(0, (sum, e) => sum + e.sets);
            final at = reminders[r.id];
            return _timelineRow(
              context: context,
              // The reminder the player set for this workout — the day and
              // the hour — or a prompt to set one.
              // Missed (time passed, day not trained) stays on the row for
              // the rest of that day, then the row resets to "set a time".
              time: at == null
                  ? L.t('Set time', 'حدّد موعد')
                  : at.isBefore(DateTime.now())
                  ? '${L.t('Missed', 'فاتك')}\n${_hhmm(at)}'
                  : '${_dayShort(at, isAr)}\n${_hhmm(at)}',
              subLabel: '',
              onTimeTap: openDays.isEmpty
                  ? null
                  : () => _pickSlotReminder(context, ref, r, openDays, at),
              icon: Icons.fitness_center_rounded,
              title: r.routineName,
              chips: [
                isAr ? '${r.exercises.length} تمارين' : '${r.exercises.length} exercises',
                isAr ? '$sets جولة' : '$sets sets',
              ],
              isLast: i == remaining.length - 1,
              // One workout a day — and this list is the OTHER way into one.
              //
              // The card above already refuses a second session once the day
              // has one, but these rows start a session too, so the limit was
              // enforced at the front door and left open at the back: finish
              // a workout, scroll down, tap another, and the day ends with
              // two. Both entry points ask the same question now.
              onTap: week.trainedToday
                  ? null
                  : () {
                      if (!fromCoach && !autoPlanMayStart(context, ref)) {
                        return;
                      }
                      runIfSubscriptionActive(ref, context, () {
                        context.push(
                          '/active-session',
                          extra: {
                            'routine': r,
                            'source': fromCoach ? 'coach' : 'self',
                          },
                        );
                      });
                    },
            );
          },
        ),
        SizedBox(height: 2.h),
      ],
    );
  }

  // ── Per-workout reminders ───────────────────────────────────────────────────

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static const _daysAr = [
    'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد',
  ];
  static const _daysEn = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  // Three letters for the narrow clock gutter, like the week strip.
  static const _daysArShort = [
    'اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد',
  ];

  static bool _isToday(DateTime d) {
    final now = DateTime.now();
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  /// Full day name — for the sheet and the confirmation.
  static String _dayFull(DateTime d, bool isAr) {
    if (_isToday(d)) return isAr ? 'اليوم' : 'Today';
    return (isAr ? _daysAr : _daysEn)[d.weekday - 1];
  }

  /// Short day name — for the clock gutter, which is only 15% wide.
  static String _dayShort(DateTime d, bool isAr) {
    if (_isToday(d)) return isAr ? 'اليوم' : 'Today';
    return (isAr ? _daysArShort : _daysEn)[d.weekday - 1];
  }

  /// Day + time for one workout in "Left this week", and a notification with
  /// sound at that moment — delivered by the OS, so it rings with the app
  /// closed. Only the days still open this week are offered.
  Future<void> _pickSlotReminder(
    BuildContext context,
    WidgetRef ref,
    RoutineModel routine,
    List<DateTime> openDays,
    DateTime? current,
  ) async {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final setup = ref.read(splitSetupDataProvider).value;
    DateTime day = current != null
        ? DateTime(current.year, current.month, current.day)
        : openDays.first;
    if (!openDays.any((d) =>
        d.year == day.year && d.month == day.month && d.day == day.day)) {
      day = openDays.first;
    }
    TimeOfDay time = current != null
        ? TimeOfDay(hour: current.hour, minute: current.minute)
        : TimeOfDay(
            hour: setup?.reminderHour ?? ReminderDefaults.workoutTime.hour,
            minute:
                setup?.reminderMinute ?? ReminderDefaults.workoutTime.minute,
          );

    await showModalBottomSheet<void>(
      context: context,
      // Root navigator: the floating tab bar must not cover the sheet.
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) {
          final at = DateTime(
            day.year, day.month, day.day, time.hour, time.minute,
          );
          final inPast = !at.isAfter(DateTime.now());
          // One workout a day: another workout already booked on this day?
          final notifier = ref.read(workoutSlotRemindersProvider.notifier);
          final clashId = notifier.routineOnDay(day, except: routine.id);
          String? clashName;
          if (clashId != null) {
            for (final r in ref.read(remainingRoutinesProvider)) {
              if (r.id == clashId) clashName = r.routineName;
            }
          }
          return Container(
            decoration: BoxDecoration(
              color: Ax.ground,
              borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
            ),
            padding: EdgeInsets.fromLTRB(
              5.w,
              1.4.h,
              5.w,
              MediaQuery.viewPaddingOf(sheetCtx).bottom + 2.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 11.w,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Ax.line,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                ),
                SizedBox(height: 2.h),
                Row(
                  children: [
                    Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: BoxDecoration(
                        color: Ax.orangeBg,
                        borderRadius: BorderRadius.circular(3.5.w),
                      ),
                      child: Icon(
                        Icons.alarm_rounded,
                        color: Ax.orangeText,
                        size: 18.sp,
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            L.t('Workout reminder', 'موعد التمرين'),
                            style: TextStyle(
                              fontSize: 17.sp,
                              fontWeight: FontWeight.w900,
                              color: Ax.ink,
                            ),
                          ),
                          Text(
                            routine.routineName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w600,
                              color: Ax.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 2.4.h),

                // Day
                Text(
                  L.t('Day', 'اليوم'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink,
                  ),
                ),
                SizedBox(height: 1.h),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    for (final d in openDays)
                      GestureDetector(
                        onTap: () => setSheet(() => day = d),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.6.w,
                            vertical: 1.1.h,
                          ),
                          decoration: BoxDecoration(
                            color: (d.year == day.year &&
                                    d.month == day.month &&
                                    d.day == day.day)
                                ? Ax.ink
                                : Colors.white,
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: Ax.cardShadow,
                          ),
                          child: Text(
                            '${_dayFull(d, isAr)} ${d.day}',
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w800,
                              color: (d.year == day.year &&
                                      d.month == day.month &&
                                      d.day == day.day)
                                  ? Colors.white
                                  : Ax.ink,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: 2.2.h),

                // Time
                GestureDetector(
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: sheetCtx,
                      initialTime: time,
                      builder: (ctx, child) => Theme(
                        data: Theme.of(ctx).copyWith(
                          colorScheme: Theme.of(ctx).colorScheme.copyWith(
                            primary: kBrandOrange,
                          ),
                        ),
                        child: child!,
                      ),
                    );
                    if (picked != null) setSheet(() => time = picked);
                  },
                  child: Container(
                    padding: EdgeInsets.all(4.w),
                    decoration: Ax.card,
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          color: Ax.orangeText,
                          size: 18.sp,
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Text(
                            L.t('Time', 'الوقت'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.ink,
                            ),
                          ),
                        ),
                        Text(
                          _hhmm(at),
                          style: TextStyle(
                            fontSize: 20.sp,
                            fontWeight: FontWeight.w900,
                            color: Ax.ink,
                          ),
                        ),
                        SizedBox(width: 2.w),
                        Icon(
                          Icons.edit_rounded,
                          color: Ax.muted,
                          size: 15.sp,
                        ),
                      ],
                    ),
                  ),
                ),
                if (clashId != null) ...[
                  SizedBox(height: 1.h),
                  Container(
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: Ax.warnBg,
                      borderRadius: BorderRadius.circular(3.5.w),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 15.sp,
                          color: Ax.warn,
                        ),
                        SizedBox(width: 2.w),
                        Expanded(
                          child: Text(
                            L.t(
                              'This day already has a reminder for ${clashName ?? 'another workout'} — saving moves the day to this workout.',
                              'هاد اليوم عليه موعد لـ ${clashName ?? 'تمرين تاني'} — إذا حفظت، بينتقل اليوم لهاد التمرين.',
                            ),
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: Ax.warn,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (inPast) ...[
                  SizedBox(height: 1.h),
                  Text(
                    L.t(
                      'That time has already passed — pick a later one.',
                      'هاد الوقت مرق — اختار وقت لاحق.',
                    ),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.danger,
                    ),
                  ),
                ],
                SizedBox(height: 2.4.h),

                // Save
                GestureDetector(
                  onTap: inPast
                      ? null
                      : () async {
                          // The other workout on this day gives it up.
                          if (clashId != null) await notifier.clear(clashId);
                          await ref
                              .read(workoutSlotRemindersProvider.notifier)
                              .set(
                                routine.id,
                                at,
                                title: L.t('⏰ Workout time!', '⏰ وقت تمرينك!'),
                                body: L.t(
                                  '${routine.routineName} — let\'s go!',
                                  '${routine.routineName} — يلا نبدأ!',
                                ),
                              );
                          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                behavior: SnackBarBehavior.floating,
                                content: Text(
                                  L.t(
                                    'Reminder set · ${_dayFull(at, false)} ${_hhmm(at)}',
                                    'تم ضبط التذكير · ${_dayFull(at, true)} ${_hhmm(at)}',
                                  ),
                                ),
                              ),
                            );
                          }
                        },
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 2.h),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: inPast ? Ax.fill : Ax.orange,
                      borderRadius: BorderRadius.circular(99),
                      boxShadow: inPast ? null : Ax.orangeShadow,
                    ),
                    child: Text(
                      L.t('Set reminder', 'اضبط التذكير'),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        // Navy: white on this orange is 2.8:1.
                        color: inPast ? Ax.muted : Ax.onOrange,
                      ),
                    ),
                  ),
                ),
                if (current != null) ...[
                  SizedBox(height: 1.h),
                  Center(
                    child: TextButton(
                      onPressed: () async {
                        await ref
                            .read(workoutSlotRemindersProvider.notifier)
                            .clear(routine.id);
                        if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      },
                      child: Text(
                        L.t('Remove reminder', 'إلغاء التذكير'),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.danger,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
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
          color: Ax.ink,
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
                              ? Ax.fill
                              : kBrandOrange.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          onTimeTap == null
                              ? Icons.schedule_rounded
                              : Icons.edit_calendar_rounded,
                          size: 13.sp,
                          color: onTimeTap == null
                              ? Ax.muted
                              : Ax.orangeText,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        time,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          height: 1.25,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: onTimeTap == null
                              ? Ax.inkSoft
                              : Ax.orangeText,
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
              onTap: onTap,
              child: Container(
                margin: EdgeInsets.only(bottom: 1.6.h),
                padding: EdgeInsets.all(3.4.w),
                decoration: BoxDecoration(
                  color: Ax.fill,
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
                              color: Ax.ink,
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
                                      color: Ax.faint,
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
                                      color: Ax.muted,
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
                        color: Ax.muted,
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
                    color: Ax.line,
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
                                color: Ax.orangeText,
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
                              color: Ax.ink,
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
                              color: Ax.muted,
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
                          color: Ax.fill,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          color: Ax.inkSoft,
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
                    color: Ax.fill,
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
                            color: Ax.onOrange,
                          ),
                        ),
                      ),
                      SizedBox(width: 3.5.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ex.shownName,
                              // Exercise names in this library run very long
                              // ("Decline Smith Machine Bench Press Video
                              // Exercise Guide") — one line clipped most of it.
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w800,
                                color: Ax.ink,
                                height: 1.25,
                              ),
                            ),
                            SizedBox(height: 0.6.h),
                            Text(
                              // The gentle rehab exercise an injury puts
                              // first (WorkoutPlanEngine.withRehab).
                              '${ex.note == 'rehab' ? L.t('Rehab · ', 'تأهيل · ') : ''}${ex.sets} ${'sets_label'.tr(context)} × ${ex.reps}',
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Ax.muted,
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
  ///
  /// A player can switch between their coach's plan and their own, and this
  /// card shows whatever they trained today either way. So a coach workout
  /// used to appear above a pool of the player's own workouts that had never
  /// contained it — the card said "completed" and the list below it had not
  /// moved. The note says which plan it came from; the pool below counts only
  /// its own (see computeWeek).
  Widget _buildTodayCompletedCard(
    CompletedSession session,
    BuildContext context, {
    required bool followingCoach,
  }) {
    const green = Ax.good;
    final fromOtherPlan = session.isFromCoach != followingCoach;

    return _todayShell(
      context: context,
      tagColor: green,
      tagLabel: L.t('DONE', 'تم'),
      tag: 'today_workout_completed'.tr(context),
      icon: Icons.check_rounded,
      iconColor: green,
      title: session.routineName,
      note: !fromOtherPlan
          ? null
          : session.isFromCoach
              ? L.t("From your coach's plan", 'من خطة الكوتش')
              : L.t('From your own plan', 'من خطتك أنت'),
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
                color: Ax.ink,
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
      ..color = Ax.line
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

/// Pins the navy header over the scrolling page.
///
/// The header takes the height it needs (it grows with the status bar and the
/// text scale, so a fixed-extent sliver header would clip it on some phones).
/// The scroll area starts [overlap] above the header's bottom edge, so content
/// passes under the rounded corners, and fills the rest.
class _PinnedHeaderLayout extends MultiChildLayoutDelegate {
  _PinnedHeaderLayout({required this.overlap});

  static const header = 'header';
  static const body = 'body';

  final double overlap;

  @override
  void performLayout(Size size) {
    final headerHeight = layoutChild(
      header,
      // Unbounded height on purpose: a header whose Column is MainAxisSize.max
      // would otherwise stretch to the whole screen. Unbounded, it takes
      // exactly the height of what it holds.
      BoxConstraints(minWidth: size.width, maxWidth: size.width),
    ).height;
    final top = (headerHeight - overlap).clamp(0.0, size.height).toDouble();
    layoutChild(
      body,
      BoxConstraints.tight(Size(size.width, size.height - top)),
    );
    positionChild(body, Offset(0, top));
    positionChild(header, Offset.zero);
  }

  @override
  bool shouldRelayout(_PinnedHeaderLayout oldDelegate) =>
      oldDelegate.overlap != overlap;
}
