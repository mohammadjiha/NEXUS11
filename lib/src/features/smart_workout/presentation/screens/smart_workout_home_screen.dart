import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/reminder_defaults.dart';
import '../../../../core/utils/report_error.dart';
import '../../../../core/utils/subscription_action.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../app_tour/tour_practice.dart';
import '../../../machines/presentation/nexus_scan_bar.dart';
import '../../../nutrition/services/alarm_service.dart';
import '../../../spotter/spotter_widgets.dart';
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

part 'smart_workout_home_screen/history_and_upcoming.dart';
part 'smart_workout_home_screen/routine_details.dart';
part 'smart_workout_home_screen/slot_reminder.dart';
part 'smart_workout_home_screen/timeline.dart';
part 'smart_workout_home_screen/today_card.dart';
part 'smart_workout_home_screen/today_shell.dart';
part 'smart_workout_home_screen/week_cards.dart';
part 'smart_workout_home_screen/week_overview.dart';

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
      // A notification failure must not surface as an unhandled error from
      // a provider listener; report it and carry on.
      void onAlarmError(Object e, StackTrace st) =>
          reportSilentError(e, st, 'smartWorkoutHome.coachSessionAlarm');
      if (session == null) {
        unawaited(
          AlarmService()
              .cancelAlarm(CoachSession.alarmId)
              .catchError(onAlarmError),
        );
        return;
      }
      final isAr = Localizations.localeOf(context).languageCode == 'ar';
      unawaited(AlarmService().scheduleOneTimeAlarm(
        id: CoachSession.alarmId,
        title: isAr ? '⏰ جلستك مع الكوتش' : '⏰ Your coach session',
        body: session.note?.isNotEmpty ?? false
            ? session.note!
            : (isAr
                  ? 'حان وقت جلستك المجدولة مع الكوتش'
                  : "It's time for your scheduled coach session"),
        dateTime: session.sessionAt,
      ).catchError(onAlarmError));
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
      backgroundColor: Hp.ground,
      // No top SafeArea: the navy panel is meant to bleed behind the status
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
                  // Navy header and indigo for the things you press: the
                  // home screen's colours (home_palette.dart).
                  decoration: BoxDecoration(
                    color: Hp.hero,
                    borderRadius: BorderRadiusDirectional.only(
                      bottomStart: Radius.circular(7.w),
                      bottomEnd: Radius.circular(7.w),
                    ),
                    boxShadow: Hp.heroShadow,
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
                                color: Hp.onHeroMuted,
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
                                color: Hp.heroRaised,
                                shape: BoxShape.circle,
                              ),
                              child: AppGlyph(
                                PhosphorIconsDuotone.clockCounterClockwise,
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
                                if (trainedThisPlanWeek(ref)) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'already_started_week'.tr(context),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      backgroundColor: Hp.ink,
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
                                ref
                                    .read(splitSetupStatusProvider.notifier)
                                    .resetSetup();
                              },
                              child: Container(
                                key: tourSectionKeys[TourPractice.wEdit],
                                width: 11.w,
                                height: 11.w,
                                decoration: const BoxDecoration(
                                  color: Hp.heroRaised,
                                  shape: BoxShape.circle,
                                ),
                                child: AppGlyph(
                                  PhosphorIconsDuotone.slidersHorizontal,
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
}

/// Whether the player already trained in the first week of their current
/// plan. "Edit plan" refuses to rebuild the plan then ('already_started_week'),
/// and so does the AI chat's "new plan" card.
bool trainedThisPlanWeek(WidgetRef ref) {
  final start = ref.read(splitSetupDataProvider).value?.planStartDate;
  if (start == null) return false;
  final startOfPlan = DateTime(start.year, start.month, start.day);
  final now = DateTime.now();
  if (!now.isAfter(startOfPlan.subtract(const Duration(days: 1))) ||
      !now.isBefore(startOfPlan.add(const Duration(days: 7)))) {
    return false;
  }
  return ref.read(workoutHistoryProvider).any((session) {
    final at = DateTime.tryParse(session.timestampIso ?? '');
    return at != null &&
        at.isAfter(startOfPlan.subtract(const Duration(seconds: 1)));
  });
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
      ..color = Hp.line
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
