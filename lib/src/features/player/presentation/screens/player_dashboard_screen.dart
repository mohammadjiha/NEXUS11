import 'dart:async';
import 'dart:math' show cos, sin;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
// hide TextDirection: intl exports a class of that name (with LTR/RTL
// constants) which shadows dart:ui's enum, so `TextDirection.ltr` in the
// Activities tab strip resolved to the wrong type and failed to compile.
import 'package:intl/intl.dart' hide TextDirection;
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/services/notification_links.dart' show kDashboardTabs;
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/fade_indexed_stack.dart';
import '../../../trial/domain/trial_info.dart';
import '../../../trial/presentation/trial_gate.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/push_permission_banner.dart';
import '../../../../features/ai_tracking/providers/followed_plan_provider.dart';
import '../../../../features/ai_tracking/services/ai_tracking_service.dart';
import '../../../../features/app_tour/app_tour_gate.dart';
import '../../../../features/app_tour/tour_practice.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../../features/coach/presentation/screens/notifications_sheet.dart';
import '../../../../features/coach/providers/notifications_provider.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import '../../../../features/coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../../features/community/presentation/screens/community_screen.dart';
import '../../../../features/hub/presentation/screens/hub_screen.dart';
import '../../../../features/meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../../features/nutrition/presentation/screens/nutrition_flow_coordinator.dart';
import '../../../../features/profile/presentation/screens/profile_screen.dart';
import '../../../../features/profile/providers/body_metrics_provider.dart';
import '../../../../features/smart_workout/models/routine_model.dart';
import '../../../../features/smart_workout/presentation/screens/ai_coach_flow_coordinator.dart';
import '../../../../features/smart_workout/providers/coach_plan_provider.dart';
import '../../../../features/smart_workout/providers/routines_provider.dart';
import '../../../../features/smart_workout/providers/split_setup_provider.dart';
import '../../../../features/smart_workout/utils/workout_labels.dart';
import '../../../../features/wearables/presentation/screens/connect_device_screen.dart';
import '../../../../features/wearables/providers/wearables_provider.dart'
    show
        WearableRefresh,
        activeEnergyProvider,
        heartRateProvider,
        sleepSummaryProvider,
        stepConfigProvider,
        stepGoalProvider,
        stepsProvider;
import '../../../../features/wearables/services/health_sync_service.dart';
import '../../../../features/wearables/steps/step_tracker.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../profile/data/avatar_catalog.dart';
import '../../../user/models/user_model.dart';
import '../../../smart_workout/presentation/widgets/plan_questionnaire_widgets.dart';
import '../../providers/dashboard_providers.dart';
import 'fitness_score_screen.dart';
import 'steps_detail_screen.dart';
import '../../../journey/journey_widgets.dart';
import '../../../spotter/auto_attendance.dart';

// ── Dashboard palette — "clean athletic" ─────────────────────────────────────
// The player's own identity, distinct from the kitchen's warm cream: an ice
// ground, white cards, deep navy for text and for the ONE dark surface on the
// page (today's workout), and the NEXUS orange kept for actions and for
// food. Blue means body (weight). Measured on white: ink 16:1, muted 5.4:1,
// link blue 5.7:1, orange-ink 5.2:1; navy on the orange button 6.0:1.
const Color _kInk = Color(0xFF0B1B3F); // navy — text, icons, the hero
const Color _kMuted = Color(0xFF5B6B8C); // secondary text
const Color _kLine = Color(0xFFE3E9F3); // hairlines, empty bars
const Color _kFill = Color(0xFFEEF2F8); // insets, chips, quiet buttons
const Color _kGround = Color(0xFFF3F6FB); // the page
const Color _kDark = _kInk; // the hero card
const Color _kHeroRaised = Color(0xFF1A2D57); // a quiet button on the hero
const Color _kOnHeroMuted = Color(0xFF9FB0D6); // secondary text on the hero
const Color _kBlue = Color(0xFF2F6BFF); // body metrics — fills and lines
const Color _kBlueText = Color(0xFF1F5AE6); // blue as text on white
const Color _kBlueBg = Color(0xFFE8EFFF);
const Color _kAccentInk = Color(0xFFC2410C); // orange as text on white
const Color _kOnline = Color(0xFF12A150);
const Color _kRest = Color(0xFF6EE7A0); // rest day — reads on the navy hero
const Color _kWarn = Color(0xFFB54708);
const Color _kWarnBg = Color(0xFFFFF4E5);
const Color _kDanger = Color(0xFFB42318);
const Color _kDangerBg = Color(0xFFFEECEB);

// Macro colours, mirroring NexusPalette.protein/carbs/fat so the chart here
// and the nutrition tab agree.
const Color _kProtein = Color(0xFF147C8C);
const Color _kCarbs = Color(0xFFB8730E);
const Color _kFat = Color(0xFFC7433F);

// Shadows tinted navy rather than black — two layers, contact and ambient.
final List<BoxShadow> _kCardShadow = [
  BoxShadow(
    color: _kInk.withValues(alpha: 0.04),
    blurRadius: 2,
    offset: const Offset(0, 1),
  ),
  BoxShadow(
    color: _kInk.withValues(alpha: 0.06),
    blurRadius: 18,
    offset: const Offset(0, 8),
  ),
];
final List<BoxShadow> _kHeroShadow = [
  BoxShadow(
    color: _kInk.withValues(alpha: 0.25),
    blurRadius: 24,
    offset: const Offset(0, 10),
  ),
];
BoxDecoration get _cardDecoration => BoxDecoration(
  color: Colors.white,
  borderRadius: NxRadius.lgAll,
  boxShadow: _kCardShadow,
);

// Type, in the player's navy — sizes from the shared scale.
TextStyle get _title => NxType.title.copyWith(color: _kInk);
TextStyle get _label => NxType.caption.copyWith(color: _kMuted);
TextStyle get _number => NxType.display.copyWith(
  color: _kInk,
  fontFeatures: const [FontFeature.tabularFigures()],
);
TextStyle get _unit => NxType.caption.copyWith(
  color: _kMuted,
  fontWeight: NxType.emphasis,
  letterSpacing: 0,
);

class BottomNavIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  /// One selection tick per real tab change — not on a re-tap of the tab
  /// already showing, and not from code that moves the tab for the player.
  void select(int index) {
    if (index == state) return;
    HapticFeedback.selectionClick();
    state = index;
  }

  void setIndex(int index) => state = index;
}

final bottomNavIndexProvider = NotifierProvider<BottomNavIndexNotifier, int>(
  BottomNavIndexNotifier.new,
);

final todaysRoutineProvider = Provider<RoutineModel?>((ref) {
  final planPrefs = ref.watch(planSourceProvider).asData?.value;
  final now = DateTime.now();

  // ── COACH PLAN ────────────────────────────────────────────────────────────
  // A player following the coach's plan sees ONLY the coach's workout for the
  // real weekday. We deliberately do NOT look at the player's own split_setup /
  // generated plan here, so the two plans can never blend — e.g. the coach
  // routine getting mapped onto the self-plan's day/rest schedule. Full switch:
  // coach source → coach data only.
  if (planPrefs?.isCoach ?? false) {
    return ref
        .watch(coachPlanProvider)
        .asData
        ?.value
        .routineFor(_weekdayCode(now));
  }

  // ── SELF PLAN ─────────────────────────────────────────────────────────────
  // The player's own generated plan only — coach data is never consulted here.
  final hasPlan = ref.watch(splitSetupStatusProvider).value ?? false;
  if (!hasPlan) return null;

  final setupData =
      ref.watch(splitSetupDataProvider).value ??
      SplitSetupData(planStartDate: DateTime.now());
  final planStartDate = setupData.planStartDate ?? DateTime.now();
  final generatedPlan = ref.watch(generatedPlanProvider);

  final differenceInDays = DateTime(now.year, now.month, now.day)
      .difference(
        DateTime(planStartDate.year, planStartDate.month, planStartDate.day),
      )
      .inDays;
  // Plan hasn't started yet — no workout today (BUG-3 fix).
  if (differenceInDays < 0) return null;
  final todayIndex = differenceInDays % 7;

  // Guard against plans shorter than 7 days (BUG-2 fix — RangeError).
  final today = todayIndex < generatedPlan.length
      ? generatedPlan[todayIndex]
      : null;
  final routineId = today?.assignedRoutineId;

  if (today == null || today.isRest || routineId == null) {
    return null;
  }

  final generatedRoutines = ref.watch(generatedRoutinesProvider);
  final generated = generatedRoutines[routineId];
  if (generated != null) return generated;

  final routinesAsync = ref.watch(msRoutinesProvider);
  return routinesAsync.maybeWhen(
    data: (routines) {
      // Unknown routineId → show "no workout" rather than an arbitrary
      // unrelated routine (BUG-4 fix — was `routines.first`).
      try {
        return routines.firstWhere((r) => r.id == routineId);
      } catch (_) {
        return null;
      }
    },
    orElse: () => null,
  );
});

/// WHY there is no workout today.
///
/// todaysRoutineProvider returns null for three unrelated reasons, and the card
/// used to print the same sentence for all of them — "No Workout Scheduled ·
/// Tap to create a smart workout plan". For a player on a REST DAY that is
/// simply wrong: they have a plan, today is deliberately off, and the app was
/// telling them to go build the thing they already built.
enum TodayWorkoutState {
  /// The plan is still arriving — say nothing about today yet.
  loading,

  /// A routine exists for today.
  scheduled,

  /// The player has never set up a plan.
  noPlan,

  /// They have a plan and today is a rest day in it.
  restDay,

  /// They follow a coach who left this weekday empty.
  coachEmpty,
}

final todayWorkoutStateProvider = Provider<TodayWorkoutState>((ref) {
  if (ref.watch(todaysRoutineProvider) != null) {
    return TodayWorkoutState.scheduled;
  }
  // todaysRoutineProvider is also null while its sources load, and a player
  // with a plan used to see «ما عندك خطة» flash on every cold start before
  // their workout replaced it. Loading is its own answer.
  final planSource = ref.watch(planSourceProvider);
  if (planSource.isLoading && !planSource.hasValue) {
    return TodayWorkoutState.loading;
  }
  final planPrefs = planSource.asData?.value;
  if (planPrefs?.isCoach ?? false) {
    final coachPlan = ref.watch(coachPlanProvider);
    if (coachPlan.isLoading && !coachPlan.hasValue) {
      return TodayWorkoutState.loading;
    }
    return TodayWorkoutState.coachEmpty;
  }

  final status = ref.watch(splitSetupStatusProvider);
  if (status.isLoading && !status.hasValue) return TodayWorkoutState.loading;
  final hasPlan = status.value ?? false;
  return hasPlan ? TodayWorkoutState.restDay : TodayWorkoutState.noPlan;
});

String _weekdayCode(DateTime date) {
  const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  return weekdays[date.weekday - 1];
}

/// Whether the home tab is scrolled past its large date title. Drives the
/// compact «اليوم» header and Bevel's collapsed bottom bar.
final _homeScrolledProvider = NotifierProvider<_HomeScrolled, bool>(
  _HomeScrolled.new,
);

class _HomeScrolled extends Notifier<bool> {
  @override
  bool build() => false;

  void setScrolled(bool value) {
    if (state != value) state = value;
  }
}

class PlayerDashboardScreen extends ConsumerStatefulWidget {
  const PlayerDashboardScreen({super.key, this.linkTab, this.linkPost});

  /// From a tapped notification (`/dashboard?tab=…&post=…`, see
  /// notification_links.dart): the tab to show, and a community post whose
  /// comments to open.
  final String? linkTab;
  final String? linkPost;

  @override
  ConsumerState<PlayerDashboardScreen> createState() =>
      _PlayerDashboardScreenState();
}

class _PlayerDashboardScreenState extends ConsumerState<PlayerDashboardScreen>
    with WidgetsBindingObserver {
  /// Automatic attendance: a sighting every few minutes while the app is open.
  Timer? _attendanceTimer;

  /// Number of bottom-nav destinations. Must match _buildNavBarContent.
  static const int _tabCount = 5;

  /// Tabs the user has opened at least once. Everything in here stays mounted
  /// for the rest of the session; everything else is still an empty box, so a
  /// player who never opens Community never pays for building it.
  final Set<int> _visitedTabs = {0};

  /// The home tab's scroll, watched only for crossing the large title.
  final ScrollController _homeScroll = ScrollController();

  void _onHomeScroll() => ref
      .read(_homeScrolledProvider.notifier)
      .setScrolled(_homeScroll.offset > 16.h);

  void _attendanceSighting() {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    AutoAttendance.sighting(uid: me.uid, gymId: me.gymId, role: me.role);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _attendanceSighting();
      _refreshWatch();
    }
  }

  /// Starts the background step counter (if the player has it on) and keeps
  /// its notification language in step with the app's. When it starts just
  /// now, the live steps figure switches over to it.
  Future<void> _bootSteps() async {
    try {
      await ref.read(stepConfigProvider.notifier).setLang(L.isAr ? 'ar' : 'en');
      final started = await StepTracker.instance.ensureBackground();
      if (started && mounted) ref.invalidate(stepsProvider);
    } catch (_) {}
  }

  /// Watch data: push a fresh snapshot for the coach and re-read the numbers
  /// on screen. A no-op unless a watch is linked, and throttled inside
  /// syncIfDue, so resuming the app ten times a minute costs nothing.
  Future<void> _refreshWatch() async {
    final ran = await HealthSyncService.syncIfDue();
    if (ran && mounted) ref.refreshWearableReads();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attendanceTimer?.cancel();
    _homeScroll
      ..removeListener(_onHomeScroll)
      ..dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PlayerDashboardScreen old) {
    super.didUpdateWidget(old);
    // Already on the dashboard when the notification was tapped: the route
    // rebuilds this same page with the new query.
    if (widget.linkTab != old.linkTab || widget.linkPost != old.linkPost) {
      _followLink();
    }
  }

  /// Shows what a notification pointed at: its tab, and for a comment or a
  /// like, the post itself with its comments open.
  void _followLink() {
    final post = (widget.linkPost ?? '').trim();
    final tab = post.isNotEmpty
        ? kDashboardTabs['community']
        : kDashboardTabs[widget.linkTab ?? ''];
    if (tab == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(bottomNavIndexProvider.notifier).setIndex(tab);
      // Back to the plain URL, so the next notification for the same place
      // still changes something — the same query twice is no change at all.
      GoRouter.of(context).go('/dashboard');
      if (post.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) openPostComments(context, post);
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _followLink();
    _homeScroll.addListener(_onHomeScroll);
    WidgetsBinding.instance.addObserver(this);
    _attendanceTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => _attendanceSighting(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _attendanceSighting();
      if (mounted) _refreshWatch();
      if (mounted) _bootSteps();
    });
    // AI Tracking daily auto-analysis: runs at most once per day (no-op if
    // today's analysis already exists) and fires a local alert notification
    // if the AI found problems. Fire-and-forget — never blocks the dashboard.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = ref.read(authStateProvider).asData?.value;
      if (user == null || !mounted) return;
      final lang = Localizations.localeOf(context).languageCode;
      ref
          .read(aiTrackingServiceProvider)
          .runDailyIfNeeded(
            user.uid,
            languageCode: lang,
            followedPlan: ref.read(followedWeeklyPlanProvider),
          );
    });
  }

  Widget _getTab(int index) {
    return switch (index) {
      // Nothing is watched here, and nothing is watched in the screen's root
      // build either. Every provider is watched inside the one section that
      // uses it (see _buildDashboardView), so the home tab is a tree of small
      // independent boxes rather than one block that redraws whole.
      //
      // Before: the seven providers were read at the root and handed down as
      // arguments. That made each of them a dependency of the entire screen —
      // one Firestore tick on the user document, or one nutrition write,
      // rebuilt the Scaffold, the Stack, the FadeIndexedStack, all five tab
      // slots and the bottom navigation bar, to redraw a number in one card.
      0 => _buildDashboardView(context: context, ref: ref),
      // A trial account sees only what its trial includes (TrialGate is a
      // pass-through for every other account).
      1 => const TrialGate(
          feature: TrialFeature.trainingPlan,
          child: AiCoachFlowCoordinator(),
        ),
      2 => const HubScreen(),
      3 => const TrialGate(
          feature: TrialFeature.nutrition,
          child: NutritionFlowCoordinator(),
        ),
      4 => const TrialGate(feature: null, child: CommunityScreen()),
      _ => Center(child: Text('tab_not_found'.tr(context))),
    };
  }

  @override
  Widget build(BuildContext context) {
    // ONE watch. See _getTab: everything the home tab reads is watched inside
    // the home tab now, so nothing but a tab change can reach this build.
    final tabIndex = ref.watch(bottomNavIndexProvider);
    // Mark the current tab as visited so it starts being built (and stays
    // built). Safe to mutate during build: this build is already happening for
    // this index, and adding to the set never changes what THIS pass renders.
    _visitedTabs.add(tabIndex);

    // This screen used to call context.go('/account_suspended') here itself
    // whenever currentUserModelProvider emitted isActive == false — on every
    // single stream emission, with no guard, so a re-suspended/re-activated
    // flip-flop could fire go() repeatedly. It's also entirely redundant:
    // app_router.dart's redirect() already watches the exact same isActive
    // field via _authNotifier.userSuspended (re-evaluated through
    // refreshListenable on every Firestore snapshot) and sends any
    // authenticated, non-suspended-screen player straight to
    // /account_suspended. Subscription-expiry blocking used to be duplicated
    // here too (a dialog + AbsorbPointer + banner, all keyed off the
    // device's local clock via DateTime.now()) — same story, same fix:
    // deleted rather than patched in place, one correct enforcement point
    // (the router) beats two inconsistent ones.

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // The plan questionnaire: ONE invitation, once, for a player who
          // had a plan before it existed and has something missing. Nothing
          // pops up on every open — the home card and the profile carry it.
          const PlanQuestionnairePrompt(),
          // «جولة NEXUS»: opens once by itself for a brand-new player.
          const AppTourGate(),
          // Tabs are kept alive once visited.
          //
          // This used to be an AnimatedSwitcher over KeyedSubtree(ValueKey(i)).
          // A changing key tells Flutter the subtree is a *different* widget,
          // so every tab switch tore the old tab down and rebuilt the new one
          // from nothing: Firestore listeners restarted, scroll position was
          // lost, and the garbage collector churned ~20 MB per switch (visible
          // as repeated "GC freed 20MB" lines in the logs).
          //
          // IndexedStack keeps each tab mounted instead. Plain IndexedStack
          // would build all five up front — trading a switch stutter for a
          // slower cold start — so unvisited tabs render as an empty box and
          // are only built the first time they're opened.
          FadeIndexedStack(
            index: tabIndex,
            children: List.generate(_tabCount, (i) {
              if (!_visitedTabs.contains(i)) return const SizedBox.shrink();
              return _getTab(i);
            }),
          ),
          _buildBottomNav(context, ref),
          // The tour's hands-on step: the real Workout tab, lit.
          const TourWorkoutCoach(),
        ],
      ),
    );
  }

  /// The home tab.
  ///
  /// Takes no data — each section below watches what it needs and nothing
  /// more, inside its own Consumer. `ref` is here only for the `ref.read`
  /// calls in the section headers, which register no dependency.
  Widget _buildDashboardView({
    required BuildContext context,
    required WidgetRef ref,
  }) {
    // No SafeArea here: the header runs behind the status bar and takes the
    // top inset itself. Everything below it is re-padded in the inner Column.
    //
    // ORDER — what a player opens the app to find out, top to bottom:
    //   who am I / what's new (header) → anything wrong with my account →
    //   what do I train today → where am I on food and weight → what do I
    //   eat → my coaches → my week of food → extras.
    // Today's workout used to sit third, under two alert banners and a
    // carousel, and was below the fold on a normal phone.
    //
    // The header scrolls with the page (Bevel's large date title). It used
    // to be a pinned white panel; the page ground now runs to the top.
    return ColoredBox(
      color: _kGround,
      child: Stack(
        children: [
          SingleChildScrollView(
              controller: _homeScroll,
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: NxSpace.gutter,
                  end: NxSpace.gutter,
                  bottom: 13.3.h,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name, initials and body metrics — the header's
                    // business alone.
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeHeader],
                      child: Consumer(
                        builder: (context, ref, _) => _buildTopBar(
                          context: context,
                          ref: ref,
                          metrics:
                              ref.watch(bodyMetricsProvider).value ??
                              const BodyMetrics(),
                          firstName: ref.watch(currentUserFirstNameProvider),
                          initials: ref.watch(currentUserInitialsProvider),
                        ),
                      ),
                    ),
                    // Bevel's status pills: what today is in the plan, and
                    // the last weighed-in figure.
                    const _StatusPills(),
                    SizedBox(height: NxSpace.sm),

                    // Notifications switched off on this phone: say so where
                    // the player will see it, with the button that fixes it.
                    // Nothing (zero height) when they are on.
                    const PushPermissionBanner(),
                    // «جولة سريعة بـ NEXUS» for players who joined before it.
                    const TourHomeCard(),
                    // Both notices read the user document, and only the user
                    // document. Wrapped together so one Firestore tick redraws
                    // these two boxes instead of the page.
                    Consumer(
                      builder: (context, ref, _) {
                        final userModel =
                            ref.watch(currentUserModelProvider).asData?.value;
                        final now = DateTime.now();
                        final subEnd = userModel?.subscriptionEnd;
                        final owes = userModel?.amountRemaining ?? 0.0;

                        int? daysLeft;
                        if (subEnd != null) {
                          // difference().inDays truncates toward zero, so a sub
                          // that expired a few hours ago reported "0 days left"
                          // while the expired overlay was already showing
                          // (BUG-5 fix): anything before now counts as expired.
                          daysLeft = subEnd.isBefore(now)
                              ? -1
                              : subEnd.difference(now).inDays;
                        }

                        // Slim notices, not banners. They used to be the first
                        // and loudest thing under the header — two full-width
                        // boxes with saturated borders — for news about the
                        // account, on the screen a player opens to train. Red
                        // is kept for the one case that is an actual problem:
                        // an expired subscription.
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (daysLeft != null && daysLeft <= 7)
                              _notice(
                                icon: daysLeft < 0
                                    ? Icons.error_outline_rounded
                                    : Icons.schedule_rounded,
                                // One sentence per case, with the Arabic
                                // count agreeing with its noun — «1 أيام» and
                                // «0 أيام» were what the splice produced.
                                text: daysLeft < 0
                                    ? L.t(
                                        'Your subscription has ended — renew it at reception.',
                                        'اشتراكك خلص، جدّده عند الاستقبال.',
                                      )
                                    : _subExpiresText(daysLeft),
                                fg: daysLeft < 0 ? _kDanger : _kWarn,
                                bg: daysLeft < 0 ? _kDangerBg : _kWarnBg,
                              ),
                            if (owes > 0)
                              _notice(
                                icon: Icons.payments_outlined,
                                // toStringAsFixed(2) — owes is a double built
                                // from subtraction/addition elsewhere, so
                                // interpolating it raw could show floating-point
                                // noise like "25.5000000001" instead of "25.50".
                                text: L.t(
                                  'You have ${owes.toStringAsFixed(2)} JOD outstanding — pay it at reception.',
                                  'عليك رصيد ${owes.toStringAsFixed(2)} دينار، ادفعه عند الاستقبال.',
                                ),
                                fg: _kWarn,
                                bg: _kWarnBg,
                              ),
                          ],
                        );
                      },
                    ),

                    // ── Today at a glance — Bevel's ring card ─────────────
                    // Calories, steps and today's workout as three rings,
                    // with one line under them. Reads the same providers as
                    // the cards further down; it only adds a summary.
                    const _TodayRingsCard(),
                    SizedBox(height: NxSpace.md),

                    // One-time invitation to automatic attendance (location).
                    const AutoAttendanceCard(),

                    // One encouraging line for where the player is in their
                    // membership (member journey, computed nightly).
                    PlayerJourneyCard(
                      onStart: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                    ),

                    // «كمّل استبيانك التدريبي» / «راجع بيانات خطتك» — only
                    // while there is something to do.
                    const PlanQuestionnaireHomeCard(),

                    // ── Today's workout — the hero ────────────────────────────
                    _buildSectionHeader(
                      title: 'todays_workout'.tr(context),
                      linkText: L.t('Full plan', 'الخطة كاملة'),
                      onTap: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                    ),
                    SizedBox(height: NxSpace.sm),
                    // The tour lights these sections (TourWorkoutCoach).
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeToday],
                      child: Consumer(
                        builder: (context, ref, _) => _buildTodayWorkoutCard(
                          context,
                          ref.watch(todaysRoutineProvider),
                          ref,
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.xl),

                    // ── Fitness metrics ───────────────────────────────────────
                    _buildSectionHeader(
                      title: L.t('Today', 'مؤشراتك'),
                      linkText: L.t('All metrics', 'كل المؤشرات'),
                      // Opens the six-axis radar, which is what it always meant.
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const FitnessScoreScreen(),
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeMetrics],
                      child: Consumer(
                        builder: (context, ref, _) => _buildTodayStatsCard(
                          context,
                          ref,
                          ref.watch(bodyMetricsProvider).value ??
                              const BodyMetrics(),
                          ref.watch(nutritionTodayProvider),
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.xl),

                    // ── Calories over time ────────────────────────────────────
                    // Directly under the metrics, so the calories card and its
                    // history read as one band — it sat four sections lower,
                    // after the meals and the coaches. The «week total» card
                    // that sat between them is gone: this chart's own total
                    // says the same thing for any range.
                    _buildSectionHeader(
                      title: L.t('Nutrition', 'التغذية'),
                      linkText: L.t('Nutrition', 'كل التغذية'),
                      onTap: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(3),
                    ),
                    SizedBox(height: NxSpace.sm),
                    // Today's food first (Bevel's dial and macro grids), then
                    // the calories history it belongs with.
                    const _TodayFoodsCard(),
                    SizedBox(height: NxSpace.sm),
                    // const, so Flutter reuses the same widget instance and
                    // skips this subtree unless its own state or providers
                    // change.
                    const _ActivitySection(),
                    SizedBox(height: NxSpace.xl),

                    // ── Diet & nutrition ──────────────────────────────────────
                    // Heading and strip appear together or not at all.
                    Consumer(
                      builder: (context, ref, _) {
                        final strip = _buildMealsStrip(context, ref);
                        if (strip == null) return const SizedBox.shrink();
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildSectionHeader(
                              title: L.t("Today's meals", 'وجبات اليوم'),
                              linkText: L.t('Nutrition', 'كل التغذية'),
                              onTap: () => ref
                                  .read(bottomNavIndexProvider.notifier)
                                  .setIndex(3),
                            ),
                            SizedBox(height: NxSpace.sm),
                            strip,
                            SizedBox(height: NxSpace.xl),
                          ],
                        );
                      },
                    ),

                    // Directly under the meals, so it belongs to that band rather
                    // than floating as a promo. Vanishes on its own when no
                    // kitchen is open.
                    const MealMarketEntry(padding: EdgeInsets.zero),
                    SizedBox(height: NxSpace.xl),

                    // ── Coaches ───────────────────────────────────────────────
                    Padding(
                      padding: EdgeInsetsDirectional.only(
                        top: NxSpace.xs,
                        start: NxSpace.xxs,
                      ),
                      child: Text(
                        L.t('Your coaches', 'مدرّبينك'),
                        style: _title,
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    KeyedSubtree(
                      key: tourSectionKeys[TourPractice.homeCoaches],
                      child: Consumer(
                      builder: (context, ref, _) {
                        final coach =
                            ref.watch(assignedCoachProvider).asData?.value;
                        final userModel =
                            ref.watch(currentUserModelProvider).asData?.value;

                        final liveName = _coachLiveName(coach, userModel);

                        // Online: lastLogin within last 2 hours.
                        final isCoachOnline =
                            coach?.lastLogin != null &&
                            DateTime.now().difference(coach!.lastLogin!) <=
                                const Duration(hours: 2);

                        return _buildCoachCard(
                          aiTitle: L.t('Smart Coach', 'المدرب الذكي'),
                          aiSubtitle: L.t(
                            'AI chat that knows your context',
                            'شات AI يعرف سياقك',
                          ),
                          onAiTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AiCoachChatScreen(),
                              ),
                            );
                          },
                          humanTitle:
                              liveName ?? 'dash_assigned_coach'.tr(context),
                          humanSubtitle: coach != null && isCoachOnline
                              ? L.t('Online now', 'متصل الآن')
                              : 'dash_human_coach_preview'.tr(context),
                          isCoachOnline: coach != null && isCoachOnline,
                          onHumanTap: () =>
                              _openCoachChat(context, userModel, liveName),
                        );
                      },
                    ),
                    ),
                    SizedBox(height: NxSpace.lg),
                    const Divider(height: 1, thickness: 1, color: _kLine),
                    SizedBox(height: NxSpace.lg),

                    // Bevel closes its home on two wide outline buttons. Ours
                    // lead to the two «see everything» places.
                    _footerButton(
                      L.t('All metrics', 'كل المؤشرات'),
                      () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const FitnessScoreScreen(),
                        ),
                      ),
                    ),
                    SizedBox(height: NxSpace.sm),
                    _footerButton(
                      L.t('Full plan', 'الخطة كاملة'),
                      () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                    ),
                    SizedBox(height: NxSpace.xl),

                    // NEXUS Scan and the Form Checker used to close the page.
                    // Both already live where they are used — Scan in the
                    // workout tab, the Form Checker in «المركز» — so the home
                    // ends on the coaches instead of on two more promos.
                  ],
                ),
              ),
            ),
          // Bevel's compact header: once the large date has scrolled away,
          // «اليوم» and the capsule stay at the top on a frosted strip.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Consumer(
              builder: (context, ref, _) => _buildCompactHeader(context, ref),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactHeader(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(_homeScrolledProvider);
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final metrics =
        ref.watch(bodyMetricsProvider).value ?? const BodyMetrics();
    void openProfile() => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );

    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedOpacity(
        duration: NxMotion.fast,
        opacity: shown ? 1 : 0,
        child: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: Container(
              padding: EdgeInsetsDirectional.only(
                start: NxSpace.gutter,
                end: NxSpace.gutter,
                top: MediaQuery.paddingOf(context).top + NxSpace.xxs,
                bottom: NxSpace.xs,
              ),
              color: _kGround.withValues(alpha: 0.82),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    L.t('Today', 'اليوم'),
                    style: NxType.heading.copyWith(color: _kInk),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _headerCapsule(
                      context: context,
                      ref: ref,
                      photoRef: avatarRef(
                        photoUrl: me?.photoUrl,
                        avatarId: me?.avatarId,
                      ),
                      initials: ref.watch(currentUserInitialsProvider),
                      hasMissingProfileData: !metrics.hasRequiredProfileData,
                      openProfile: openProfile,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A wide outline pill, as Bevel's «Edit Home» / «View All Categories».
  Widget _footerButton(String label, VoidCallback onTap) => Pressable(
    scale: 0.98,
    onTap: onTap,
    child: Container(
      height: 13.w,
      width: double.infinity,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: _kLine),
      ),
      child: Text(
        label,
        style: NxType.body.copyWith(color: _kInk, fontWeight: NxType.emphasis),
      ),
    ),
  );

  /// The coach's name as shown: the streaming coach doc first, then the
  /// name cached on the player's own document.
  String? _coachLiveName(UserModel? coach, UserModel? userModel) {
    final coachFirstName = coach?.firstName?.trim() ?? '';
    final coachLastName = coach?.lastName?.trim() ?? '';
    return (coachFirstName.isNotEmpty || coachLastName.isNotEmpty)
        ? '$coachFirstName $coachLastName'.trim()
        : (userModel?.assignedCoachName?.trim().isNotEmpty ?? false
              ? userModel!.assignedCoachName!
              : null);
  }

  /// Opens the chat with the assigned coach, or says there is none yet.
  /// Shared by the coach card and the «+» sheet.
  void _openCoachChat(
    BuildContext context,
    UserModel? userModel,
    String? liveName,
  ) {
    final coachUid = userModel?.assignedCoachUid?.trim();
    final playerUid = userModel?.uid.trim();
    if (coachUid != null &&
        playerUid != null &&
        coachUid.isNotEmpty &&
        playerUid.isNotEmpty) {
      final chatId = '${playerUid}_$coachUid';
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => HumanCoachChatScreen(
            chatId: chatId,
            participantName: liveName ?? 'coach_label'.tr(context),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('no_coach_assigned_yet'.tr(context))),
      );
    }
  }

  /// One account notice: a tinted status pill, not a bordered banner.
  Widget _notice({
    required IconData icon,
    required String text,
    required Color fg,
    required Color bg,
  }) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: NxSpace.xs),
    // A status pill, as in the reference: the icon in a white disc at the
    // start, the sentence beside it.
    padding: EdgeInsetsDirectional.only(
      start: NxSpace.xxs * 1.5,
      end: NxSpace.md,
      top: NxSpace.xxs * 1.5,
      bottom: NxSpace.xxs * 1.5,
    ),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: fg.withValues(alpha: 0.12)),
    ),
    child: Row(
      children: [
        Container(
          width: 9.w,
          height: 9.w,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: NxIconSize.sm, color: fg),
        ),
        SizedBox(width: NxSpace.xs),
        Expanded(
          child: Text(
            text,
            style: NxType.caption.copyWith(
              fontWeight: NxType.emphasis,
              color: fg,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  /// Header, Bevel-style: no panel. The greeting sits small on the page
  /// ground with the bell and avatar in one white capsule beside it, and the
  /// date underneath is the page's title.
  ///
  /// It scrolls with the page now: a large title that stays pinned would eat
  /// a fifth of the screen on every scroll position.
  ///
  /// Every tap target is the same one it was — Profile, /admin, and the
  /// notifications sheet — and the admin button is still gated on
  /// isAdminLevel, not isPrivileged, so a coach never sees a shortcut that
  /// bounces them straight back.
  Widget _buildTopBar({
    required BuildContext context,
    required WidgetRef ref,
    required BodyMetrics metrics,
    String? firstName,
    String initials = '?',
  }) {
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final photoRef = avatarRef(photoUrl: me?.photoUrl, avatarId: me?.avatarId);

    final greeting = firstName != null
        ? '${L.t('Hello, ', 'مرحباً، ')}$firstName'
        : L.t('Hello', 'مرحباً');
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final hasMissingProfileData = !metrics.hasRequiredProfileData;

    void openProfile() => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: Padding(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + NxSpace.xs,
          bottom: NxSpace.md,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Pressable(
                    onTap: openProfile,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          greeting,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.body.copyWith(
                            color: _kMuted,
                            fontWeight: NxType.emphasis,
                          ),
                        ),
                        if (hasMissingProfileData) ...[
                          SizedBox(height: NxSpace.xxs),
                          _headerChip(
                            Icons.error_outline_rounded,
                            L.t('Complete profile', 'أكمل ملفك'),
                            _kBlueText,
                            _kBlueBg,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SizedBox(width: NxSpace.xs),
                // The capsule: admin (when allowed), the bell, the avatar.
                _headerCapsule(
                  context: context,
                  ref: ref,
                  photoRef: photoRef,
                  initials: initials,
                  hasMissingProfileData: hasMissingProfileData,
                  openProfile: openProfile,
                ),
              ],
            ),
            SizedBox(height: NxSpace.md),
            // The date is the title, as in the reference: what the page is
            // about is today.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '${L.t('Today, ', 'اليوم، ')}${dashboardDateLabel(DateTime.now(), isAr)}',
                maxLines: 1,
                style: NxType.display.copyWith(color: _kInk),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The white capsule: admin (when allowed), the bell, the avatar. Shared
  /// by the big header and the compact one that appears on scroll.
  Widget _headerCapsule({
    required BuildContext context,
    required WidgetRef ref,
    required String photoRef,
    required String initials,
    required bool hasMissingProfileData,
    required VoidCallback openProfile,
  }) {
    return Container(
      padding: EdgeInsets.all(NxSpace.xxs),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        boxShadow: _kCardShadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Builder(
            builder: (context) {
              final role =
                  ref
                      .watch(currentUserModelProvider)
                      .asData
                      ?.value
                      ?.role ??
                  '';
              if (!AppRole.isAdminLevel(role)) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: EdgeInsetsDirectional.only(
                  end: NxSpace.xxs,
                ),
                child: _circleAction(
                  icon: Icons.admin_panel_settings_outlined,
                  onTap: () => context.push('/admin'),
                ),
              );
            },
          ),
          _circleAction(
            icon: Icons.notifications_none_rounded,
            onTap: () => _showNotificationsModal(context, ref),
            badge: Consumer(
              builder: (context, ref, child) {
                final unreadCount = ref.watch(
                  unreadNotificationsCountProvider,
                );
                if (unreadCount == 0 && !hasMissingProfileData) {
                  return const SizedBox.shrink();
                }
                return PositionedDirectional(
                  top: -NxSpace.xxs,
                  end: -NxSpace.xxs,
                  child: Container(
                    constraints: BoxConstraints(minWidth: 6.2.w),
                    height: 6.2.w,
                    padding: EdgeInsets.symmetric(
                      horizontal: 1.2.w,
                    ),
                    decoration: BoxDecoration(
                      color: kBrandOrange,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: Colors.white,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      // A profile that still needs filling in has no count
                      // behind it — it is a nudge, not a message — so it
                      // shows as a bare dot.
                      unreadCount == 0
                          ? ''
                          : unreadCount > 9
                          ? '9+'
                          : '$unreadCount',
                      // Forced strut: the digit comes from a fallback face
                      // and otherwise sits low and small in the badge.
                      strutStyle: StrutStyle(
                        fontSize: 13.sp,
                        height: 1,
                        forceStrutHeight: true,
                        leadingDistribution:
                            TextLeadingDistribution.even,
                      ),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w900,
                        color: _kInk,
                        height: 1,
                        leadingDistribution:
                            TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(width: NxSpace.xxs),
          Pressable(
            onTap: openProfile,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [kBrandOrange, _kBlue, kBrandOrange],
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(1.5),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: ClipOval(
                  child: SizedBox(
                    width: 10.w,
                    height: 10.w,
                    child: UserAvatar(
                      size: 10.w,
                      shape: BoxShape.rectangle,
                      imageRef: photoRef,
                      initials: initials,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Round button used for the header's admin / bell actions.
  Widget _circleAction({
    required IconData icon,
    required VoidCallback onTap,
    Widget? badge,
  }) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 11.5.w,
        height: 11.5.w,
        decoration: const BoxDecoration(color: _kFill, shape: BoxShape.circle),
        child: Stack(
          // The badge hangs outside the button's box, so it must not be cut.
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(icon, color: _kInk, size: NxIconSize.md),
            ?badge,
          ],
        ),
      ),
    );
  }

  Widget _headerChip(IconData icon, String label, Color fg, Color bg) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: NxSpace.xs,
        vertical: NxSpace.xxs * 0.6,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: NxIconSize.xs, color: fg),
          SizedBox(width: NxSpace.xxs),
          Text(
            label,
            style: NxType.caption.copyWith(
              fontWeight: NxType.emphasis,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  void _showNotificationsModal(BuildContext context, WidgetRef ref) {
    showModalBottomSheet(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => const NotificationsSheet(),
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String linkText,
    required VoidCallback onTap,
  }) {
    // Bevel's section titles: a plain heading, and the way in as a small
    // white disc with an arrow at the end of the line. The link's words
    // stay as its accessible label.
    return Padding(
      padding: EdgeInsetsDirectional.only(top: NxSpace.xs, start: NxSpace.xxs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: Text(title, style: _title)),
          Semantics(
            button: true,
            label: linkText.replaceAll('←', '').replaceAll('→', '').trim(),
            child: Pressable(
              onTap: onTap,
              child: Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: _kCardShadow,
                ),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: NxIconSize.sm,
                  color: _kInk,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Fitness metrics, Bevel-style: one wide card for the body (weight, laid
  // out like Bevel's «Today's stress»), the steps as an energy bar, and a
  // two-column «health monitor» grid — calories, heart rate, sleep, active
  // energy — where a metric with no reading says so instead of showing 0.
  //
  // Same data sources and the same destinations as the cards it replaces:
  // calories open Nutrition, weight opens the profile, steps open the steps
  // screen, and the watch metrics open «connect a device».
  Widget _buildTodayStatsCard(
    BuildContext context,
    WidgetRef ref,
    BodyMetrics metrics,
    Map<String, int> nutrition,
  ) {
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final kcalFraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;
    final kgUnit = 'kg_upper'.tr(context).toLowerCase();
    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();

    final heartRate = ref.watch(heartRateProvider).asData?.value;
    final sleep = ref.watch(sleepSummaryProvider).asData?.value;
    final burned = ref.watch(activeEnergyProvider).asData?.value ?? 0;

    void openNutrition() =>
        ref.read(bottomNavIndexProvider.notifier).setIndex(3);
    void openDevices() => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ConnectDeviceScreen()),
    );

    String? sleepText;
    if (sleep != null && sleep.totalAsleep > Duration.zero) {
      final h = sleep.totalAsleep.inHours;
      final m = sleep.totalAsleep.inMinutes % 60;
      sleepText = L.t('${h}h ${m}m', '$hس $mد');
    }

    return Column(
      children: [
        _WeightCard(metrics: metrics, kgUnit: kgUnit),
        SizedBox(height: NxSpace.sm),
        const _StepsBarCard(),
        SizedBox(height: NxSpace.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _MonitorTile(
                icon: Icons.local_fire_department_rounded,
                label: L.t('Calories', 'السعرات'),
                value: cKcal > 0 || tKcal > 0 ? _groupedInt(cKcal) : null,
                unit: kcalUnit,
                status: tKcal <= 0
                    ? 'dash_no_plan'.tr(context)
                    : cKcal > tKcal
                    ? 'dash_over'.tr(context)
                    : 'dash_on_track'.tr(context),
                statusColor: cKcal > tKcal && tKcal > 0
                    ? _kWarn
                    : _kOnline,
                fill: tKcal > 0 ? kcalFraction.toDouble() : null,
                color: kBrandOrange,
                onTap: openNutrition,
              ),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: _MonitorTile(
                icon: Icons.favorite_rounded,
                label: L.t('Heart rate', 'النبض'),
                value: heartRate != null && heartRate > 0 ? '$heartRate' : null,
                unit: L.t('bpm', 'ن/د'),
                status: 'dash_avg_hr'.tr(context),
                color: _kDanger,
                onTap: openDevices,
              ),
            ),
          ],
        ),
        SizedBox(height: NxSpace.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _MonitorTile(
                icon: Icons.bedtime_rounded,
                label: L.t('Sleep', 'النوم'),
                value: sleepText,
                status: 'dash_sleep_last_night'.tr(context),
                color: _kBlue,
                onTap: openDevices,
              ),
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: _MonitorTile(
                icon: Icons.bolt_rounded,
                label: L.t('Active energy', 'طاقة محروقة'),
                value: burned > 0 ? _groupedInt(burned) : null,
                unit: kcalUnit,
                status: L.t('Today', 'اليوم'),
                color: _kAccentInk,
                onTap: openDevices,
              ),
            ),
          ],
        ),
        SizedBox(height: NxSpace.sm),

        // ── Wearables — one row, unchanged ────────────────────────────────
        Pressable(
          scale: 0.98,
          onTap: openDevices,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: NxSpace.md,
              vertical: NxSpace.sm,
            ),
            decoration: _cardDecoration,
            child: Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: const BoxDecoration(
                    color: _kFill,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.watch_outlined,
                    size: NxIconSize.md,
                    color: _kInk,
                  ),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Connect your watch', 'اربط ساعتك'),
                        style: NxType.body.copyWith(
                          fontWeight: NxType.emphasis,
                          color: _kInk,
                        ),
                      ),
                      Text(
                        '${'dash_sleep_last_night'.tr(context)} · ${'dash_avg_hr'.tr(context)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _label,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: NxIconSize.sm,
                  color: _kMuted,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// «ينتهي اشتراكك …» with the count in the form Arabic gives it: يوم واحد،
  /// يومين، 3–10 أيام، 11+ يوم. English is one/other.
  String _subExpiresText(int days) {
    if (days == 0) {
      return L.t('Your subscription ends today', 'اشتراكك بخلص اليوم');
    }
    final ar = switch (days) {
      1 => 'يوم واحد',
      2 => 'يومين',
      <= 10 => '$days أيام',
      _ => '$days يوم',
    };
    return L.t(
      'Your subscription ends in $days ${days == 1 ? 'day' : 'days'}',
      'اشتراكك بخلص بعد $ar',
    );
  }

  /// Maps a routine category to its hero image.
  ///
  /// Matching is keyword-based on the ENGLISH category, which is what
  /// RoutineModel stores — localizeWorkoutLabel is display-only, so an Arabic
  /// UI still arrives here with "Chest Day". Order matters: the two-word
  /// compounds are tested before the single words they contain, otherwise
  /// "Upper Body" would match "body" and land on full_body.
  static String _workoutImageFor(String category) {
    final c = category.toLowerCase();
    const table = <String, String>{
      'upper body': 'upper_body',
      'lower body': 'lower_body',
      'full body': 'full_body',
      'push': 'push',
      'pull': 'pull',
      'chest': 'chest',
      'back': 'back',
      'leg': 'legs',
      'shoulder': 'shoulders',
      'bicep': 'arms',
      'tricep': 'arms',
      'arm': 'arms',
      'core': 'core',
      'ab': 'core',
      'cardio': 'cardio',
      'rest': 'rest',
      'recovery': 'rest',
    };
    for (final entry in table.entries) {
      if (c.contains(entry.key)) return entry.value;
    }
    return 'default';
  }

  Widget _buildTodayWorkoutCard(
    BuildContext context,
    RoutineModel? todaysRoutine,
    WidgetRef ref,
  ) {
    // ── Nothing scheduled ─────────────────────────────────────────────────
    //
    // Three different situations used to share one card and one sentence:
    // "No Workout Scheduled · Tap to create a smart workout plan". For a
    // player on a REST DAY that was actively wrong — they have a plan, today
    // is deliberately off, and the app was telling them to go build the thing
    // they already built. The rest-day card in the workouts tab has said
    // "recovery is part of the plan" all along; the dashboard contradicted it.
    if (todaysRoutine == null) {
      final state = ref.watch(todayWorkoutStateProvider);
      if (state == TodayWorkoutState.loading) return const _HeroSkeleton();

      final (IconData icon, Color tint, String title, String body,
              String cta, VoidCallback onTap) =
          switch (state) {
        // Rest is a state of the plan, not an absence of one. Green and a
        // moon, matching the rest card the workouts tab already shows, so the
        // two screens stop disagreeing about the same day.
        TodayWorkoutState.restDay => (
            Icons.nightlight_round,
            // _kRest (NexusPalette.good), not the raw iOS #34C759 that was
            // here. That green belongs to Apple's system palette and is far
            // more saturated than anything else on this screen — beside the
            // muted ink and the single brand orange it read as an alert,
            // which is the opposite of what a rest day is.
            _kRest,
            'rest_day_today'.tr(context),
            'rest_day_today_sub'.tr(context),
            'see_the_week'.tr(context),
            () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
          ),

        // Not the player's doing, so not the player's problem to solve. The
        // action offers the way out rather than implying they forgot
        // something.
        TodayWorkoutState.coachEmpty => (
            Icons.person_outline_rounded,
            kBrandOrange,
            'coach_no_workout_today'.tr(context),
            'coach_no_workout_today_sub'.tr(context),
            'go_to_workouts'.tr(context),
            () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
          ),

        // The only case where "create a plan" was ever the right advice.
        _ => (
            Icons.auto_awesome_rounded,
            kBrandOrange,
            'no_plan_yet'.tr(context),
            'no_plan_yet_sub'.tr(context),
            'build_your_plan'.tr(context),
            () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
          ),
      };

      // The navy hero — the one dark surface on the page, so today's
      // answer is the first solid thing under the greeting whatever it is.
      // Compact: it was a tall grey block with a small moon and a white
      // button that barely read as a button.
      final isRest = state == TodayWorkoutState.restDay;
      return Container(
        width: double.infinity,
        padding: EdgeInsets.all(NxSpace.md),
        decoration: BoxDecoration(
          color: _kDark,
          borderRadius: NxRadius.lgAll,
          boxShadow: _kHeroShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, color: tint, size: NxIconSize.md),
                ),
                SizedBox(width: NxSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: NxType.title.copyWith(color: Colors.white),
                      ),
                      SizedBox(height: NxSpace.xxs * 0.5),
                      Text(
                        body,
                        style: NxType.caption.copyWith(
                          color: _kOnHeroMuted,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: NxSpace.md),
            Pressable(
              onTap: onTap,
              child: Container(
                height: 12.w,
                width: double.infinity,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  // A rest day's button is a quiet one: it leads somewhere
                  // useful, but nothing here needs doing.
                  color: isRest ? _kHeroRaised : kBrandOrange,
                  borderRadius: NxRadius.mdAll,
                ),
                child: Text(
                  cta,
                  style: NxType.body.copyWith(
                    fontWeight: NxType.strong,
                    // Navy on orange (6.0:1); white on orange is 2.8:1.
                    color: isRest ? Colors.white : _kInk,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }


    // ── Today's session ───────────────────────────────────────────────────
    final locale = Localizations.localeOf(context).languageCode;
    final exercises = todaysRoutine.exercises;
    // Both chips are counted, never estimated. The reference shows "25min" and
    // "412kcal"; a RoutineModel carries neither a duration nor an energy cost,
    // and guessing them from set counts would put a fabricated number next to
    // real ones — where the user has no way to tell which is which.
    final totalSets = exercises.fold<int>(0, (sum, e) => sum + e.sets);
    final image = _workoutImageFor(todaysRoutine.category);

    return Pressable(
      scale: 0.98,
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: NxRadius.lgAll,
          boxShadow: _kHeroShadow,
        ),
        child: ClipRRect(
        borderRadius: NxRadius.lgAll,
        child: Container(
          height: 26.h,
          color: _kDark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The asset may not exist yet — errorBuilder degrades to a plain
              // dark panel rather than Flutter's grey "broken image" box, so
              // the card is shippable before the photography lands.
              Image.asset(
                'assets/images/workouts/$image.jpg',
                fit: BoxFit.cover,
                // Decode at roughly the on-screen width instead of full size.
                cacheWidth: 1000,
                errorBuilder: (c, e, st) => const SizedBox.shrink(),
              ),
              // Scrim: strongest where the text sits, so white copy keeps its
              // contrast whatever the photo underneath happens to be.
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.black.withValues(alpha: 0.80),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all(4.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _glassChip(
                          Icons.fitness_center_rounded,
                          '${exercises.length} ${'exercises'.tr(context)}',
                        ),
                        SizedBox(width: 2.w),
                        _glassChip(
                          Icons.repeat_rounded,
                          '$totalSets ${'sets'.tr(context).toLowerCase()}',
                        ),
                      ],
                    ),
                    const Spacer(),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                localizeWorkoutLabel(
                                  todaysRoutine.routineName,
                                  locale,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 20.sp,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: -0.5,
                                ),
                              ),
                              SizedBox(height: 0.4.h),
                              Text(
                                exercises.isEmpty
                                    ? localizeWorkoutLabel(
                                        todaysRoutine.category,
                                        locale,
                                      )
                                    : '${exercises.first.shownName}'
                                          '${exercises.length > 1 ? '  ·  + ${exercises.length - 1} ${'more_exercises'.tr(context)}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.75),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 3.w),
                        // "Start", said with a word and not only a glyph.
                        // Navy on orange: white on this orange is 2.8:1.
                        Container(
                          height: 12.w,
                          padding: EdgeInsetsDirectional.fromSTEB(
                            NxSpace.md,
                            0,
                            NxSpace.sm,
                            0,
                          ),
                          decoration: BoxDecoration(
                            color: kBrandOrange,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                L.t('Start', 'ابدأ'),
                                style: NxType.body.copyWith(
                                  fontWeight: NxType.strong,
                                  color: _kInk,
                                ),
                              ),
                              SizedBox(width: NxSpace.xxs),
                              Icon(
                                Icons.play_arrow_rounded,
                                color: _kInk,
                                size: NxIconSize.md,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  /// Translucent pill used over the workout photo.
  Widget _glassChip(IconData icon, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.sp, color: Colors.white),
          SizedBox(width: 1.4.w),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  /// The two coaches, merged into one dark card (reference: "Virtual AI
  /// Coach"). Previously two side-by-side white tiles.
  ///
  /// Both destinations survive the merge — the AI row still opens
  /// AiCoachChatScreen and the human row still builds the same
  /// "<playerUid>_<coachUid>" chat id, with the same "no coach assigned"
  /// snackbar when either uid is missing. The reference's "1,879 AI
  /// Conversations" counter is absent on purpose: AiCoachChatScreen keeps its
  /// messages in a plain in-memory list that is discarded when the screen
  /// closes, so there is no conversation history to count.
  // ── Diet & nutrition ───────────────────────────────────────────────────────

  /// Horizontal strip of today's meals (reference: "Diet & Nutrition").
  ///
  /// Fed by todaysMealsProvider, which prefers the coach's plan and falls back
  /// to the player's saved template. Returns null when there is neither, and
  /// the caller then drops the heading too — an empty "Diet & Nutrition" title
  /// over blank space looks like a bug, not like an invitation.
  Widget? _buildMealsStrip(BuildContext context, WidgetRef ref) {
    final meals = ref.watch(todaysMealsProvider);
    if (meals.isEmpty) return null;

    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();

    // Bevel's timeline: one soft card per meal — the meal's icon in a white
    // tile with its calories in a badge on the corner, the name, the time
    // and macros, and an arrow. Same meals, same tap (Nutrition).
    return Column(
      children: [
        for (final meal in meals)
          Padding(
            padding: EdgeInsets.only(bottom: NxSpace.sm),
            child: Pressable(
              scale: 0.98,
              onTap: () =>
                  ref.read(bottomNavIndexProvider.notifier).setIndex(3),
              child: Container(
                padding: EdgeInsets.all(NxSpace.sm),
                decoration: _softCard,
                child: Row(
                  children: [
                    SizedBox(
                      width: 15.w,
                      height: 15.w,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(child: _MealVisual(meal: meal)),
                          PositionedDirectional(
                            bottom: -NxSpace.xxs,
                            end: -NxSpace.xxs,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: NxSpace.xxs,
                                vertical: 0.2.h,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: kBrandOrange),
                              ),
                              child: Text(
                                '${meal.kcal}',
                                style: NxType.caption.copyWith(
                                  color: _kAccentInk,
                                  fontWeight: NxType.strong,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: NxSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            meal.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NxType.heading.copyWith(color: _kInk),
                          ),
                          SizedBox(height: 0.3.h),
                          Text(
                            // The time is only ever present on coach-written
                            // plans; self-selected templates have none.
                            [
                              if (meal.time.isNotEmpty) meal.time,
                              '${meal.kcal} $kcalUnit',
                              '${L.t('Protein', 'بروتين')} ${meal.protein}${L.t('g', 'غ')}',
                            ].join('  ·  '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _label,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: NxSpace.xs),
                    _cornerArrow(),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  // ── Coaches ────────────────────────────────────────────────────────────────

  Widget _buildCoachCard({
    required String aiTitle,
    required String aiSubtitle,
    required VoidCallback onAiTap,
    required String humanTitle,
    required String humanSubtitle,
    required bool isCoachOnline,
    required VoidCallback onHumanTap,
  }) {
    // White now. It was the third near-black block on the page (with the
    // header and a metric card) — three dark masses competing, none of
    // them the thing to look at first.
    // Two timeline-style cards, as Bevel lists its entries, rather than two
    // rows in one box.
    return Column(
      children: [
        Container(
          decoration: _softCard,
          clipBehavior: Clip.antiAlias,
          child: _coachRow(
            iconOverride: const AppIcon(AppIcons.aiChat, color: Colors.white),
            iconBg: _kDark,
            title: aiTitle,
            subtitle: aiSubtitle,
            subtitleColor: _kMuted,
            onTap: onAiTap,
          ),
        ),
        SizedBox(height: NxSpace.sm),
        Container(
          decoration: _softCard,
          clipBehavior: Clip.antiAlias,
          child: _coachRow(
            // The person, not the plan: this row opens a chat with the
            // assigned human coach.
            iconOverride: const AppIcon(AppIcons.humanCoach, tintable: false),
            iconBg: _kFill,
            title: humanTitle,
            subtitle: humanSubtitle,
            subtitleColor: isCoachOnline ? _kOnline : _kMuted,
            showOnlineDot: isCoachOnline,
            onTap: onHumanTap,
          ),
        ),
      ],
    );
  }

  Widget _coachRow({
    required Widget iconOverride,
    required Color iconBg,
    required String title,
    required String subtitle,
    required Color subtitleColor,
    bool showOnlineDot = false,
    required VoidCallback onTap,
  }) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(NxSpace.md),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 12.w,
                  height: 12.w,
                  decoration: BoxDecoration(
                    color: iconBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: iconOverride,
                ),
                // Presence sits ON the avatar, where every messaging app
                // puts it.
                if (showOnlineDot)
                  PositionedDirectional(
                    bottom: 0,
                    end: 0,
                    child: Container(
                      width: 3.4.w,
                      height: 3.4.w,
                      decoration: BoxDecoration(
                        color: _kOnline,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            SizedBox(width: NxSpace.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.heading.copyWith(color: _kInk),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.caption.copyWith(
                      fontWeight: showOnlineDot
                          ? NxType.emphasis
                          : FontWeight.normal,
                      color: subtitleColor,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.xs),
            Container(
              width: 10.w,
              height: 10.w,
              decoration: const BoxDecoration(
                color: _kFill,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                size: NxIconSize.sm,
                color: _kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNav(BuildContext context, WidgetRef ref) {
    final currentIndex = ref.watch(bottomNavIndexProvider);

    return PositionedDirectional(
      bottom: 0,
      start: 0,
      end: 0,
      // Its own Consumer, so the scroll flag redraws the bar alone.
      child: Consumer(
        builder: (context, ref, _) =>
            _buildNavBarContent(context, ref, currentIndex),
      ),
    );
  }

  Widget _buildNavBarContent(
    BuildContext context,
    WidgetRef ref,
    int currentIndex,
  ) {
    // Structure is untouched: still a blurred bar pinned to the bottom of the
    // Stack, still five destinations wired to the same indices. What changed is
    // that it floats as a rounded pill instead of spanning edge to edge, with
    // a round «+» beside it for quick actions (Bevel).
    return Padding(
      padding: EdgeInsets.only(
        left: 3.w,
        right: 3.w,
        // Use the FULL Android system-nav-bar inset (was * 0.5), so the nav
        // icons sit fully ABOVE the back/home/recents buttons instead of being
        // clipped behind them.
        bottom:
            1.4.h +
            (Theme.of(context).platform == TargetPlatform.android
                ? MediaQuery.of(context).padding.bottom * 0.7
                : 1.2.h),
      ),
      // The tab pill, and beside it the reference's round «+» for quick
      // actions. Scrolled down the home tab, the bar collapses as Bevel's
      // does: a home button, «ask the smart coach», and the «+».
      child: AnimatedSwitcher(
        duration: NxMotion.fast,
        child: currentIndex == 0 && ref.watch(_homeScrolledProvider)
            ? _buildCompactNav(context, ref)
            : Row(
        key: const ValueKey('tabs'),
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  // Sized for thumbs (bar, icons, labels, disc):
                  // the tab bar is touched more than anything else in the app.
                  // More room above than below: the row sits a little low in the
                  // pill, which reads as centred once the underline is counted.
                  padding: EdgeInsets.only(top: 1.4.h, bottom: 0.6.h),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: _kLine),
                    boxShadow: [
                      BoxShadow(
                        color: _kInk.withValues(alpha: 0.10),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _buildNavItem(
                        Icons.home_outlined,
                        Icons.home_rounded,
                        L.t('Home', 'الرئيسية'),
                        0,
                        currentIndex,
                        ref,
                      ),
                      _buildNavItem(
                        Icons.fitness_center_outlined,
                        Icons.fitness_center_rounded,
                        L.t('Workout', 'التمرين'),
                        1,
                        currentIndex,
                        ref,
                      ),
                      // A plain tab now: the round button beside the pill is the
                      // «+» sheet, and two round buttons would compete.
                      _buildNavItem(
                        Icons.grid_view_outlined,
                        Icons.grid_view_rounded,
                        L.t('Hub', 'المركز'),
                        2,
                        currentIndex,
                        ref,
                      ),
                      _buildNavItem(
                        Icons.eco_outlined,
                        Icons.eco_rounded,
                        L.t('Nutrition', 'التغذية'),
                        3,
                        currentIndex,
                        ref,
                      ),
                      _buildNavItem(
                        Icons.people_alt_outlined,
                        Icons.people_alt_rounded,
                        L.t('Community', 'المجتمع'),
                        4,
                        currentIndex,
                        ref,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: NxSpace.xs),
          _plusButton(context, ref),
        ],
      ),
      ),
    );
  }

  /// A round white floating button, as the reference draws its «+» and home.
  Widget _floatingDisc({
    required String label,
    required VoidCallback onTap,
    required Widget child,
  }) => Semantics(
    button: true,
    label: label,
    child: Pressable(
      onTap: onTap,
      child: Container(
        width: 15.w,
        height: 15.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: _kLine),
          boxShadow: [
            BoxShadow(
              color: _kInk.withValues(alpha: 0.10),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: child,
      ),
    ),
  );

  Widget _plusButton(BuildContext context, WidgetRef ref) => _floatingDisc(
    label: L.t('Quick actions', 'إجراءات سريعة'),
    onTap: () => _showQuickActions(context, ref),
    child: Icon(Icons.add_rounded, size: 26.sp, color: _kInk),
  );

  /// The collapsed bar: home (back to the top), «ask the smart coach» —
  /// the same chat the coach card opens — and the «+».
  Widget _buildCompactNav(BuildContext context, WidgetRef ref) {
    return Row(
      key: const ValueKey('compact'),
      children: [
        _floatingDisc(
          label: L.t('Home', 'الرئيسية'),
          onTap: () => _homeScroll.animateTo(
            0,
            duration: NxMotion.slow,
            curve: Curves.easeOutCubic,
          ),
          child: Icon(Icons.home_rounded, size: 24.sp, color: _kInk),
        ),
        SizedBox(width: NxSpace.xs),
        Expanded(
          child: Pressable(
            scale: 0.98,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AiCoachChatScreen()),
            ),
            child: Container(
              height: 15.w,
              padding: EdgeInsetsDirectional.only(
                start: NxSpace.xs,
                end: NxSpace.md,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: _kLine),
                boxShadow: [
                  BoxShadow(
                    color: _kInk.withValues(alpha: 0.10),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFFFB27A), kBrandOrange],
                      ),
                    ),
                    child: const AppIcon(AppIcons.aiChat, color: Colors.white),
                  ),
                  SizedBox(width: NxSpace.sm),
                  Expanded(
                    child: Text(
                      L.t('Ask the smart coach', 'اسأل المدرب الذكي'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NxType.body.copyWith(
                        color: _kMuted,
                        fontWeight: NxType.emphasis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(width: NxSpace.xs),
        _plusButton(context, ref),
      ],
    );
  }

  /// The «+» sheet: shortcuts to places that already exist, a tap from any
  /// tab. Each tile does exactly what the matching card or tab does.
  void _showQuickActions(BuildContext context, WidgetRef ref) {
    void toTab(int i) => ref.read(bottomNavIndexProvider.notifier).setIndex(i);
    void push(Widget page) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    final actions = <(IconData, Color, String, VoidCallback)>[
      (
        Icons.restaurant_rounded,
        _kAccentInk,
        L.t('Log a meal', 'سجّل وجبة'),
        () => toTab(3),
      ),
      (
        Icons.monitor_weight_outlined,
        _kBlueText,
        L.t('Add your weight', 'سجّل وزنك'),
        () => push(const ProfileScreen()),
      ),
      (
        Icons.fitness_center_rounded,
        _kAccentInk,
        L.t("Today's workout", 'تمرين اليوم'),
        () => toTab(1),
      ),
      (
        Icons.auto_awesome_rounded,
        _kInk,
        L.t('Smart Coach', 'المدرب الذكي'),
        () => push(const AiCoachChatScreen()),
      ),
      (
        Icons.chat_bubble_outline_rounded,
        _kInk,
        L.t('Message coach', 'راسل مدرّبك'),
        () {
          final userModel = ref.read(currentUserModelProvider).asData?.value;
          final coach = ref.read(assignedCoachProvider).asData?.value;
          _openCoachChat(context, userModel, _coachLiveName(coach, userModel));
        },
      ),
      (
        Icons.directions_walk_rounded,
        _kBlueText,
        L.t('Steps', 'الخطوات'),
        () => push(const StepsDetailScreen()),
      ),
      (
        Icons.insights_rounded,
        _kBlueText,
        L.t('All metrics', 'كل المؤشرات'),
        () => push(const FitnessScoreScreen()),
      ),
      (
        Icons.watch_outlined,
        _kInk,
        L.t('Connect your watch', 'اربط ساعتك'),
        () => push(const ConnectDeviceScreen()),
      ),
      (
        Icons.notifications_none_rounded,
        _kInk,
        L.t('Notifications', 'الإشعارات'),
        () => _showNotificationsModal(context, ref),
      ),
    ];

    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      backgroundColor: _kGround,
      barrierColor: _kInk.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(NxRadius.sheet),
        ),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          left: NxSpace.md,
          right: NxSpace.md,
          top: NxSpace.sm,
          bottom: NxSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 10.w,
              height: 4,
              decoration: BoxDecoration(
                color: _kLine,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            SizedBox(height: NxSpace.lg),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: NxSpace.md,
              childAspectRatio: 1.05,
              children: [
                for (final (icon, color, label, onTap) in actions)
                  Pressable(
                    onTap: () {
                      // Close the sheet first, so the page or tab opens on
                      // top of the app rather than under the sheet.
                      Navigator.pop(sheetContext);
                      onTap();
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16.w,
                          height: 16.w,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: _kCardShadow,
                          ),
                          child: Icon(icon, size: NxIconSize.md, color: color),
                        ),
                        SizedBox(height: NxSpace.xs),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: NxType.caption.copyWith(
                            color: _kInk,
                            fontWeight: NxType.emphasis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(
    IconData inactiveIcon,
    IconData activeIcon,
    String label,
    int index,
    int currentIndex,
    WidgetRef ref,
  ) {
    final isSelected = index == currentIndex;

    Widget labelText(Color color) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 12.sp,
          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
          color: color,
        ),
      ),
    );

    final color = isSelected ? _kInk : _kMuted;
    return Pressable(
      onTap: () => ref.read(bottomNavIndexProvider.notifier).select(index),
      child: SizedBox(
        // The tour lights each tab (TourWorkoutCoach).
        key: tourTabKeys[index],
        // 14.w leaves room for the «+» beside the pill; FittedBox scales
        // 'الرئيسية', the longest label, rather than cutting its tail.
        width: 14.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Matches the underline's height + gap below, so the icon and
            // label are centred in the bar instead of riding high above the
            // "you are here" mark.
            SizedBox(height: 3 + 0.3.h),
            Icon(
              isSelected ? activeIcon : inactiveIcon,
              size: 21.sp,
              color: color,
            ),
            SizedBox(height: 0.3.h),
            labelText(color),
            SizedBox(height: 0.3.h),
            // The "you are here" mark: a short orange bar under the open tab.
            AnimatedContainer(
              duration: NxMotion.fast,
              width: isSelected ? 4.w : 0,
              height: 3,
              decoration: BoxDecoration(
                color: kBrandOrange,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// The two pills under the date, after Bevel's «Active / Until changed» and
/// weather pills: what today is in the plan (opens Workout), and the last
/// weight (opens the profile). The same providers as the cards below.
class _StatusPills extends ConsumerWidget {
  const _StatusPills();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(todayWorkoutStateProvider);
    final routine = ref.watch(todaysRoutineProvider);
    final weight = ref.watch(bodyMetricsProvider).value?.weight ?? 0;
    final locale = Localizations.localeOf(context).languageCode;

    final (IconData icon, Color tint, String title, String sub) =
        switch (state) {
      TodayWorkoutState.scheduled => (
          Icons.fitness_center_rounded,
          kBrandOrange,
          routine == null
              ? 'todays_workout'.tr(context)
              : localizeWorkoutLabel(routine.routineName, locale),
          L.t('Training day', 'يوم تمرين'),
        ),
      TodayWorkoutState.restDay => (
          Icons.nightlight_round,
          _kOnline,
          L.t('Rest day', 'يوم راحة'),
          L.t('Recovery is part of the plan', 'الراحة جزء من الخطة'),
        ),
      TodayWorkoutState.coachEmpty => (
          Icons.person_outline_rounded,
          _kMuted,
          L.t('Nothing today', 'ما في تمرين اليوم'),
          L.t('From your coach', 'من مدرّبك'),
        ),
      TodayWorkoutState.noPlan => (
          Icons.auto_awesome_rounded,
          kBrandOrange,
          L.t('No plan yet', 'لسّا ما في خطة'),
          L.t('Build one in a minute', 'ابنِها بدقيقة'),
        ),
      TodayWorkoutState.loading => (
          Icons.fitness_center_rounded,
          _kLine,
          '…',
          '',
        ),
    };

    return Row(
      children: [
        Expanded(
          flex: 3,
          child: _pill(
            onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
            disc: Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [tint.withValues(alpha: 0.75), tint],
                ),
                boxShadow: [
                  BoxShadow(
                    color: tint.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(icon, size: NxIconSize.sm, color: Colors.white),
            ),
            title: title,
            sub: sub,
            trailing: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: NxIconSize.md,
              color: _kMuted,
            ),
          ),
        ),
        SizedBox(width: NxSpace.xs),
        Expanded(
          flex: 2,
          child: _pill(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfileScreen()),
            ),
            disc: Container(
              decoration: const BoxDecoration(
                color: _kBlueBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.monitor_weight_outlined,
                size: NxIconSize.sm,
                color: _kBlueText,
              ),
            ),
            title: weight > 0
                ? '${weight.toStringAsFixed(1)} ${'kg_upper'.tr(context).toLowerCase()}'
                : '—',
            sub: weight > 0
                ? L.t('Last weigh-in', 'آخر وزن')
                : L.t('Add your weight', 'سجّل وزنك'),
          ),
        ),
      ],
    );
  }

  Widget _pill({
    required VoidCallback onTap,
    required Widget disc,
    required String title,
    required String sub,
    Widget? trailing,
  }) {
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Container(
        padding: EdgeInsetsDirectional.only(
          start: NxSpace.xxs * 1.5,
          end: NxSpace.sm,
          top: NxSpace.xxs * 1.5,
          bottom: NxSpace.xxs * 1.5,
        ),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: _kInk.withValues(alpha: 0.04)),
          boxShadow: _kCardShadow,
        ),
        child: Row(
          children: [
            SizedBox(width: 10.w, height: 10.w, child: disc),
            SizedBox(width: NxSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.body.copyWith(
                      color: _kInk,
                      fontWeight: NxType.strong,
                      height: 1.2,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _label.copyWith(height: 1.2),
                    ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// «12,345» — thousands grouped with commas, as the cards always showed.
String _groupedInt(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// A section's white card, with Bevel's softer edge: a faint hairline and a
/// long, light shadow.
BoxDecoration get _softCard => BoxDecoration(
  color: Colors.white,
  borderRadius: NxRadius.lgAll,
  border: Border.all(color: _kInk.withValues(alpha: 0.04)),
  boxShadow: _kCardShadow,
);

/// The thin arrow Bevel puts in a card's top corner. Mirrors in Arabic.
Widget _cornerArrow() => Icon(
  Icons.arrow_forward_rounded,
  size: NxIconSize.sm,
  color: _kMuted.withValues(alpha: 0.7),
);

/// Body weight, laid out like Bevel's «Today's stress»: a dot and a title,
/// three figures between hairlines, and a tick dial with the number in it.
///
/// Reads the same BodyMetrics fields the old weight card did and opens the
/// same profile screen.
class _WeightCard extends StatelessWidget {
  const _WeightCard({required this.metrics, required this.kgUnit});

  final BodyMetrics metrics;
  final String kgUnit;

  @override
  Widget build(BuildContext context) {
    final hasWeight = metrics.weight > 0;
    final hasDelta = hasWeight && metrics.previousWeight > 0;
    final delta = hasDelta ? metrics.weight - metrics.previousWeight : 0.0;
    final hasChange = hasWeight && metrics.initialWeight > 0;
    final change = hasChange ? metrics.weight - metrics.initialWeight : 0.0;

    String signed(double v) => '${v > 0 ? '+' : ''}${v.toStringAsFixed(1)}';
    // Down is the usual goal, but not everyone's: colour says direction
    // only, blue for down and orange for up, never red or green.
    Color tone(double v) => v == 0 ? _kInk : (v < 0 ? _kBlueText : _kAccentInk);

    return Pressable(
      scale: 0.98,
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ProfileScreen()),
      ),
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: _softCard,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 2.4.w,
                        height: 2.4.w,
                        decoration: const BoxDecoration(
                          color: _kBlue,
                          shape: BoxShape.circle,
                        ),
                      ),
                      SizedBox(width: NxSpace.xs),
                      Expanded(
                        child: Text(
                          'dash_body_weight'.tr(context),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.heading.copyWith(color: _kInk),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    hasWeight
                        ? 'dash_updated'.tr(context)
                        : L.t('Add your weight', 'سجّل وزنك'),
                    style: _label.copyWith(
                      color: hasWeight ? _kMuted : _kBlueText,
                      fontWeight: hasWeight ? null : NxType.emphasis,
                    ),
                  ),
                  SizedBox(height: NxSpace.md),
                  IntrinsicHeight(
                    child: Row(
                      children: [
                        _figure(
                          hasWeight ? metrics.weight.toStringAsFixed(1) : '—',
                          L.t('Now', 'الحالي'),
                          _kInk,
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: _kLine,
                        ),
                        _figure(
                          hasDelta ? signed(delta) : '—',
                          L.t('Last change', 'آخر تغيير'),
                          tone(delta),
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: _kLine,
                        ),
                        _figure(
                          hasChange ? signed(change) : '—',
                          L.t('Since start', 'من البداية'),
                          tone(change),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.sm),
            SizedBox(
              width: 24.w,
              height: 24.w,
              child: CustomPaint(
                // No goal weight is stored, so the dial is not filled to a
                // value: the ticks are a frame for the number, in body blue.
                painter: const _TickDialPainter(
                  fraction: 1,
                  color: _kBlue,
                  faded: true,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        hasWeight ? metrics.weight.toStringAsFixed(1) : '—',
                        style: _number.copyWith(fontSize: NxType.title.fontSize),
                      ),
                      Text(
                        kgUnit,
                        style: _unit.copyWith(color: _kBlueText),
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

  Widget _figure(String value, String label, Color color) => Expanded(
    child: Padding(
      padding: EdgeInsetsDirectional.only(start: NxSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              textDirection: TextDirection.ltr,
              style: NxType.title.copyWith(
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _label),
        ],
      ),
    ),
  );
}

/// Today's steps as Bevel's energy bar: an icon, a run of ticks filled to
/// the goal, and the figure. Live, from stepsProvider; opens the steps
/// screen.
class _StepsBarCard extends ConsumerWidget {
  const _StepsBarCard();

  static const int _ticks = 32;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final steps = ref.watch(stepsProvider).asData?.value ?? 0;
    final goal = ref.watch(stepGoalProvider);
    final progress = goal > 0 ? (steps / goal).clamp(0.0, 1.0) : 0.0;
    final lit = (progress * _ticks).round();
    final reached = steps >= goal;

    return Semantics(
      button: true,
      label: L.t(
        'Steps today ${_groupedInt(steps)} of ${_groupedInt(goal)}',
        'خطوات اليوم ${_groupedInt(steps)} من ${_groupedInt(goal)}',
      ),
      child: Pressable(
        scale: 0.98,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const StepsDetailScreen()),
        ),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: NxSpace.md,
            vertical: NxSpace.sm,
          ),
          decoration: _softCard,
          child: Row(
            children: [
              Icon(
                Icons.directions_walk_rounded,
                size: NxIconSize.md,
                color: reached ? _kOnline : _kBlue,
              ),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: SizedBox(
                  height: 2.6.h,
                  child: Row(
                    children: [
                      for (int i = 0; i < _ticks; i++)
                        Expanded(
                          child: Container(
                            margin: EdgeInsets.symmetric(horizontal: 0.25.w),
                            decoration: BoxDecoration(
                              color: i < lit
                                  ? (reached ? _kOnline : _kBlue)
                                  : _kLine,
                              borderRadius: BorderRadius.circular(99),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(width: NxSpace.sm),
              Text(
                _groupedInt(steps),
                style: NxType.heading.copyWith(
                  color: _kInk,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One tile of the «health monitor» grid: label and icon, the figure and
/// its unit (or «ما في بيانات»), a status line, and a vertical gauge at the
/// end that fills only when there is a goal to fill toward.
class _MonitorTile extends StatelessWidget {
  const _MonitorTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.status,
    required this.color,
    required this.onTap,
    this.unit,
    this.statusColor,
    this.fill,
  });

  final IconData icon;
  final String label;
  final String? value;
  final String? unit;
  final String status;
  final Color? statusColor;
  final double? fill;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasValue = value != null;
    return Pressable(
      scale: 0.98,
      onTap: onTap,
      child: Container(
        height: 15.h.clamp(118.0, 150.0).toDouble(),
        padding: EdgeInsets.all(NxSpace.sm + NxSpace.xxs),
        decoration: _softCard,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        icon,
                        size: NxIconSize.sm,
                        color: hasValue ? color : _kMuted.withValues(alpha: 0.5),
                      ),
                      SizedBox(width: NxSpace.xxs),
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NxType.body.copyWith(
                            color: _kMuted,
                            fontWeight: NxType.emphasis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (hasValue)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text.rich(
                        TextSpan(
                          text: value,
                          style: _number,
                          children: [
                            if (unit != null)
                              TextSpan(text: ' $unit', style: _unit),
                          ],
                        ),
                        maxLines: 1,
                      ),
                    )
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        L.t('No data', 'ما في بيانات'),
                        maxLines: 1,
                        style: NxType.title.copyWith(
                          color: _kMuted.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                  SizedBox(height: NxSpace.xxs),
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _label.copyWith(
                      color: hasValue ? (statusColor ?? _kMuted) : _kMuted,
                      fontWeight: statusColor != null && hasValue
                          ? NxType.emphasis
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: NxSpace.xs),
            // The gauge: a soft capsule, filled from the bottom.
            Container(
              width: 3.4.w,
              padding: EdgeInsets.all(0.6.w),
              decoration: BoxDecoration(
                color: _kFill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: LayoutBuilder(
                builder: (context, c) => Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    height: c.maxHeight * (fill ?? 0),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(99),
                    ),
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

/// Bevel's «Today's foods»: a tick dial with today's calories in it, and
/// beside it one dot grid per macro. Today's numbers, from the same
/// nutrition history the calories chart reads; opens Nutrition.
class _TodayFoodsCard extends ConsumerWidget {
  const _TodayFoodsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nutrition = ref.watch(nutritionTodayProvider);
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final fraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;
    final macros = ref.watch(macroTotalsProvider(KcalRange.day));
    final total = macros.protein + macros.carbs + macros.fat;
    final g = L.t('g', 'غ');

    return Pressable(
      scale: 0.98,
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(3),
      child: Container(
        padding: EdgeInsets.all(NxSpace.md),
        decoration: _softCard,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    L.t("Today's food", 'أكل اليوم'),
                    style: NxType.heading.copyWith(color: _kMuted),
                  ),
                ),
                _cornerArrow(),
              ],
            ),
            SizedBox(height: NxSpace.sm),
            Row(
              children: [
                SizedBox(
                  width: 26.w,
                  height: 26.w,
                  child: CustomPaint(
                    painter: _TickDialPainter(
                      fraction: fraction.toDouble(),
                      color: kBrandOrange,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_groupedInt(cKcal), style: _number),
                          Text(
                            tKcal > 0
                                ? '/ ${_groupedInt(tKcal)}'
                                : 'kcal_upper'.tr(context).toLowerCase(),
                            textDirection: TextDirection.ltr,
                            style: _unit.copyWith(color: _kAccentInk),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(width: NxSpace.md),
                for (final (i, (label, grams, color)) in [
                  (L.t('Protein', 'بروتين'), macros.protein, _kProtein),
                  (L.t('Carbs', 'كربوهيدرات'), macros.carbs, _kCarbs),
                  (L.t('Fat', 'دهون'), macros.fat, _kFat),
                ].indexed) ...[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$grams$g',
                          style: NxType.body.copyWith(
                            color: color,
                            fontWeight: NxType.strong,
                          ),
                        ),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _label,
                        ),
                        SizedBox(height: NxSpace.xs),
                        // Share of today's grams, as Bevel fills its grids:
                        // a composition, not a target.
                        _DotGrid(
                          fraction: total > 0 ? grams / total : 0,
                          color: color,
                        ),
                      ],
                    ),
                  ),
                  if (i < 2) SizedBox(width: NxSpace.xs),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A 4×6 grid of dots, lit from the bottom row up to [fraction].
class _DotGrid extends StatelessWidget {
  const _DotGrid({required this.fraction, required this.color});

  static const int _rows = 4;
  static const int _cols = 6;

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final lit = (fraction.clamp(0.0, 1.0) * _rows * _cols).round();
    return Column(
      children: [
        for (int r = 0; r < _rows; r++)
          Padding(
            padding: EdgeInsets.only(bottom: 0.7.w),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (int c = 0; c < _cols; c++)
                  Container(
                    width: 1.6.w,
                    height: 1.6.w,
                    decoration: BoxDecoration(
                      // Filled from the bottom-start corner.
                      color: ((_rows - 1 - r) * _cols + c) < lit
                          ? color
                          : color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Bevel's dial: short radial ticks around three quarters of a circle, lit
/// up to [fraction], with a white disc under them. [faded] lights every tick
/// in a soft tint instead, for a frame with no value behind it.
class _TickDialPainter extends CustomPainter {
  const _TickDialPainter({
    required this.fraction,
    required this.color,
    this.faded = false,
  });

  final double fraction;
  final Color color;
  final bool faded;

  static const int _count = 36;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;

    // The disc, with Bevel's soft lift.
    canvas.drawCircle(
      center.translate(0, radius * 0.04),
      radius * 0.86,
      Paint()
        ..color = _kInk.withValues(alpha: 0.06)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.08),
    );
    canvas.drawCircle(center, radius * 0.86, Paint()..color = Colors.white);

    // 270° of ticks, open at the bottom.
    const start = 0.75 * 3.141592653589793;
    const sweep = 1.5 * 3.141592653589793;
    final lit = (fraction.clamp(0.0, 1.0) * _count).round();
    final paint = Paint()
      ..strokeWidth = radius * 0.05
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < _count; i++) {
      final a = start + sweep * i / (_count - 1);
      final dir = Offset(cos(a), sin(a));
      paint.color = faded
          ? color.withValues(alpha: 0.18 + 0.5 * i / _count)
          : (i < lit ? color : _kLine);
      canvas.drawLine(
        center + dir * radius * 0.88,
        center + dir * radius * 0.99,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TickDialPainter old) =>
      old.fraction != fraction || old.color != color || old.faded != faded;
}

/// Today at a glance, after Bevel's Strain / Recovery / Sleep card: three
/// rings in one card with a single summary line beneath.
///
/// Nothing new is computed. Calories come from nutritionTodayProvider, steps
/// from stepsProvider / stepGoalProvider, and the workout ring from the same
/// today-state the hero card uses. Each ring opens the place its number
/// lives.
class _TodayRingsCard extends ConsumerWidget {
  const _TodayRingsCard();

  /// «تمرين واحد، تمرينين، 3–10 تمارين، 11+ تمرين».
  static String _exerciseCount(int n) =>
      L.t(n == 1 ? '1 exercise' : '$n exercises', switch (n) {
        1 => 'تمرين واحد',
        2 => 'تمرينين',
        <= 10 => '$n تمارين',
        _ => '$n تمرين',
      });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nutrition = ref.watch(nutritionTodayProvider);
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final kcalFraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;

    final steps = ref.watch(stepsProvider).asData?.value ?? 0;
    final goal = ref.watch(stepGoalProvider);
    final stepFraction = goal > 0 ? (steps / goal).clamp(0.0, 1.0) : 0.0;

    final routine = ref.watch(todaysRoutineProvider);
    final state = ref.watch(todayWorkoutStateProvider);
    const grouped = _groupedInt;

    // The workout ring has no percentage to show — a routine carries no
    // "done" flag — so it shows today's answer instead. A rest day is the
    // plan kept, so its ring is full.
    final (
      IconData wIcon,
      Color wColor,
      double wValue,
      String wSub,
    ) = switch (state) {
      TodayWorkoutState.scheduled => (
        Icons.fitness_center_rounded,
        kBrandOrange,
        0.0,
        _exerciseCount(routine?.exercises.length ?? 0),
      ),
      TodayWorkoutState.restDay => (
        Icons.nightlight_round,
        _kOnline,
        1.0,
        L.t('Rest day', 'يوم راحة'),
      ),
      TodayWorkoutState.coachEmpty => (
        Icons.person_outline_rounded,
        _kMuted,
        0.0,
        L.t('Nothing today', 'ما في تمرين'),
      ),
      TodayWorkoutState.noPlan => (
        Icons.auto_awesome_rounded,
        kBrandOrange,
        0.0,
        L.t('No plan yet', 'ما في خطة'),
      ),
      TodayWorkoutState.loading => (
        Icons.fitness_center_rounded,
        _kLine,
        0.0,
        '—',
      ),
    };

    // One summary line: food first, then steps.
    final String headline;
    if (tKcal > 0 && cKcal < tKcal) {
      headline = L.t(
        '${grouped(tKcal - cKcal)} kcal left today',
        'باقيلك ${grouped(tKcal - cKcal)} سعرة اليوم',
      );
    } else if (tKcal > 0) {
      headline = L.t("You've hit today's calories", 'وصلت هدف سعراتك اليوم');
    } else if (cKcal > 0) {
      headline = L.t(
        '${grouped(cKcal)} kcal so far today',
        'أكلت ${grouped(cKcal)} سعرة لحد هلأ',
      );
    } else {
      headline = L.t('Log your first meal today', 'سجّل أول وجبة اليوم');
    }
    final detail = steps >= goal
        ? L.t('Step goal reached — nice work.', 'وصلت هدف الخطوات، شغل نظيف.')
        : L.t(
            '${grouped(steps)} of ${grouped(goal)} steps so far.',
            'مشيت ${grouped(steps)} من ${grouped(goal)} خطوة.',
          );

    void toTab(int i) => ref.read(bottomNavIndexProvider.notifier).setIndex(i);

    return Container(
      // A hairline that warms from orange to blue, the reference's
      // gradient edge in the NEXUS colours.
      padding: const EdgeInsets.all(1.2),
      decoration: BoxDecoration(
        borderRadius: NxRadius.lgAll,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            kBrandOrange.withValues(alpha: 0.35),
            Colors.white,
            Colors.white,
            _kBlue.withValues(alpha: 0.30),
          ],
        ),
        boxShadow: _kCardShadow,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: NxRadius.lgAll,
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.only(top: NxSpace.md, bottom: NxSpace.sm),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _ring(
                        value: kcalFraction.toDouble(),
                        color: kBrandOrange,
                        center: tKcal > 0
                            ? Text(
                                '${(kcalFraction * 100).round()}%',
                                style: _ringNumber,
                              )
                            : Icon(
                                Icons.local_fire_department_rounded,
                                size: NxIconSize.md,
                                color: kBrandOrange,
                              ),
                        label: L.t('Calories', 'السعرات'),
                        sub: tKcal > 0
                            ? '${grouped(cKcal)} / ${grouped(tKcal)}'
                            : grouped(cKcal),
                        onTap: () => toTab(3),
                      ),
                    ),
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: _kLine,
                    ),
                    Expanded(
                      child: _ring(
                        value: stepFraction.toDouble(),
                        color: _kBlue,
                        center: Text(
                          '${(stepFraction * 100).round()}%',
                          style: _ringNumber,
                        ),
                        label: L.t('Steps', 'الخطوات'),
                        sub: '${grouped(steps)} / ${grouped(goal)}',
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const StepsDetailScreen(),
                          ),
                        ),
                      ),
                    ),
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: _kLine,
                    ),
                    Expanded(
                      child: _ring(
                        value: wValue,
                        color: wColor,
                        center: Icon(wIcon, size: NxIconSize.md, color: wColor),
                        label: L.t('Workout', 'التمرين'),
                        sub: wSub,
                        onTap: () => toTab(1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1, color: _kLine),
            Padding(
              padding: EdgeInsets.all(NxSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    size: NxIconSize.sm,
                    color: kBrandOrange,
                  ),
                  SizedBox(width: NxSpace.xs),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        text: '$headline\n',
                        style: NxType.body.copyWith(
                          color: _kInk,
                          fontWeight: NxType.strong,
                        ),
                        children: [
                          TextSpan(
                            text: detail,
                            style: NxType.caption.copyWith(
                              color: _kMuted,
                              height: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle get _ringNumber => NxType.body.copyWith(
    color: _kInk,
    fontWeight: NxType.strong,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  Widget _ring({
    required double value,
    required Color color,
    required Widget center,
    required String label,
    required String sub,
    required VoidCallback onTap,
  }) {
    return Pressable(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20.w,
            height: 20.w,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Bevel's lifted disc under the ring.
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    boxShadow: _kCardShadow,
                  ),
                ),
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: value,
                    strokeWidth: 2.2.w,
                    backgroundColor: _kFill,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                    strokeCap: StrokeCap.round,
                  ),
                ),
                center,
              ],
            ),
          ),
          SizedBox(height: NxSpace.xs),
          Text(
            label,
            style: NxType.caption.copyWith(
              color: _kInk,
              fontWeight: NxType.emphasis,
            ),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // Numbers read left to right even in Arabic: «1,100 / 2,400».
            textDirection: TextDirection.ltr,
            style: _label.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivitySection extends ConsumerStatefulWidget {
  const _ActivitySection();

  @override
  ConsumerState<_ActivitySection> createState() => _ActivitySectionState();
}

class _ActivitySectionState extends ConsumerState<_ActivitySection> {
  /// Which span the chart is showing.
  KcalRange _range = KcalRange.week;

  @override
  Widget build(BuildContext context) {
    final series = ref.watch(kcalSeriesProvider(_range));
    final rangeDelta = ref.watch(rangeVsPreviousProvider(_range));
    final macros = ref.watch(macroTotalsProvider(_range));
    final macroPoints = ref.watch(macroSeriesProvider(_range));
    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();


    // 1d is deliberately absent.
    //
    // This series is ONE POINT PER DAY, so a one-day window is a single value
    // — it drew as a lone dot floating in an empty card, which is not a chart
    // and told you nothing the big number underneath didn't already say.
    //
    // Today's figure has its own home: the Calories card at the top of the
    // dashboard, where a single number belongs.
    const labels = <KcalRange, String>{
      KcalRange.week: '1w',
      KcalRange.month: '1m',
      KcalRange.year: '1y',
      KcalRange.all: 'All',
    };

    return Container(
      padding: EdgeInsets.all(NxSpace.md),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The comparison — the thing this card was missing. It showed one
          // total with nothing to judge it against, so a big number meant
          // neither "good week" nor "bad week".
          if (rangeDelta.hasBase || series.loggedDays > 1) ...[
            Row(
              children: [
                if (rangeDelta.hasBase)
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.4.w,
                      vertical: 0.4.h,
                    ),
                    decoration: BoxDecoration(
                      // Neither direction is "good" on its own — eating more
                      // is right for a bulk and wrong for a cut — so this
                      // stays brand orange rather than green/red.
                      color: _kFill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          rangeDelta.isFlat
                              ? Icons.remove_rounded
                              : rangeDelta.isUp
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 11.sp,
                          color: _kInk,
                        ),
                        SizedBox(width: 1.w),
                        Text(
                          rangeDelta.label(asPercent: true),
                          style: NxType.caption.copyWith(
                            fontWeight: NxType.strong,
                            color: _kInk,
                          ),
                        ),
                        SizedBox(width: 1.2.w),
                        Text(
                          L.t('vs previous', 'عن السابقة'),
                          style: _label,
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                if (series.loggedDays > 1)
                  Text(
                    L.t(
                      'avg ${NumberFormat('#,##0').format(series.dailyAverage)}',
                      'المتوسط ${NumberFormat('#,##0').format(series.dailyAverage)}',
                    ),
                    style: _label.copyWith(fontWeight: NxType.emphasis),
                  ),
              ],
            ),
            SizedBox(height: NxSpace.sm),
          ],

          // Range tabs.
          //
          // Forced LTR: the labels are a left-to-right time axis (1d → All) in
          // Latin script, and under the app's RTL Directionality the row came
          // out reversed — "All" first, "1d" last — which reads as a different
          // control. The strip is pinned; the Arabic text around it is not.
          // A segmented control: one track, the chosen span a white pill on
          // it. The old solid-black selected tab was the darkest thing in
          // the card, darker than the data.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: _kFill,
                borderRadius: NxRadius.mdAll,
              ),
              child: Row(
                children: [
                  for (final entry in labels.entries)
                    Expanded(
                      child: Pressable(
                        onTap: () => setState(() => _range = entry.key),
                        child: AnimatedContainer(
                          duration: NxMotion.fast,
                          padding: EdgeInsets.symmetric(vertical: 1.h),
                          decoration: BoxDecoration(
                            color: _range == entry.key
                                ? Colors.white
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(
                              NxRadius.md - 3,
                            ),
                            boxShadow: _range == entry.key
                                ? _kCardShadow
                                : const [],
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            entry.value,
                            style: NxType.caption.copyWith(
                              fontWeight: NxType.strong,
                              color: _range == entry.key ? _kInk : _kMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(height: NxSpace.md),

          SizedBox(
            height: 13.h,
            width: double.infinity,
            // Empty is an invitation, not a grey box: it says what would
            // fill it and offers the way there.
            child: series.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          L.t(
                            'Log a meal to see your calories here',
                            'سجّل وجباتك وبتشوف سعراتك هون',
                          ),
                          textAlign: TextAlign.center,
                          style: _label,
                        ),
                        SizedBox(height: NxSpace.sm),
                        Pressable(
                          onTap: () => ref
                              .read(bottomNavIndexProvider.notifier)
                              .setIndex(3),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: NxSpace.md,
                              vertical: NxSpace.xs,
                            ),
                            decoration: BoxDecoration(
                              color: _kInk,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              L.t('Log a meal', 'سجّل وجبة'),
                              style: NxType.caption.copyWith(
                                fontWeight: NxType.strong,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : CustomPaint(
                    // Stacked by macro when the days carry macro data, plain
                    // orange when they do not. Older rows predate the day the
                    // writer started recording protein/carbs/fat, and drawing
                    // an empty stack for them would show a flat floor where
                    // the calorie line used to be.
                    painter: macroPoints.length == series.points.length &&
                            macroPoints.any((m) => m.total > 0)
                        ? _StackedMacroPainter(
                            points: macroPoints,
                            protein: _kProtein,
                            carbs: _kCarbs,
                            fat: _kFat,
                          )
                        : _AreaChartPainter(
                            values: series.points,
                            color: kBrandOrange,
                          ),
                  ),
          ),
          // A "0 kcal" under an empty chart said the same nothing twice.
          if (!series.isEmpty) ...[
            SizedBox(height: NxSpace.sm),
            Text.rich(
              TextSpan(
                text: NumberFormat('#,##0').format(series.total),
                style: _number,
                children: [TextSpan(text: ' $kcalUnit', style: _unit)],
              ),
            ),
          ],

          // ── What those calories were made of ────────────────────────────
          //
          // The card used to end at the total. A calorie figure on its own
          // cannot distinguish 2,300 kcal of protein and vegetables from
          // 2,300 kcal of bread — which is most of what a player wants to
          // know from it.
          //
          // Read from the same nutrition_history rows the chart above already
          // uses: daily_meal_plan_screen writes protein/carbs/fat beside the
          // calories on every day it records. No new storage, no new sync,
          // and the two halves of this card cannot disagree.
          if (!macros.isEmpty) ...[
            SizedBox(height: 2.h),
            _MacroBar(macros: macros),
          ],
        ],
      ),
    );
  }
}

/// The protein / carbs / fat split under the calorie total.
///
/// One stacked bar plus three labelled figures, rather than three separate
/// rings — the question being answered is "how was this divided", and a single
/// bar shows division in a way three gauges do not.
class _MacroBar extends StatelessWidget {
  const _MacroBar({required this.macros});

  final MacroTotals macros;

  @override
  Widget build(BuildContext context) {
    final parts = <({String label, int grams, Color color})>[
      (label: L.t('Protein', 'بروتين'), grams: macros.protein,
       color: _kProtein),
      (label: L.t('Carbs', 'كربوهيدرات'), grams: macros.carbs,
       color: _kCarbs),
      (label: L.t('Fat', 'دهون'), grams: macros.fat,
       color: _kFat),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The bar. Flex weights, so the three widths always sum to the full
        // width without any rounding gap — a percentage-of-parent approach
        // leaves a visible sliver when the shares do not divide evenly.
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 1.1.h,
            child: Row(
              children: [
                for (final p in parts)
                  if (p.grams > 0)
                    Expanded(
                      flex: p.grams,
                      child: ColoredBox(color: p.color),
                    ),
              ],
            ),
          ),
        ),
        SizedBox(height: 1.4.h),
        Row(
          children: [
            for (final p in parts) ...[
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 2.2.w,
                      height: 2.2.w,
                      decoration: BoxDecoration(
                        color: p.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    SizedBox(width: 1.6.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              '${NumberFormat('#,##0').format(p.grams)}'
                              '${L.t('g', 'غ')}',
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w900,
                                color: _kInk,
                                height: 1.1,
                              ),
                            ),
                          ),
                          Text(
                            p.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.sp,
                              fontWeight: FontWeight.w600,
                              color: _kMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
        SizedBox(height: 1.h),
        // Said out loud, because the bar is drawn by WEIGHT and a reader will
        // assume energy. Fat carries 9 kcal/g against 4 for the other two, so
        // a third of the bar in fat is closer to half the calories.
        Text(
          L.t(
            'Split by grams, not calories.',
            'التقسيم بالغرامات، لا بالسعرات.',
          ),
          style: TextStyle(
            fontSize: 10.5.sp,
            fontWeight: FontWeight.w500,
            color: _kMuted,
          ),
        ),
      ],
    );
  }
}

/// The same day-by-day calorie area as [_AreaChartPainter], split into the
/// three macros that made it up.
///
/// STACKED, NOT OVERLAID. Three separate lines would let a reader compare
/// protein against fat but would say nothing about the day — and on this axis
/// they would sit almost on top of each other. Stacked, the outline of the top
/// band is still the calorie curve the card's total describes, and the bands
/// beneath say what it was built from.
///
/// Everything is converted to CALORIES upstream (see MacroDayPoint): grams
/// cannot be stacked, because a gram of fat is worth 9 and a gram of protein 4.
class _StackedMacroPainter extends CustomPainter {
  _StackedMacroPainter({
    required this.points,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  final List<MacroDayPoint> points;
  final Color protein;
  final Color carbs;
  final Color fat;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    // Scaled to the tallest DAY, not the tallest band, and never to zero.
    final peak = points
        .map((p) => p.total)
        .reduce((a, b) => a > b ? a : b);
    if (peak <= 0) return;

    final dx = points.length == 1 ? 0.0 : size.width / (points.length - 1);
    double x(int i) => points.length == 1 ? size.width / 2 : i * dx;
    double y(double v) => size.height - (v / peak) * size.height;

    // Bottom band first, then each one stacked on the running total, so a
    // later band paints over the join rather than leaving a hairline.
    final bands = <(Color, double Function(MacroDayPoint))>[
      (protein, (p) => p.proteinKcal),
      (carbs, (p) => p.proteinKcal + p.carbsKcal),
      (fat, (p) => p.total),
    ];

    for (final (color, height) in bands.reversed) {
      final path = Path()..moveTo(x(0), size.height);
      for (var i = 0; i < points.length; i++) {
        path.lineTo(x(i), y(height(points[i])));
      }
      path
        ..lineTo(x(points.length - 1), size.height)
        ..close();

      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.85));
    }

    // A single point is a dot, not an area — the same fallback the calorie
    // painter makes, so one logged day looks the same in both.
    if (points.length == 1) {
      canvas.drawCircle(
        Offset(x(0), y(points.first.total)),
        3,
        Paint()..color = fat,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StackedMacroPainter old) =>
      old.points.length != points.length ||
      old.points.isNotEmpty &&
          points.isNotEmpty &&
          old.points.last.total != points.last.total;
}

class _AreaChartPainter extends CustomPainter {
  _AreaChartPainter({required this.values, required this.color});

  final List<int> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    final maxValue = values.reduce((a, b) => a > b ? a : b).toDouble();
    // All-zero history would divide by zero below.
    if (maxValue <= 0) return;

    // A single data point has no line to draw — mark it instead.
    if (values.length == 1) {
      canvas.drawCircle(
        Offset(size.width / 2, size.height * 0.5),
        4,
        Paint()..color = color,
      );
      return;
    }

    final dx = size.width / (values.length - 1);
    // Inset the top so the peak's stroke isn't clipped by the canvas edge.
    double yFor(int v) => size.height * (1 - (v / maxValue)) * 0.88 + 4;

    final line = Path()..moveTo(0, yFor(values.first));
    for (var i = 1; i < values.length; i++) {
      line.lineTo(dx * i, yFor(values[i]));
    }

    // Fill under the curve, closed along the bottom edge.
    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0.28),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // End dot on the most recent day.
    canvas.drawCircle(
      Offset(size.width, yFor(values.last)),
      3.6,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _AreaChartPainter old) {
    if (old.color != color) return true;
    // Compared element by element rather than with listEquals: that helper
    // lives in foundation.dart, and material.dart only re-exports a `show`
    // subset of it that leaves listEquals out.
    if (old.values.length != values.length) return true;
    for (var i = 0; i < values.length; i++) {
      if (old.values[i] != values[i]) return true;
    }
    return false;
  }
}

/// The picture at the top of a meal card.
///
/// Three sources, in order of how much they actually know about the meal:
///
///   1. the emoji the COACH chose — real data, for plans whose free-text names
///      no photograph could be matched to;
///   2. the photo mapped from a TEMPLATE meal name (the closed set of seven);
///   3. a neutral tinted panel, when the asset is missing.
///
/// Step 3 is why the card is shippable before the photography exists: a missing
/// file degrades to a tinted block with a fork glyph, not Flutter's grey broken
/// image box.
class _MealVisual extends StatelessWidget {
  const _MealVisual({required this.meal});

  final DashMeal meal;

  @override
  Widget build(BuildContext context) {
    if (meal.icon.isNotEmpty && meal.icon != '🍽️') {
      return _panel(child: Text(meal.icon, style: TextStyle(fontSize: 30.sp)));
    }

    return Image.asset(
      'assets/images/meals/${mealImageFor(meal.name)}.jpg',
      fit: BoxFit.cover,
      // Decoded at roughly the on-screen width rather than full size.
      cacheWidth: 500,
      errorBuilder: (c, e, st) => _panel(
        child: Icon(
          Icons.restaurant_rounded,
          size: 26.sp,
          color: kBrandOrange.withValues(alpha: 0.55),
        ),
      ),
    );
  }

  Widget _panel({required Widget child}) {
    return Container(
      color: kBrandOrange.withValues(alpha: 0.10),
      alignment: Alignment.center,
      child: child,
    );
  }
}

/// Today's card while the plan is still loading: the hero's own shape and
/// colour, so nothing jumps when the workout lands.
///
/// For the first 250 ms it is a plain navy block — a fast load never shows
/// the placeholder bars at all — then two soft bars pulse until the data
/// arrives. Under reduced motion the bars hold still.
class _HeroSkeleton extends StatefulWidget {
  const _HeroSkeleton();

  @override
  State<_HeroSkeleton> createState() => _HeroSkeletonState();
}

class _HeroSkeletonState extends State<_HeroSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: NxMotion.breathe,
    lowerBound: 0.35,
  );
  Timer? _delay;
  bool _showBars = false;

  @override
  void initState() {
    super.initState();
    _delay = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() => _showBars = true);
      // Stops on its own: the widget leaves the tree the moment the plan
      // arrives, and dispose() stops the controller with it.
      if (!MediaQuery.of(context).disableAnimations) {
        _pulse.repeat(reverse: true);
      } else {
        _pulse.value = 0.6;
      }
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Widget _bar(double widthFactor, double height) => FractionallySizedBox(
    widthFactor: widthFactor,
    alignment: AlignmentDirectional.centerStart,
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: _kHeroRaised,
        borderRadius: BorderRadius.circular(99),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: L.t("Loading today's workout", 'عم نجيب تمرين اليوم'),
      child: Container(
        height: 26.h,
        width: double.infinity,
        padding: EdgeInsets.all(NxSpace.md),
        decoration: BoxDecoration(
          color: _kDark,
          borderRadius: NxRadius.lgAll,
          boxShadow: _kHeroShadow,
        ),
        child: !_showBars
            ? null
            : FadeTransition(
                opacity: _pulse,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _bar(0.55, NxSpace.lg),
                    SizedBox(height: NxSpace.xs),
                    _bar(0.35, NxSpace.sm),
                  ],
                ),
              ),
      ),
    );
  }
}
