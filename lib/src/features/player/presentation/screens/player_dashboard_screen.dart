import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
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
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/fade_indexed_stack.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../../features/ai_tracking/providers/followed_plan_provider.dart';
import '../../../../features/ai_tracking/services/ai_tracking_service.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../../features/coach/presentation/screens/notifications_sheet.dart';
import '../../../../features/coach/providers/notifications_provider.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_live_screen.dart';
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
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../profile/data/avatar_catalog.dart';
import '../../providers/dashboard_providers.dart';
import '../../providers/metric_history_provider.dart';
import 'fitness_score_screen.dart';

// ── Dashboard palette ────────────────────────────────────────────────────────
// The screen used to be built on #FA4D5E (red) over an #F5F5F7 page. The
// redesign moves it onto the brand orange over white, with #F5F5F7 demoted from
// page background to card fill — the same three roles every other redesigned
// screen now uses, so a card lifted from here looks native anywhere else.
const Color _kInk = Color(0xFF0D0D0F); // primary text
const Color _kMuted = Color(0xFF8A8A90); // secondary text
const Color _kLine = Color(0xFFE9EBEE); // hairline borders
const Color _kFill = Color(0xFFF5F5F7); // card / chip fill
const Color _kDark = Color(0xFF141416); // dark hero cards
const Color _kRest = Color(0xFF2E9E5B); // rest day — NexusPalette.good

// Macro colours, mirroring NexusPalette.protein/carbs/fat. Copied rather than
// imported for the same reason every other colour on this screen is a local
// _k constant: the file defines its own palette block at the top, and one
// stray import would leave two sources for the same three values.
const Color _kProtein = Color(0xFF147C8C);
const Color _kCarbs = Color(0xFFB8730E);
const Color _kFat = Color(0xFFC7433F);

class BottomNavIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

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
  final planPrefs = ref.watch(planSourceProvider).asData?.value;
  if (planPrefs?.isCoach ?? false) return TodayWorkoutState.coachEmpty;

  final hasPlan = ref.watch(splitSetupStatusProvider).value ?? false;
  return hasPlan ? TodayWorkoutState.restDay : TodayWorkoutState.noPlan;
});

String _weekdayCode(DateTime date) {
  const weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
  return weekdays[date.weekday - 1];
}

class PlayerDashboardScreen extends ConsumerStatefulWidget {
  const PlayerDashboardScreen({super.key});

  @override
  ConsumerState<PlayerDashboardScreen> createState() =>
      _PlayerDashboardScreenState();
}

class _PlayerDashboardScreenState extends ConsumerState<PlayerDashboardScreen> {
  /// Number of bottom-nav destinations. Must match _buildNavBarContent.
  static const int _tabCount = 5;

  /// Tabs the user has opened at least once. Everything in here stays mounted
  /// for the rest of the session; everything else is still an empty box, so a
  /// player who never opens Community never pays for building it.
  final Set<int> _visitedTabs = {0};

  @override
  void initState() {
    super.initState();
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
      1 => const AiCoachFlowCoordinator(),
      2 => const HubScreen(),
      3 => const NutritionFlowCoordinator(),
      4 => const CommunityScreen(),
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
    // No SafeArea here any more: the header is a dark panel that deliberately
    // runs behind the status bar, so it has to receive the top inset itself
    // rather than have a SafeArea eat it first. Everything below the header is
    // re-padded in the inner Column.
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Name, initials and body metrics — the header's business alone.
          Consumer(
            builder: (context, ref, _) => _buildTopBar(
              context: context,
              ref: ref,
              metrics:
                  ref.watch(bodyMetricsProvider).value ?? const BodyMetrics(),
              firstName: ref.watch(currentUserFirstNameProvider),
              initials: ref.watch(currentUserInitialsProvider),
            ),
          ),
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: 4.4.w,
              end: 4.4.w,
              bottom: 13.3.h,
              top: 2.6.h,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            // Both banners read the user document, and only the user
            // document. Wrapped together so one Firestore tick redraws these
            // two boxes instead of the page.
            Consumer(
              builder: (context, ref, _) {
                final userModel =
                    ref.watch(currentUserModelProvider).asData?.value;
                final now = DateTime.now();
                final subEnd = userModel?.subscriptionEnd;
                final owes = userModel?.amountRemaining ?? 0.0;

                int? daysLeft;
                if (subEnd != null) {
                  // difference().inDays truncates toward zero, so a sub that
                  // expired a few hours ago reported "0 days left" while the
                  // expired overlay was already showing (BUG-5 fix): anything
                  // before now counts as expired.
                  daysLeft =
                      subEnd.isBefore(now) ? -1 : subEnd.difference(now).inDays;
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
            if (daysLeft != null && daysLeft <= 7)
              Container(
                margin: EdgeInsets.only(bottom: 2.h),
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  color: daysLeft < 0
                      ? const Color(0xFFE53935).withValues(alpha: 0.1)
                      : const Color(0xFFFF9500).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4.w),
                  border: Border.all(
                    color: daysLeft < 0
                        ? const Color(0xFFE53935)
                        : const Color(0xFFFF9500),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      daysLeft < 0
                          ? Icons.error_outline
                          : Icons.warning_amber_rounded,
                      color: daysLeft < 0
                          ? const Color(0xFFE53935)
                          : const Color(0xFFFF9500),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Text(
                        daysLeft < 0
                            ? 'dash_sub_expired'.tr(context)
                            : '${'dash_sub_expires_in'.tr(context)}$daysLeft ${'days'.tr(context)}',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: daysLeft < 0
                              ? const Color(0xFFE53935)
                              : const Color(0xFFFF9500),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (owes > 0)
              Container(
                margin: EdgeInsets.only(bottom: 2.h),
                padding: EdgeInsets.all(4.w),
                decoration: BoxDecoration(
                  color: const Color(0xFFE53935).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(4.w),
                  border: Border.all(color: const Color(0xFFE53935)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.payments_outlined,
                      color: Color(0xFFE53935),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Text(
                        // toStringAsFixed(2) — owes is a double built from
                        // subtraction/addition elsewhere (admin_repository.dart
                        // etc.), so interpolating it raw could show floating-
                        // point noise like "25.5000000001" instead of "25.50".
                        '${'dash_outstanding_balance'.tr(context)}${owes.toStringAsFixed(2)}${'dash_pay_reception'.tr(context)}',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFE53935),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
                  ],
                );
              },
            ),
            SizedBox(height: 1.3.h),

            // ── Fitness metrics ─────────────────────────────────────────────
            _buildSectionHeader(
              title: L.t('Fitness Metrics', 'مؤشراتك'),
              linkText: 'details'.tr(context),
              // This link was a no-op (onTap: () {}) originally, then pointed
              // at Profile for want of anywhere better. It now opens the
              // six-axis radar, which is what it always meant.
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const FitnessScoreScreen()),
              ),
            ),
            SizedBox(height: 1.7.h),
            Consumer(
              builder: (context, ref, _) => _buildTodayStatsCard(
                context,
                ref,
                ref.watch(bodyMetricsProvider).value ?? const BodyMetrics(),
                ref.watch(nutritionTodayProvider),
              ),
            ),
            SizedBox(height: 3.3.h),

            // ── Today's workout ─────────────────────────────────────────────
            _buildSectionHeader(
              title: 'todays_workout'.tr(context),
              linkText: 'full_plan'.tr(context),
              onTap: () =>
                  ref.read(bottomNavIndexProvider.notifier).setIndex(1),
            ),
            SizedBox(height: 1.7.h),
            Consumer(
              builder: (context, ref, _) => _buildTodayWorkoutCard(
                context,
                ref.watch(todaysRoutineProvider),
                ref,
              ),
            ),
            SizedBox(height: 3.3.h),

            // ── Diet & nutrition ────────────────────────────────────────────
            // Heading and strip appear together or not at all.
            // The strip watches today's meals; the heading only exists when
            // the strip does, so both live under the same Consumer.
            Consumer(
              builder: (context, ref, _) {
                final strip = _buildMealsStrip(context, ref);
                if (strip == null) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(
                      title: L.t('Diet & Nutrition', 'التغذية'),
                      linkText: 'details'.tr(context),
                      onTap: () =>
                          ref.read(bottomNavIndexProvider.notifier).setIndex(3),
                    ),
                    SizedBox(height: 1.7.h),
                    strip,
                    SizedBox(height: 3.3.h),
                  ],
                );
              },
            ),

            // Directly under the nutrition strip, so it belongs to that band
            // rather than floating as a promo. Vanishes on its own when no
            // kitchen is open, which is why it carries no heading of its own
            // — a heading would leave an orphaned title behind it.
            //
            // EdgeInsets.zero: this Column is already inset 4.w all round,
            // and the widget's default would indent it past every card here.
            const MealMarketEntry(padding: EdgeInsets.zero),
            SizedBox(height: 3.3.h),

            // ── Activities ──────────────────────────────────────────────────
            _buildSectionHeader(
              title: L.t('Activities', 'نشاطك'),
              linkText: 'details'.tr(context),
              onTap: () =>
                  ref.read(bottomNavIndexProvider.notifier).setIndex(3),
            ),
            SizedBox(height: 1.7.h),
            // const, so Flutter reuses the same widget instance and skips
            // this subtree entirely unless its own state or providers change.
            const _ActivitySection(),
            SizedBox(height: 3.3.h),

            // ── Coaches ─────────────────────────────────────────────────────
            Text(
              L.t('Your Coaches', 'مدرباك'),
              style: TextStyle(
                fontSize: 19.1.sp,
                fontWeight: FontWeight.w800,
                color: _kInk,
              ),
            ),
            SizedBox(height: 1.7.h),
            // Was a Builder — which gave it a context but no ref, so the
            // coach and user documents had to be watched at the root and
            // passed in. A Consumer gives it both.
            Consumer(
              builder: (context, ref, _) {
                final coach = ref.watch(assignedCoachProvider).asData?.value;
                final userModel =
                    ref.watch(currentUserModelProvider).asData?.value;

                // Derive live name: prefer streaming coach doc, fall back to
                // cached field.
                final coachFirstName = coach?.firstName?.trim() ?? '';
                final coachLastName = coach?.lastName?.trim() ?? '';
                final liveName =
                    (coachFirstName.isNotEmpty || coachLastName.isNotEmpty)
                    ? '$coachFirstName $coachLastName'.trim()
                    : (userModel?.assignedCoachName?.trim().isNotEmpty ?? false
                          ? userModel!.assignedCoachName!
                          : null);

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
                  humanTitle: liveName ?? 'dash_assigned_coach'.tr(context),
                  humanSubtitle: coach != null && isCoachOnline
                      ? L.t('Online now', 'متصل الآن')
                      : 'dash_human_coach_preview'.tr(context),
                  isCoachOnline: coach != null && isCoachOnline,
                  onHumanTap: () {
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
                            participantName:
                                liveName ?? 'coach_label'.tr(context),
                          ),
                        ),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('no_coach_assigned_yet'.tr(context)),
                        ),
                      );
                    }
                  },
                );
              },
            ),
            SizedBox(height: 3.3.h),

            // ── Kept from the previous dashboard ────────────────────────────
            // The Form Checker has no counterpart in the reference design, but
            // it is a feature players already use, so it moves down rather
            // than out. (The active-days streak strip that used to sit here
            // was removed outright.)
            _buildFormCheckerCard(context),

            // The subscription banner lives permanently above the bottom nav
            // bar (see _buildBottomNav), so it isn't repeated inline here.
            SizedBox(height: 3.3.h),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Header: one dark panel running edge to edge and behind the status bar,
  /// holding the date, the bell, the avatar, the greeting and the chips.
  ///
  /// Every tap target below is the same one it was before the redesign —
  /// Profile, /admin, and the notifications sheet — and the admin button is
  /// still gated on isAdminLevel, not isPrivileged, so a coach never sees a
  /// shortcut that bounces them straight back.
  Widget _buildTopBar({
    required BuildContext context,
    required WidgetRef ref,
    required BodyMetrics metrics,
    String? firstName,
    String initials = '?',
  }) {
    // Read here rather than threaded down through _getTab and
    // _buildDashboardView: the header already receives `ref`, and adding a
    // parameter to three signatures to carry one string is churn for nothing.
    final me = ref.watch(currentUserModelProvider).asData?.value;
    final photoRef = avatarRef(
      photoUrl: me?.photoUrl,
      avatarId: me?.avatarId,
    );

    // L.t (inline strings) instead of new .tr keys — immune to the
    // static-translation-map cache that only refreshes on full restart.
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
      // The panel sits under the status bar, so the clock and battery have to
      // flip to light. AnnotatedRegion (rather than a setState in initState)
      // scopes this to whatever is actually at the top of the screen: scroll
      // the panel away and the icons go back to dark on their own, and the
      // other four tabs are never affected.
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: _kDark,
          borderRadius: BorderRadiusDirectional.only(
            bottomStart: Radius.circular(7.w),
            bottomEnd: Radius.circular(7.w),
          ),
        ),
        child: Stack(
          children: [
            // Diagonal sheen from the reference. Clipped to the panel so the
            // streaks can overrun its edges without painting over the page.
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadiusDirectional.only(
                  bottomStart: Radius.circular(7.w),
                  bottomEnd: Radius.circular(7.w),
                ),
                child: IgnorePointer(
                  child: CustomPaint(painter: _HeaderSheenPainter()),
                ),
              ),
            ),

            Padding(
              // Status-bar height, taken here because SafeArea was removed
              // above. + a little breathing room under the clock.
              padding: EdgeInsets.fromLTRB(
                4.4.w,
                MediaQuery.paddingOf(context).top + 1.4.h,
                4.4.w,
                2.4.h,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // ── Date ───────────────────────────────────────────────
                      Icon(
                        Icons.calendar_today_rounded,
                        size: 13.sp,
                        color: Colors.white.withValues(alpha: 0.45),
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        dashboardDateLabel(DateTime.now(), isAr),
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white.withValues(alpha: 0.55),
                          letterSpacing: 0.6,
                        ),
                      ),
                      const Spacer(),

                      // ── Admin shortcut ─────────────────────────────────────
                      Builder(
                        builder: (context) {
                          final role =
                              ref
                                  .watch(currentUserModelProvider)
                                  .asData
                                  ?.value
                                  ?.role ??
                              '';
                          // isPrivileged (not used here) also includes 'coach'
                          // — but this button pushes /admin, and
                          // AdminDashboardScreen only allows
                          // admin/owner/gym_admin, kicking anyone else straight
                          // back to /dashboard. Use the stricter isAdminLevel so
                          // a coach never sees a shortcut that immediately
                          // bounces them.
                          if (!AppRole.isAdminLevel(role)) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            // Directional so it mirrors correctly in Arabic.
                            padding: EdgeInsetsDirectional.only(end: 2.2.w),
                            child: _circleAction(
                              icon: Icons.admin_panel_settings_rounded,
                              onTap: () => context.push('/admin'),
                            ),
                          );
                        },
                      ),

                      // ── Notifications ──────────────────────────────────────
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
                              top: -0.6.h,
                              end: -1.2.w,
                              child: Container(
                                constraints: BoxConstraints(minWidth: 4.4.w),
                                height: 4.4.w,
                                padding: EdgeInsets.symmetric(horizontal: 1.w),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFF3B30),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(color: _kDark, width: 1.5),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  // A profile that still needs filling in has
                                  // no count behind it — it is a nudge, not a
                                  // message — so it shows as a bare dot.
                                  unreadCount == 0
                                      ? ''
                                      : unreadCount > 9
                                      ? '9+'
                                      : '$unreadCount',
                                  style: TextStyle(
                                    fontSize: 9.sp,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    height: 1,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 2.4.h),

                  // ── Greeting ─────────────────────────────────────────────
                  Pressable(
                    onTap: openProfile,
                    child: Row(
                      children: [
                        // The comment this replaces said "the app has no photo
                        // upload for players" — it does now, and it has
                        // bundled avatars too. Squircle rather than a circle,
                        // so it matches the frame on the profile header.
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4.5.w),
                          child: SizedBox(
                            width: 15.w,
                            height: 15.w,
                            child: UserAvatar(
                              size: 15.w,
                              // rectangle: the ClipRRect above owns the shape.
                              shape: BoxShape.rectangle,
                              imageRef: photoRef,
                              initials: initials,
                            ),
                          ),
                        ),
                        SizedBox(width: 3.4.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  greeting,
                                  style: TextStyle(
                                    fontSize: 21.sp,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                              ),
                              SizedBox(height: 0.7.h),
                              Row(
                                children: [
                                  // Real numbers only. The reference's "88%
                                  // Healthy" has no equivalent here — the app
                                  // computes no health score — so the chips
                                  // show weight and the profile-completion
                                  // nudge instead of a made-up percentage.
                                  if (metrics.weight > 0)
                                    _headerChip(
                                      Icons.monitor_weight_rounded,
                                      '${metrics.weight.toStringAsFixed(1)} ${'kg_upper'.tr(context).toLowerCase()}',
                                      kBrandOrange,
                                    ),
                                  if (metrics.weight > 0 &&
                                      hasMissingProfileData) ...[
                                    SizedBox(width: 2.w),
                                    Container(
                                      width: 1.h,
                                      height: 1.h,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.30,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    SizedBox(width: 2.w),
                                  ],
                                  if (hasMissingProfileData)
                                    _headerChip(
                                      Icons.error_outline_rounded,
                                      L.t('Complete profile', 'أكمل ملفك'),
                                      const Color(0xFF3B82F6),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          // arrow_forward_ios carries matchTextDirection —
                          // Flutter mirrors it for Arabic on its own.
                          Icons.arrow_forward_ios_rounded,
                          size: 15.sp,
                          color: Colors.white.withValues(alpha: 0.45),
                        ),
                      ],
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

  /// Rounded-square button used for the header's admin / bell actions.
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
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(3.6.w),
        ),
        child: Stack(
          // The badge hangs outside the button's box, so it must not be cut.
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 21.sp),
            ?badge,
          ],
        ),
      ),
    );
  }

  Widget _headerChip(IconData icon, String label, Color iconColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13.sp, color: iconColor),
        SizedBox(width: 1.4.w),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w700,
            color: Colors.white.withValues(alpha: 0.85),
          ),
        ),
      ],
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
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 19.1.sp,
            fontWeight: FontWeight.w800,
            color: _kInk,
            letterSpacing: -0.3,
          ),
        ),
        Pressable(
          onTap: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                // Strip legacy text arrows (the icon below is the only
                // arrow now) — also covers the stale pre-restart cache.
                linkText.replaceAll('←', '').replaceAll('→', '').trim(),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: kBrandOrange,
                ),
              ),
              SizedBox(width: 1.w),
              // arrow_forward_ios auto-mirrors in RTL → points like the
              // reference (التفاصيل ‹).
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14.sp,
                color: kBrandOrange,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Fitness metrics — a horizontal strip of coloured cards (reference:
  // "Fitness Metrics"). Same four data sources as the old stacked panel:
  // today's calories, body weight, the 7-day kcal total and the overall weight
  // change; plus the two wearable rows, which still lead to ConnectDeviceScreen.
  //
  // Nothing here invents a number. The reference's "Hydration 781ml" card has
  // no counterpart because the app tracks no water intake — BodyMetrics.water
  // is body-water percentage from an InBody scan, which is a different quantity
  // entirely, and printing it under a droplet icon would be a lie.
  Widget _buildTodayStatsCard(
    BuildContext context,
    WidgetRef ref,
    BodyMetrics metrics,
    Map<String, int> nutrition,
  ) {
    final cKcal = nutrition['cKcal'] ?? 0;
    final tKcal = nutrition['tKcal'] ?? 0;
    final kcalFraction = tKcal > 0 ? (cKcal / tKcal).clamp(0.0, 1.0) : 0.0;

    final weightStr = metrics.weight > 0
        ? metrics.weight.toStringAsFixed(1)
        : '--';
    final kgUnit = 'kg_upper'.tr(context).toLowerCase();
    final kcalUnit = 'kcal_upper'.tr(context).toLowerCase();

    // Latest-entry delta (drives the sparkline's direction).
    final hasDelta = metrics.weight > 0 && metrics.previousWeight > 0;
    final delta = hasDelta ? metrics.weight - metrics.previousWeight : 0.0;

    // Overall change since the first recorded weight.
    final hasChange = metrics.weight > 0 && metrics.initialWeight > 0;
    final change = hasChange ? metrics.weight - metrics.initialWeight : 0.0;
    final changeStr = hasChange
        ? '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)}'
        : '--';

    final weekKcal = ref.watch(weeklyKcalTotalProvider);
    final week = ref.watch(kcalSeriesProvider(KcalRange.week));

    // The comparisons. Every card that CAN be compared now is — that was the
    // gap: a card showed one day's figure with nothing to judge it against.
    final kcalDelta = ref.watch(caloriesVsWeekProvider);
    final weekDelta = ref.watch(weekVsLastWeekProvider);

    // A REAL weight series, from the dated snapshots body_metrics_provider
    // writes. The sparkline used to be _SparklinePainter(upward: …) — a canned
    // zigzag whose only real input was whether the last change was up or down.
    // It drew the same shape for everyone.
    final weightHistory = ref.watch(metricHistoryProvider).asData?.value ?? const [];
    final weightPoints = weightHistory
        .where((d) => d.weight > 0)
        .map((d) => d.weight)
        .toList();


    return SizedBox(
      height: 21.h,
      child: ListView(
        scrollDirection: Axis.horizontal,
        // The strip is edge-to-edge, so it needs the page padding the parent
        // Column already applies undone at the start and re-applied inside.
        padding: EdgeInsets.zero,
        children: [
          // ── Calories ─────────────────────────────────────────────────────
          _metricCard(
            bg: kBrandOrange,
            fg: Colors.white,
            label: 'dash_calories_today'.tr(context),
            icon: Icons.local_fire_department_rounded,
            chart: _MetricBars(
              values: week.points,
              color: Colors.white,
              dimColor: Colors.white.withValues(alpha: 0.35),
            ),
            value: '$cKcal',
            unit: tKcal > 0 ? '/ $tKcal' : kcalUnit,
            footer: tKcal <= 0
                ? 'dash_no_plan'.tr(context)
                : cKcal > tKcal
                ? 'dash_over'.tr(context)
                : 'dash_on_track'.tr(context),
            progress: kcalFraction.toDouble(),
            // vs the average of the earlier days this week — see
            // caloriesVsWeekProvider for why it's an average, not yesterday.
            delta: kcalDelta,
            deltaAsPercent: true,
            onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(3),
          ),
          SizedBox(width: 3.w),

          // ── Body weight ──────────────────────────────────────────────────
          _metricCard(
            bg: const Color(0xFF2563EB),
            fg: Colors.white,
            label: 'dash_body_weight'.tr(context),
            icon: Icons.monitor_weight_rounded,
            chart: weightPoints.length >= 2
                ? CustomPaint(
                    painter: _WeightLinePainter(
                      values: weightPoints,
                      color: Colors.white,
                    ),
                    size: Size.infinite,
                  )
                // One reading is not a line. Rather than draw a fake trend,
                // the card simply shows nothing until there are two.
                : const SizedBox.shrink(),
            value: weightStr,
            unit: kgUnit,
            delta: hasDelta
                ? MetricDelta(value: delta, hasBase: true)
                : const MetricDelta.none(),
            footer: hasChange
                ? '${'dash_weight_change'.tr(context)}  $changeStr $kgUnit'
                : 'dash_updated'.tr(context),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfileScreen()),
            ),
          ),
          SizedBox(width: 3.w),

          // ── Week total ───────────────────────────────────────────────────
          _metricCard(
            bg: _kDark,
            fg: Colors.white,
            label: 'dash_week_total'.tr(context),
            icon: Icons.calendar_month_rounded,
            chart: _MetricBars(
              values: week.points,
              color: kBrandOrange,
              dimColor: Colors.white.withValues(alpha: 0.18),
            ),
            value: NumberFormat('#,##0').format(weekKcal),
            unit: kcalUnit,
            // This week against the seven days before it.
            delta: weekDelta,
            deltaAsPercent: true,
            onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(3),
          ),
          SizedBox(width: 3.w),

          // ── Wearables ────────────────────────────────────────────────────
          // Still two separate entries into ConnectDeviceScreen, still showing
          // em-dashes rather than zeros: a zero would read as "you slept 0
          // hours", which is a different claim from "no watch connected".
          _metricCard(
            bg: _kFill,
            fg: _kInk,
            label: 'dash_sleep_last_night'.tr(context),
            icon: Icons.bedtime_rounded,
            iconColor: const Color(0xFF6F4FE0),
            value: '— —',
            unit: 'dash_hour_unit'.tr(context),
            dim: true,
            footer: 'dash_no_watch_yet'.tr(context),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ConnectDeviceScreen()),
            ),
          ),
          SizedBox(width: 3.w),
          _metricCard(
            bg: _kFill,
            fg: _kInk,
            label: 'dash_avg_hr'.tr(context),
            icon: Icons.favorite_rounded,
            iconColor: const Color(0xFF1F9D4D),
            value: '— —',
            unit: 'bpm',
            dim: true,
            footer: 'dash_no_watch_yet'.tr(context),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ConnectDeviceScreen()),
            ),
          ),
        ],
      ),
    );
  }

  /// One card in the Fitness Metrics strip.
  Widget _metricCard({
    required Color bg,
    required Color fg,
    required String label,
    required IconData icon,
    required String value,
    required String unit,
    Color? iconColor,
    Widget? chart,
    String? footer,
    double? progress,
    bool dim = false,
    MetricDelta? delta,
    bool deltaAsPercent = false,
    int deltaDecimals = 1,
    VoidCallback? onTap,
  }) {
    final subtle = fg.withValues(alpha: 0.65);
    return Pressable(
      onTap: onTap,
      child: Container(
        width: 42.w,
        padding: EdgeInsets.all(3.6.w),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w800,
                      color: subtle,
                    ),
                  ),
                ),
                // The comparison badge, beside the icon.
                //
                // Hidden entirely when there is no earlier period — an arrow
                // pointing at nothing is worse than no arrow, and "0%" would
                // claim the figure held steady when in fact nothing was
                // measured before it.
                if (delta != null && delta.hasBase) ...[
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 1.8.w,
                      vertical: 0.2.h,
                    ),
                    decoration: BoxDecoration(
                      // On a COLOURED card this is a translucent white pill.
                      // On a light one, alpha-18 of ink gave a washed grey
                      // that the ink text then sat on almost invisibly — so
                      // the light case gets solid white instead.
                      color: bg.computeLuminance() > 0.5
                          ? Colors.white
                          : fg.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          delta.isFlat
                              ? Icons.remove_rounded
                              : delta.isUp
                              ? Icons.arrow_upward_rounded
                              : Icons.arrow_downward_rounded,
                          size: 10.sp,
                          color: fg,
                        ),
                        SizedBox(width: 0.6.w),
                        Text(
                          delta.label(
                            asPercent: deltaAsPercent,
                            decimals: deltaDecimals,
                          ),
                          style: TextStyle(
                            fontSize: 10.sp,
                            fontWeight: FontWeight.w900,
                            color: fg,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                ],
                Icon(icon, size: 16.sp, color: iconColor ?? subtle),
              ],
            ),

            // The chart takes whatever vertical space the text leaves, so a
            // long translated label shrinks the graph instead of overflowing.
            Expanded(child: chart ?? const SizedBox.shrink()),

            if (progress != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 0.7.h,
                  backgroundColor: fg.withValues(alpha: 0.22),
                  valueColor: AlwaysStoppedAnimation<Color>(fg),
                ),
              ),
              SizedBox(height: 1.h),
            ],

            Text.rich(
              TextSpan(
                text: value,
                style: TextStyle(
                  fontSize: 21.sp,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                  color: dim ? fg.withValues(alpha: 0.45) : fg,
                ),
                children: [
                  TextSpan(
                    text: ' $unit',
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: subtle,
                    ),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (footer != null)
              Text(
                footer,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                  color: subtle,
                ),
              ),
          ],
        ),
      ),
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

      return Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(5.w, 4.h, 5.w, 4.h),
        decoration: BoxDecoration(
          color: _kFill,
          borderRadius: BorderRadius.circular(5.w),
        ),
        child: Column(
          children: [
            Container(
              width: 16.w,
              height: 16.w,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: tint, size: 26.sp),
            ),
            SizedBox(height: 2.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w800,
                color: _kInk,
                letterSpacing: -0.5,
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5.sp,
                color: _kMuted,
                height: 1.5,
              ),
            ),
            SizedBox(height: 2.8.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                onPressed: onTap,
                style: ElevatedButton.styleFrom(
                  // A rest day's button is a quiet one: it leads somewhere
                  // useful but nothing here needs doing, and a full-width
                  // orange call to action would say otherwise.
                  backgroundColor: state == TodayWorkoutState.restDay
                      ? Colors.white
                      : kBrandOrange,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
                child: Text(
                  cta,
                  style: TextStyle(
                    color: state == TodayWorkoutState.restDay
                        ? _kInk
                        : Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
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
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5.w),
        child: Container(
          height: 24.h,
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
                                    : '${exercises.first.name}'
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
                        Container(
                          width: 13.w,
                          height: 13.w,
                          decoration: const BoxDecoration(
                            color: kBrandOrange,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 24.sp,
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

    // Taller than the metrics strip above it: these cards carry a photograph,
    // and 13.h of image over a 8.h text block reads as a thumbnail stuck to a
    // label. 17.h of image gives the food room to actually be food.
    return SizedBox(
      height: 25.h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.zero,
        itemCount: meals.length,
        separatorBuilder: (_, _) => SizedBox(width: 3.w),
        itemBuilder: (context, i) {
          final meal = meals[i];
          return Pressable(
            onTap: () =>
                ref.read(bottomNavIndexProvider.notifier).setIndex(3),
            child: Container(
              width: 56.w,
              decoration: BoxDecoration(
                color: _kFill,
                borderRadius: BorderRadius.circular(5.w),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  // ── Photo ──────────────────────────────────────────────────
                  Positioned.fill(
                    bottom: 8.h,
                    child: _MealVisual(meal: meal),
                  ),

                  // ── Macro chips ────────────────────────────────────────────
                  PositionedDirectional(
                    top: 2.6.w,
                    start: 2.6.w,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _macroChip('${meal.protein}g', L.t('Protein', 'بروتين')),
                        SizedBox(height: 1.2.w),
                        _macroChip('${meal.fat}g', L.t('Fat', 'دهون')),
                      ],
                    ),
                  ),

                  // ── Name + calories ────────────────────────────────────────
                  PositionedDirectional(
                    bottom: 0,
                    start: 0,
                    end: 0,
                    child: Container(
                      color: _kFill,
                      padding: EdgeInsets.fromLTRB(3.4.w, 1.2.h, 3.4.w, 1.6.h),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  meal.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    fontWeight: FontWeight.w900,
                                    color: _kInk,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                SizedBox(height: 0.3.h),
                                Text(
                                  // The time is only ever present on
                                  // coach-written plans; self-selected
                                  // templates have no per-meal schedule, so
                                  // the separator has to go too.
                                  meal.time.isEmpty
                                      ? '${meal.kcal} $kcalUnit'
                                      : '${meal.kcal} $kcalUnit  ·  ${meal.time}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w700,
                                    color: _kMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Container(
                            width: 10.w,
                            height: 10.w,
                            decoration: BoxDecoration(
                              color: kBrandOrange,
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                            child: Icon(
                              // Mirrors itself in Arabic — no manual swap.
                              Icons.arrow_forward_rounded,
                              size: 16.sp,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _macroChip(String value, String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text.rich(
        TextSpan(
          text: value,
          style: TextStyle(
            fontSize: 11.5.sp,
            fontWeight: FontWeight.w900,
            color: _kInk,
          ),
          children: [
            TextSpan(
              text: ' $label',
              style: TextStyle(
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w700,
                color: _kMuted,
              ),
            ),
          ],
        ),
      ),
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
    return Container(
      decoration: BoxDecoration(
        color: _kDark,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Stack(
        children: [
          // Warm glow bleeding in from the top corner, echoing the workout
          // card's rim light so the two dark blocks read as one family.
          PositionedDirectional(
            top: -6.h,
            end: -6.w,
            child: IgnorePointer(
              child: Container(
                width: 40.w,
                height: 40.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      kBrandOrange.withValues(alpha: 0.30),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Column(
            children: [
              _coachRow(
                iconOverride: const AppIcon(
                  AppIcons.aiChat,
                  color: Colors.white,
                ),
                iconBg: kBrandOrange,
                title: aiTitle,
                subtitle: aiSubtitle,
                subtitleColor: Colors.white.withValues(alpha: 0.60),
                onTap: onAiTap,
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w),
                child: Container(
                  height: 0.5,
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
              _coachRow(
                // The person, not the plan: this row opens a chat with the
                // assigned human coach. coach-plan.png (a clipboard) belongs on
                // the nutrition screen, where it represents the plan he wrote.
                iconOverride: const AppIcon(
                  AppIcons.humanCoach,
                  tintable: false,
                ),
                iconBg: Colors.white.withValues(alpha: 0.10),
                title: humanTitle,
                subtitle: humanSubtitle,
                subtitleColor: isCoachOnline
                    ? const Color(0xFF34C759)
                    : Colors.white.withValues(alpha: 0.60),
                showOnlineDot: isCoachOnline,
                onTap: onHumanTap,
              ),
            ],
          ),
        ],
      ),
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
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.all(4.w),
        child: Row(
          children: [
            Container(
              width: 12.5.w,
              height: 12.5.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              alignment: Alignment.center,
              child: iconOverride,
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  Row(
                    children: [
                      if (showOnlineDot) ...[
                        Container(
                          width: 2.w,
                          height: 2.w,
                          decoration: const BoxDecoration(
                            color: Color(0xFF34C759),
                            shape: BoxShape.circle,
                          ),
                        ),
                        SizedBox(width: 1.5.w),
                      ],
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w600,
                            color: subtitleColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            Container(
              width: 9.w,
              height: 9.w,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.chat_bubble_outline_rounded,
                size: 15.sp,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormCheckerCard(BuildContext context) {
    return Pressable(
      onTap: () => pushIfPro(context, ref, ProFeature.formCheck,
          () => const AICoachLiveScreen()),
      child: Container(
        padding: EdgeInsets.all(4.4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          border: Border.all(color: const Color(0xFFE9EBEE)),
        ),
        child: Row(
          children: [
            Container(
              width: 13.w,
              height: 13.w,
              decoration: BoxDecoration(
                color: kBrandOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Icon(
                Icons.photo_camera_outlined,
                color: kBrandOrange,
                size: 22.sp,
              ),
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Form Checker', 'فاحص الأداء'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0D0D0F),
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    L.t(
                      'Analyze your form with the camera and get instant feedback',
                      'حلّل حركتك بالكاميرا واحصل على تقييم فوري',
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: const Color(0xFF8A8A90),
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.5.w),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 2.8.w, vertical: 0.6.h),
              decoration: BoxDecoration(
                color: kBrandOrange,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Text(
                'Pro',
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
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
      child: _buildNavBarContent(context, ref, currentIndex),
    );
  }

  Widget _buildNavBarContent(
    BuildContext context,
    WidgetRef ref,
    int currentIndex,
  ) {
    // Structure is untouched: still a blurred bar pinned to the bottom of the
    // Stack, still five destinations wired to the same indices. What changed is
    // that it now floats as a rounded pill instead of spanning edge to edge,
    // and index 2 (Hub) is drawn as the reference's raised centre button.
    return Padding(
      padding: EdgeInsets.only(
        left: 4.w,
        right: 4.w,
        // Use the FULL Android system-nav-bar inset (was * 0.5), so the nav
        // icons sit fully ABOVE the back/home/recents buttons instead of being
        // clipped behind them.
        bottom:
            1.4.h +
            (Theme.of(context).platform == TargetPlatform.android
                ? MediaQuery.of(context).padding.bottom * 0.7
                : 1.2.h),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.h),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: _kLine),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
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
                // Same icon, same index, same provider write — only the shape
                // is different.
                _buildNavItem(
                  Icons.grid_view_outlined,
                  Icons.grid_view_rounded,
                  L.t('Hub', 'المركز'),
                  2,
                  currentIndex,
                  ref,
                  isCentre: true,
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
    );
  }

  Widget _buildNavItem(
    IconData inactiveIcon,
    IconData activeIcon,
    String label,
    int index,
    int currentIndex,
    WidgetRef ref, {
    bool isCentre = false,
  }) {
    final isSelected = index == currentIndex;

    if (isCentre) {
      return Pressable(
        onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(index),
        child: Container(
          width: 13.w,
          height: 13.w,
          decoration: BoxDecoration(
            color: kBrandOrange,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: kBrandOrange.withValues(alpha: 0.45),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Icon(
            isSelected ? activeIcon : inactiveIcon,
            size: 22.sp,
            color: Colors.white,
          ),
        ),
      );
    }

    final color = isSelected ? kBrandOrange : _kMuted;
    return Pressable(
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(index),
      child: SizedBox(
        // 18.w, not 16.w. The label grew, and 'الرئيسية' is the longest of the
        // four — at the old width it would have been the one to lose its tail
        // to the ellipsis, which is the tab most people look for.
        width: 18.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSelected ? activeIcon : inactiveIcon,
              size: 21.sp,
              color: color,
            ),
            SizedBox(height: 0.4.h),
            // FittedBox rather than a bare ellipsis: on a narrow phone a long
            // label shrinks a little instead of being cut, so the tab still
            // reads as a whole word. Nothing shrinks at all on a normal
            // screen — this only engages when the text would not otherwise
            // fit.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Tiny sparkline for the weight card — a fixed wave with an end dot, flipped
// vertically when the latest weight delta points down. Still a decorative
// shape, not a plot: BodyMetrics keeps only the current and previous weights,
// so there is no series to draw. It says "down since last time", nothing more.
/// The weight trend, drawn from the player's ACTUAL readings.
///
/// Replaces _SparklinePainter, which held a hard-coded seven-point zigzag and
/// flipped it upside down when the last change was negative. Two players with
/// completely different histories got the same picture, and a player whose
/// weight had moved once got a full trend line out of a single data point.
///
/// Values arrive oldest-first. The Y scale is the window's own min..max, not
/// zero-based: body weight varies by a couple of kilos against a value near
/// 80, so a zero-based axis would render every history as a flat line.
class _WeightLinePainter extends CustomPainter {
  _WeightLinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;

    final lo = values.reduce((a, b) => a < b ? a : b);
    final hi = values.reduce((a, b) => a > b ? a : b);
    // A perfectly flat history has hi == lo; dividing by that range is a
    // divide-by-zero, so it's drawn as a centred straight line instead.
    final range = hi - lo;

    // Inset top and bottom so the peak and trough aren't clipped by the
    // card's own edges.
    const pad = 4.0;
    final h = size.height - pad * 2;
    double yFor(double v) =>
        range == 0 ? pad + h / 2 : pad + h * (1 - (v - lo) / range);

    final dx = size.width / (values.length - 1);
    final path = Path()..moveTo(0, yFor(values.first));
    for (var i = 1; i < values.length; i++) {
      path.lineTo(dx * i, yFor(values[i]));
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // A dot on the latest reading, so "where am I now" is unambiguous.
    canvas.drawCircle(
      Offset(size.width - 3, yFor(values.last)),
      2.6,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _WeightLinePainter old) =>
      old.color != color || !listEquals(old.values, values);
}

/// Seven-bar mini chart for the metric cards.
///
/// Bars are scaled against the largest value in the window, so a light week and
/// a heavy week both fill the card — the shape shows the *pattern* of days, and
/// the exact totals are printed underneath it. Days with no entry render as a
/// dim stub rather than nothing, so the week always reads as seven slots.
class _MetricBars extends StatelessWidget {
  const _MetricBars({
    required this.values,
    required this.color,
    required this.dimColor,
  });

  final List<int> values;
  final Color color;
  final Color dimColor;

  /// How many columns to draw, regardless of how many values arrived.
  ///
  /// REQUIRED for the shape to hold. Each bar is an Expanded, so with two
  /// values each one took half the card — and a wide, short rectangle with a
  /// 99 corner radius is a circle. That is exactly what the two big blobs
  /// were: not a rendering glitch, a pill so wide it closed into an ellipse.
  ///
  /// Short series are left-padded with empty slots, so a player with two
  /// logged days sees two bars at the right-hand end of a week rather than
  /// two shapes filling the card.
  ///
  /// Seven, fixed: both cards that use this show a week, and a parameter no
  /// caller ever supplies is just a knob to be misread later.
  static const int slots = 7;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();

    // Keep the last `slots` values, then pad the front with -1 markers for
    // "no column here" — distinct from 0, which means "a logged day of zero".
    final tail = values.length > slots
        ? values.sublist(values.length - slots)
        : values;
    final cells = <int>[
      for (var i = 0; i < slots - tail.length; i++) -1,
      ...tail,
    ];

    final maxValue = tail.isEmpty ? 0 : tail.reduce((a, b) => a > b ? a : b);

    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = 1.2.w;
        final barWidth =
            (constraints.maxWidth - gap * (cells.length - 1)) / cells.length;
        // Half the bar's width is the widest a radius can be before the
        // rectangle becomes a capsule — and beyond that, a circle.
        final radius = barWidth / 2;

        return Padding(
          padding: EdgeInsets.symmetric(vertical: 1.h),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < cells.length; i++) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(
                  child: cells[i] < 0
                      // An empty slot: nothing drawn, but the column still
                      // holds its width so the bars stay the right size.
                      ? const SizedBox.shrink()
                      : FractionallySizedBox(
                          alignment: Alignment.bottomCenter,
                          // Never fully zero: a 0-height bar is invisible and
                          // the week silently loses a column.
                          heightFactor: maxValue <= 0
                              ? 0.12
                              : (cells[i] / maxValue).clamp(0.12, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: cells[i] > 0 ? color : dimColor,
                              borderRadius: BorderRadius.circular(radius),
                            ),
                          ),
                        ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Filled line chart for the Activities card.
///
/// Plots the real per-day series from kcalSeriesProvider. The baseline is zero
/// rather than the minimum value, so a flat week looks flat instead of being
/// stretched into dramatic peaks by auto-scaling.
/// The Activities card, with its own range selector.
///
/// Extracted from the dashboard State for one reason: `_range` lived there,
/// so `setState(() => _range = ...)` rebuilt _PlayerDashboardScreenState —
/// which rebuilds every visited tab's widget tree and every Consumer inside
/// the home tab. Tapping "1m" on one small chart redrew the whole page.
///
/// The state is view-only and nothing outside this card reads it, so it stays
/// off the provider graph; it just needed to live at the same level as the
/// thing it controls.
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
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: _kFill,
        borderRadius: BorderRadius.circular(5.w),
      ),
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
                      color: kBrandOrange.withValues(alpha: 0.12),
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
                          color: kBrandOrange,
                        ),
                        SizedBox(width: 1.w),
                        Text(
                          rangeDelta.label(asPercent: true),
                          style: TextStyle(
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.w900,
                            color: kBrandOrange,
                          ),
                        ),
                        SizedBox(width: 1.2.w),
                        Text(
                          L.t('vs previous', 'عن السابقة'),
                          style: TextStyle(
                            fontSize: 10.5.sp,
                            fontWeight: FontWeight.w700,
                            color: kBrandOrange.withValues(alpha: 0.75),
                          ),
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
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w800,
                      color: _kMuted,
                    ),
                  ),
              ],
            ),
            SizedBox(height: 1.6.h),
          ],

          // Range tabs.
          //
          // Forced LTR: the labels are a left-to-right time axis (1d → All) in
          // Latin script, and under the app's RTL Directionality the row came
          // out reversed — "All" first, "1d" last — which reads as a different
          // control. The strip is pinned; the Arabic text around it is not.
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                for (final entry in labels.entries)
                  Expanded(
                    child: Pressable(
                      onTap: () => setState(() => _range = entry.key),
                      child: Container(
                        margin: EdgeInsets.symmetric(horizontal: 0.6.w),
                        padding: EdgeInsets.symmetric(vertical: 1.1.h),
                        decoration: BoxDecoration(
                          color: _range == entry.key
                              ? _kInk
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(3.2.w),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          entry.value,
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w800,
                            color: _range == entry.key ? Colors.white : _kMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(height: 2.h),

          SizedBox(
            height: 13.h,
            width: double.infinity,
            child: series.isEmpty
                ? Center(
                    child: Text(
                      L.t('No meals logged yet', 'لم تُسجَّل وجبات بعد'),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w600,
                        color: _kMuted,
                      ),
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
          SizedBox(height: 1.6.h),

          Text.rich(
            TextSpan(
              text: NumberFormat('#,##0').format(series.total),
              style: TextStyle(
                fontSize: 22.sp,
                fontWeight: FontWeight.w900,
                letterSpacing: -0.6,
                color: _kInk,
              ),
              children: [
                TextSpan(
                  text: ' $kcalUnit',
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: _kMuted,
                  ),
                ),
              ],
            ),
          ),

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

/// The diagonal light streaks across the dashboard header.
///
/// Painted rather than shipped as an image: it is three translucent white
/// parallelograms, which costs nothing next to decoding a PNG on every build,
/// and it stays crisp at any panel height.
class _HeaderSheenPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    // Fractions of the width, so the streaks keep their spacing on any device.
    const bands = <({double start, double width, double alpha})>[
      (start: 0.42, width: 0.16, alpha: 0.055),
      (start: 0.62, width: 0.07, alpha: 0.085),
      (start: 0.74, width: 0.20, alpha: 0.035),
    ];

    // Horizontal offset between a band's top and bottom edge — the shear that
    // turns a vertical strip into a diagonal one.
    final skew = size.height * 0.9;

    for (final band in bands) {
      final x = size.width * band.start;
      final w = size.width * band.width;
      final path = Path()
        ..moveTo(x, 0)
        ..lineTo(x + w, 0)
        ..lineTo(x + w - skew, size.height)
        ..lineTo(x - skew, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = Colors.white.withValues(alpha: band.alpha),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeaderSheenPainter oldDelegate) => false;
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
