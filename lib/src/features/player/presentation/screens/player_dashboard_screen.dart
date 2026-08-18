import 'dart:convert';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/fade_indexed_stack.dart';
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
import '../../../../features/nutrition/presentation/screens/nutrition_flow_coordinator.dart';
import '../../../../features/profile/presentation/screens/profile_screen.dart';
import '../../../../features/profile/providers/body_metrics_provider.dart';
import '../../../../features/smart_workout/models/routine_model.dart';
import '../../../../features/smart_workout/presentation/screens/ai_coach_flow_coordinator.dart';
import '../../../../features/smart_workout/providers/coach_plan_provider.dart';
import '../../../../features/smart_workout/providers/routines_provider.dart';
import '../../../../features/smart_workout/providers/split_setup_provider.dart';
import '../../../../features/smart_workout/providers/workout_history_provider.dart';
import '../../../../features/user/models/user_model.dart';
import '../../../../features/wearables/presentation/screens/connect_device_screen.dart';

class BottomNavIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setIndex(int index) => state = index;
}

final bottomNavIndexProvider = NotifierProvider<BottomNavIndexNotifier, int>(
  BottomNavIndexNotifier.new,
);

final nutritionTodayProvider = Provider<Map<String, int>>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final historyStr = prefs.getString('nutrition_history');
  if (historyStr == null) return {'cKcal': 0, 'tKcal': 0};

  final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
  try {
    final List<dynamic> historyJson = jsonDecode(historyStr) as List<dynamic>;
    for (final entry in historyJson) {
      if (entry is Map && entry['date'] == todayStr) {
        // Values may be stored as int or double — accept both (BUG-1 fix).
        return {
          'cKcal': ((entry['consumedKcal'] ?? entry['totalKcal'] ?? 0) as num)
              .round(),
          'tKcal': ((entry['targetKcal'] ?? 0) as num).round(),
        };
      }
    }
  } catch (_) {}
  return {'cKcal': 0, 'tKcal': 0};
});

// Sum of consumed kcal over the last 7 days (today included) — read from the
// same `nutrition_history` prefs blob nutritionTodayProvider uses.
final weeklyKcalTotalProvider = Provider<int>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final historyStr = prefs.getString('nutrition_history');
  if (historyStr == null) return 0;

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  var total = 0;
  try {
    final List<dynamic> historyJson = jsonDecode(historyStr) as List<dynamic>;
    for (final entry in historyJson) {
      if (entry is! Map) continue;
      final dateStr = entry['date'];
      if (dateStr is! String) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;
      final diff = today
          .difference(DateTime(date.year, date.month, date.day))
          .inDays;
      if (diff < 0 || diff > 6) continue;
      total += ((entry['consumedKcal'] ?? entry['totalKcal'] ?? 0) as num)
          .round();
    }
  } catch (_) {}
  return total;
});

final todaysRoutineProvider = Provider<RoutineModel?>((ref) {
  final planPrefs = ref.watch(planSourceProvider).asData?.value;
  final now = DateTime.now();

  // ── COACH PLAN ────────────────────────────────────────────────────────────
  // A player following the coach's plan sees ONLY the coach's workout for the
  // real weekday. We deliberately do NOT look at the player's own split_setup /
  // generated plan here, so the two plans can never blend — e.g. the coach
  // routine getting mapped onto the self-plan's day/rest schedule. Full switch:
  // coach source → coach data only.
  if (planPrefs?.isCoach == true) {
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

  Widget _getTab(
    int index, {
    required String? firstName,
    required String initials,
    required BodyMetrics metrics,
    required Map<String, int> nutrition,
    required List<CompletedSession> workoutHistory,
    required RoutineModel? todaysRoutine,
    required UserModel? userModel,
    required UserModel? coach,
  }) {
    return switch (index) {
      0 => _buildDashboardView(
        context: context,
        firstName: firstName,
        initials: initials,
        ref: ref,
        metrics: metrics,
        nutrition: nutrition,
        workoutHistory: workoutHistory,
        todaysRoutine: todaysRoutine,
        userModel: userModel,
        coach: coach,
      ),
      1 => const AiCoachFlowCoordinator(),
      2 => const HubScreen(),
      3 => const NutritionFlowCoordinator(),
      4 => const CommunityScreen(),
      _ => Center(child: Text('tab_not_found'.tr(context))),
    };
  }

  @override
  Widget build(BuildContext context) {
    final firstName = ref.watch(currentUserFirstNameProvider);
    final initials = ref.watch(currentUserInitialsProvider);
    final metrics = ref.watch(bodyMetricsProvider).value ?? BodyMetrics();
    final nutrition = ref.watch(nutritionTodayProvider);
    final workoutHistory = ref.watch(workoutHistoryProvider);
    final todaysRoutine = ref.watch(todaysRoutineProvider);
    final userModel = ref.watch(currentUserModelProvider).asData?.value;
    final coach = ref.watch(assignedCoachProvider).asData?.value;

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
      backgroundColor: const Color(0xFFF5F5F7),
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
              return _getTab(
                i,
                firstName: firstName,
                initials: initials,
                metrics: metrics,
                nutrition: nutrition,
                workoutHistory: workoutHistory,
                todaysRoutine: todaysRoutine,
                userModel: userModel,
                coach: coach,
              );
            }),
          ),
          _buildBottomNav(context, ref),
        ],
      ),
    );
  }

  Widget _buildDashboardView({
    required BuildContext context,
    String? firstName,
    String initials = '?',
    required WidgetRef ref,
    required BodyMetrics metrics,
    required Map<String, int> nutrition,
    required List<CompletedSession> workoutHistory,
    RoutineModel? todaysRoutine,
    UserModel? userModel,
    UserModel? coach,
  }) {
    // Subscription Logic
    final now = DateTime.now();
    final subEnd = userModel?.subscriptionEnd;
    final owes = userModel?.amountRemaining ?? 0.0;

    int? daysLeft;
    if (subEnd != null) {
      // difference().inDays truncates toward zero, so a sub that expired a few
      // hours ago reported "0 days left" while the expired overlay was already
      // showing (BUG-5 fix): anything before now counts as expired.
      daysLeft = subEnd.isBefore(now) ? -1 : subEnd.difference(now).inDays;
    }
    return SafeArea(
      bottom: false,
      child: SingleChildScrollView(
        padding: EdgeInsetsDirectional.only(
          start: 4.4.w,
          end: 4.4.w,
          bottom: 13.3.h,
          top: 2.2.h,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTopBar(
              context: context,
              ref: ref,
              metrics: metrics,
              firstName: firstName,
              initials: initials,
            ),
            SizedBox(height: 2.h),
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
            SizedBox(height: 1.3.h),
            // Subscription details were moved to the Profile screen (a dedicated
            // "Subscription Details" section with larger, clearer text).
            _buildStreakCard(context, ref, workoutHistory),
            SizedBox(height: 2.2.h),
            _buildSectionHeader(
              title: 'todays_stats'.tr(context),
              linkText: 'details'.tr(context),
              // Was a no-op (onTap: () {}) — dead link. No dedicated stats
              // screen exists yet; Profile is the closest existing place
              // that surfaces the player's own metrics/history.
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              ),
            ),
            SizedBox(height: 1.7.h),
            _buildTodayStatsCard(context, ref, metrics, nutrition),
            SizedBox(height: 3.3.h),
            _buildSectionHeader(
              title: 'todays_workout'.tr(context),
              linkText: 'full_plan'.tr(context),
              onTap: () =>
                  ref.read(bottomNavIndexProvider.notifier).setIndex(1),
            ),
            SizedBox(height: 1.7.h),
            _buildTodayWorkoutCard(context, todaysRoutine, ref),
            SizedBox(height: 3.3.h),
            _buildFormCheckerCard(context),
            SizedBox(height: 3.3.h),
            Text(
              L.t('Your Coaches', 'مدرباك'),
              style: TextStyle(
                fontSize: 19.1.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0D0D0F),
              ),
            ),
            SizedBox(height: 1.7.h),
            Builder(
              builder: (context) {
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

                // IntrinsicHeight bounds the stretch — a bare stretch Row
                // inside this unbounded scroll column blows up layout with
                // infinite height (blank screen).
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _buildCoachTile(
                          icon: Icons.smart_toy_outlined,
                          iconColor: const Color(0xFF9B7BF0),
                          iconBg: const Color(0xFFEFEAFE),
                          // Flat glyph — tinted to the tile's purple accent.
                          iconOverride: const AppIcon(
                            AppIcons.aiChat,
                            size: 28,
                            color: Color(0xFF9B7BF0),
                          ),
                          title: L.t('Smart Coach', 'المدرب الذكي'),
                          subtitle: L.t(
                            'AI chat that knows your context',
                            'شات AI يعرف سياقك',
                          ),
                          subtitleColor: const Color(0xFF8A8A90),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AiCoachChatScreen(),
                              ),
                            );
                          },
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Expanded(
                        child: _buildCoachTile(
                          icon: Icons.person_outline_rounded,
                          iconColor: const Color(0xFF55565B),
                          iconBg: const Color(0xFFECEEF1),
                          // The person, not the plan: this tile opens a chat
                          // with the assigned human coach. coach-plan.png (a
                          // clipboard) belongs on the nutrition screen, where
                          // it represents the plan he wrote.
                          iconOverride: const AppIcon(
                            AppIcons.humanCoach,
                            size: 28,
                            tintable: false,
                          ),
                          title: liveName ?? 'dash_assigned_coach'.tr(context),
                          subtitle: coach != null && isCoachOnline
                              ? L.t('Online now', 'متصل الآن')
                              : 'dash_human_coach_preview'.tr(context),
                          subtitleColor: coach != null && isCoachOnline
                              ? const Color(0xFF34C759)
                              : const Color(0xFF8A8A90),
                          showOnlineDot: coach != null && isCoachOnline,
                          onTap: () {
                            final coachUid = userModel?.assignedCoachUid
                                ?.trim();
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
                                  content: Text(
                                    'no_coach_assigned_yet'.tr(context),
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            // The banner now lives permanently above the bottom nav bar
            // (see _buildBottomNav), so it isn't repeated inline here.
            SizedBox(height: 3.3.h),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar({
    required BuildContext context,
    required WidgetRef ref,
    required BodyMetrics metrics,
    String? firstName,
    String initials = '?',
  }) {
    // L.t (inline strings) instead of new .tr keys — immune to the
    // static-translation-map cache that only refreshes on full restart.
    final greeting = firstName != null
        ? '${L.t('Hello, ', 'مرحباً، ')}$firstName'
        : L.t('Hello', 'مرحباً');
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final todayStr = DateFormat(
      isAr ? 'EEEE، d MMMM' : 'EEEE, MMMM d',
      Localizations.localeOf(context).languageCode,
    ).format(DateTime.now());
    final hasMissingProfileData = !metrics.hasRequiredProfileData;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              );
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    greeting,
                    style: TextStyle(
                      fontSize: 20.5.sp,
                      fontWeight: FontWeight.w900,
                      color: const Color(0xFF0D0D0F),
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  todayStr,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF8A8A90),
                  ),
                ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            // Admin dashboard shortcut — only visible to coaches / admins
            Builder(
              builder: (context) {
                final role =
                    ref.watch(currentUserModelProvider).asData?.value?.role ??
                    '';
                // isPrivileged (not used here) also includes 'coach' — but
                // this button pushes /admin, and AdminDashboardScreen only
                // allows admin/owner/gym_admin, kicking anyone else straight
                // back to /dashboard. Use the stricter isAdminLevel so a
                // coach never sees a shortcut that immediately bounces them.
                final canOpenAdmin = AppRole.isAdminLevel(role);
                if (!canOpenAdmin) return const SizedBox.shrink();
                return Padding(
                  // Directional so it mirrors correctly in Arabic (RTL):
                  // end == right in LTR, left in RTL.
                  padding: EdgeInsetsDirectional.only(end: 2.2.w),
                  child: GestureDetector(
                    onTap: () => context.push('/admin'),
                    child: Container(
                      width: 12.2.w,
                      height: 12.2.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(3.8.w),
                        border: Border.all(color: const Color(0xFFE9EBEE)),
                      ),
                      child: Icon(
                        Icons.admin_panel_settings_rounded,
                        color: const Color(0xFF1C1C1E),
                        size: 20.sp,
                      ),
                    ),
                  ),
                );
              },
            ),
            GestureDetector(
              onTap: () {
                _showNotificationsModal(context, ref);
              },
              child: Container(
                width: 12.2.w,
                height: 12.2.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3.8.w),
                  border: Border.all(color: const Color(0xFFE9EBEE)),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      Icons.notifications_none_rounded,
                      color: const Color(0xFF1C1C1E),
                      size: 24.5.sp,
                    ),
                    Consumer(
                      builder: (context, ref, child) {
                        final unreadCount = ref.watch(
                          unreadNotificationsCountProvider,
                        );
                        if (unreadCount == 0 && !hasMissingProfileData) {
                          return const SizedBox.shrink();
                        }
                        return PositionedDirectional(
                          top: 2.7.w,
                          end: 3.1.w,
                          child: Container(
                            width: 2.5.w,
                            height: 2.5.w,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF3B30),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: 2.2.w),
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                );
              },
              child: Container(
                width: 12.2.w,
                height: 12.2.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3.8.w),
                  border: Border.all(color: const Color(0xFFE9EBEE)),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.person_outline_rounded,
                  color: const Color(0xFFFA4D5E),
                  size: 21.sp,
                ),
              ),
            ),
          ],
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

  // Counts consecutive active days ending today: a day counts if a workout
  // was completed that day; a scheduled rest day is skipped over (doesn't
  // break the streak, doesn't add to it); anything else (a missed training
  // day) ends the streak. Today itself never breaks the streak on its own —
  // the day isn't over yet.
  int _computeWorkoutStreak(
    List<CompletedSession> history,
    List<WorkoutDay> generatedPlan,
    DateTime? planStartDate,
  ) {
    bool completedOn(DateTime day) {
      for (final session in history) {
        if (session.timestampIso == null) continue;
        final sDate = DateTime.tryParse(session.timestampIso!);
        if (sDate != null &&
            sDate.year == day.year &&
            sDate.month == day.month &&
            sDate.day == day.day) {
          return true;
        }
      }
      return false;
    }

    bool isRestDay(DateTime day) {
      if (planStartDate == null || generatedPlan.isEmpty) return false;
      final planStartDay = DateTime(
        planStartDate.year,
        planStartDate.month,
        planStartDate.day,
      );
      if (day.isBefore(planStartDay)) return false;
      final diffDays = day.difference(planStartDay).inDays;
      final index = diffDays % 7;
      final planDay = index < generatedPlan.length
          ? generatedPlan[index]
          : null;
      return planDay?.isRest ?? false;
    }

    final today = DateTime.now();
    var cursor = DateTime(today.year, today.month, today.day);
    var streak = 0;

    // Cap the lookback — an account with no workouts/no plan should stop
    // quickly rather than loop for a year.
    for (var i = 0; i < 365; i++) {
      if (completedOn(cursor)) {
        streak++;
      } else if (isRestDay(cursor)) {
        // Rest day — doesn't break the streak, doesn't count towards it.
      } else if (i == 0) {
        // Today, not completed yet — the day isn't over, don't break yet.
      } else {
        break;
      }
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return streak;
  }

  // Active-days strip (approved reference): header row = title + "<streak>
  // يوم" in accent, then one row of 7 day cells — short day name over a
  // number circle. Circle colors: today → accent fill (same as reference),
  // played → green, missed training day → red, rest day → thin grey outline,
  // future/no-state → plain number. Monday-start week to match the
  // reference dates. Same streak / history / plan logic as before.
  Widget _buildStreakCard(
    BuildContext context,
    WidgetRef ref,
    List<CompletedSession> history,
  ) {
    final generatedPlan = ref.watch(generatedPlanProvider);
    final setupData = ref.watch(splitSetupDataProvider).value;
    final planStartDate = setupData?.planStartDate;

    // A day counts if a workout was completed; a scheduled rest day doesn't
    // break the streak; a missed training day does.
    final streak = _computeWorkoutStreak(history, generatedPlan, planStartDate);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.5.w),
        border: Border.all(color: const Color(0xFFE9EBEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'active_days'.tr(context),
                style: TextStyle(
                  fontSize: 17.5.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0D0D0F),
                ),
              ),
              Text(
                '$streak ${'day_unit'.tr(context)}',
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFFFA4D5E),
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(7, (i) {
              final now = DateTime.now();
              // Saturday-start week (Sat → Fri).
              final startOfWeek = now.subtract(
                Duration(days: (now.weekday + 1) % 7),
              );
              final d = startOfWeek.add(Duration(days: i));

              final isToday =
                  d.year == now.year &&
                  d.month == now.month &&
                  d.day == now.day;

              bool isDone = false;
              for (final session in history) {
                if (session.timestampIso != null) {
                  // tryParse — one corrupt timestamp must not crash the build.
                  final sDate = DateTime.tryParse(session.timestampIso!);
                  if (sDate != null &&
                      sDate.year == d.year &&
                      sDate.month == d.month &&
                      sDate.day == d.day) {
                    isDone = true;
                    break;
                  }
                }
              }

              final todayDay = DateTime(now.year, now.month, now.day);
              final dDay = DateTime(d.year, d.month, d.day);
              final isFuture = dDay.isAfter(todayDay);

              return _buildStreakDay(
                context,
                d,
                isDone: isDone,
                isToday: isToday,
                isFuture: isFuture,
              );
            }),
          ),
        ],
      ),
    );
  }

  static const _arDayShort = ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'];

  Widget _buildStreakDay(
    BuildContext context,
    DateTime d, {
    required bool isDone,
    required bool isToday,
    required bool isFuture,
  }) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final label = isAr ? _arDayShort[d.weekday - 1] : DateFormat('E').format(d);

    // Simple rule: today → accent, played → green, any other past day →
    // dark red (clearly darker than today's accent), future → dim number.
    Color fill = Colors.transparent;
    Color numColor;
    if (isToday) {
      fill = const Color(0xFFFA4D5E);
      numColor = Colors.white;
    } else if (isDone) {
      fill = const Color(0xFF34C759);
      numColor = Colors.white;
    } else if (!isFuture) {
      fill = const Color(0xFFB71C1C);
      numColor = Colors.white;
    } else {
      numColor = const Color(0xFFB3B6BC);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w700,
            color: isFuture ? const Color(0xFFB3B6BC) : const Color(0xFF8A8A90),
          ),
        ),
        SizedBox(height: 0.9.h),
        Container(
          width: 9.8.w,
          height: 9.8.w,
          decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Text(
            d.day.toString(),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w800,
              color: numColor,
            ),
          ),
        ),
      ],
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
            fontWeight: FontWeight.w700,
            color: const Color(0xFF1C1C1E),
          ),
        ),
        GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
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
                  color: const Color(0xFFFA4D5E),
                ),
              ),
              SizedBox(width: 1.w),
              // arrow_forward_ios auto-mirrors in RTL → points like the
              // reference (التفاصيل ‹).
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 14.sp,
                color: const Color(0xFFFA4D5E),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Today's stats — unified panel (reference: nexus-stats-alt.html): one row
  // per metric with a rounded-square icon chip, the detail line (bar / spark /
  // hint) under the title, and a stacked end column (status pill over the big
  // value, or the value over a "connect" button). Two summary tiles (week
  // kcal total / overall weight change) sit below the panel. Same data
  // sources and taps as before.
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

    // Latest-entry delta (sparkline caption in the weight row).
    final hasDelta = metrics.weight > 0 && metrics.previousWeight > 0;
    final delta = hasDelta ? metrics.weight - metrics.previousWeight : 0.0;

    // Overall change since the first recorded weight (summary tile).
    final hasChange = metrics.weight > 0 && metrics.initialWeight > 0;
    final change = hasChange ? metrics.weight - metrics.initialWeight : 0.0;
    final changeStr = hasChange
        ? '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)}'
        : '--';

    final weekKcal = ref.watch(weeklyKcalTotalProvider);

    final divider = Container(height: 0.5, color: const Color(0xFFF0F2F5));

    return Column(
      children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 0.4.h),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(6.w),
            border: Border.all(color: const Color(0xFFE9EBEE)),
          ),
          child: Column(
            children: [
              _statRow(
                icon: Icons.local_fire_department_rounded,
                iconColor: const Color(0xFFFA4D5E),
                iconBg: const Color(0xFFFDE9EB),
                title: 'dash_calories_today'.tr(context),
                middle: Container(
                  height: 0.8.h,
                  decoration: BoxDecoration(
                    color: const Color(0xFFECEEF1),
                    borderRadius: BorderRadius.circular(0.4.h),
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: kcalFraction,
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFFA4D5E),
                        borderRadius: BorderRadius.circular(0.4.h),
                      ),
                    ),
                  ),
                ),
                endTop: tKcal <= 0
                    ? _statusChip(
                        'dash_no_plan'.tr(context),
                        const Color(0xFFC47D18),
                        const Color(0xFFFFF4E6),
                      )
                    : _statusChip(
                        cKcal > tKcal
                            ? 'dash_over'.tr(context)
                            : 'dash_on_track'.tr(context),
                        cKcal > tKcal
                            ? const Color(0xFFE53935)
                            : const Color(0xFF1F9D4D),
                        cKcal > tKcal
                            ? const Color(0xFFFDE9EB)
                            : const Color(0xFFE7F8EE),
                      ),
                endBottom: _bigValue(
                  '$cKcal',
                  tKcal > 0 ? '/ $tKcal' : kcalUnit,
                ),
                onTap: () =>
                    ref.read(bottomNavIndexProvider.notifier).setIndex(3),
              ),
              divider,
              _statRow(
                icon: Icons.monitor_weight_rounded,
                iconColor: const Color(0xFF159B8F),
                iconBg: const Color(0xFFE2F6F4),
                title: 'dash_body_weight'.tr(context),
                middle: Row(
                  children: [
                    SizedBox(
                      width: 19.w,
                      height: 2.4.h,
                      child: CustomPaint(
                        painter: _SparklinePainter(upward: delta >= 0),
                      ),
                    ),
                    if (hasDelta && delta.abs() >= 0.05) ...[
                      SizedBox(width: 2.w),
                      Icon(
                        delta >= 0
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        color: const Color(0xFF34C759),
                        size: 16.sp,
                      ),
                      Text(
                        delta.abs().toStringAsFixed(1),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF34C759),
                        ),
                      ),
                    ],
                  ],
                ),
                endTop: metrics.weight > 0
                    ? _statusChip(
                        'dash_updated'.tr(context),
                        const Color(0xFF1F9D4D),
                        const Color(0xFFE7F8EE),
                      )
                    : const SizedBox.shrink(),
                endBottom: _bigValue(weightStr, kgUnit),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                ),
              ),
              divider,
              _statRow(
                icon: Icons.bedtime_rounded,
                iconColor: const Color(0xFF6F4FE0),
                iconBg: const Color(0xFFEFEAFE),
                title: 'dash_sleep_last_night'.tr(context),
                middle: Text(
                  'dash_no_watch_yet'.tr(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: const Color(0xFF8A8A90),
                  ),
                ),
                endTop: _bigValue(
                  '— —',
                  'dash_hour_unit'.tr(context),
                  dim: true,
                ),
                endBottom: _connectButton(context),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ConnectDeviceScreen(),
                  ),
                ),
              ),
              divider,
              _statRow(
                icon: Icons.favorite_rounded,
                iconColor: const Color(0xFF1F9D4D),
                iconBg: const Color(0xFFE7F8EE),
                title: 'dash_avg_hr'.tr(context),
                middle: Text(
                  'dash_no_watch_yet'.tr(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: const Color(0xFF8A8A90),
                  ),
                ),
                endTop: _bigValue('— —', 'bpm', dim: true),
                endBottom: _connectButton(context),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ConnectDeviceScreen(),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 1.6.h),
        Row(
          children: [
            Expanded(
              child: _summaryTile(
                label: 'dash_week_total'.tr(context),
                value: NumberFormat('#,##0').format(weekKcal),
                unit: kcalUnit,
                onTap: () =>
                    ref.read(bottomNavIndexProvider.notifier).setIndex(3),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _summaryTile(
                label: 'dash_weight_change'.tr(context),
                value: changeStr,
                unit: hasChange ? kgUnit : '',
                valueColor: hasChange ? const Color(0xFF159B8F) : null,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _statRow({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    Widget? middle,
    required Widget endTop,
    Widget? endBottom,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.9.h),
        child: Row(
          children: [
            Container(
              width: 11.7.w,
              height: 11.7.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.8.w),
              ),
              child: Icon(icon, color: iconColor, size: 20.sp),
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0D0D0F),
                    ),
                  ),
                  if (middle != null) ...[SizedBox(height: 0.9.h), middle],
                ],
              ),
            ),
            SizedBox(width: 3.w),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                endTop,
                if (endBottom != null) ...[SizedBox(height: 0.9.h), endBottom],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _statusChip(String label, Color color, Color bg) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.45.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(2.2.w),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _bigValue(String value, String unit, {bool dim = false}) {
    return Text.rich(
      TextSpan(
        text: value,
        style: TextStyle(
          fontSize: 19.5.sp,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.5,
          color: dim ? const Color(0xFFB3B6BC) : const Color(0xFF0D0D0F),
        ),
        children: [
          TextSpan(
            text: ' $unit',
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
              color: const Color(0xFF8A8A90),
            ),
          ),
        ],
      ),
    );
  }

  Widget _connectButton(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 0.8.h),
      decoration: BoxDecoration(
        color: const Color(0xFFECEEF1),
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.link_rounded, size: 15.sp, color: const Color(0xFF8A8A90)),
          SizedBox(width: 1.5.w),
          Text(
            'dash_connect'.tr(context),
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0D0D0F),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryTile({
    required String label,
    required String value,
    required String unit,
    Color? valueColor,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.7.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          border: Border.all(color: const Color(0xFFE9EBEE)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF8A8A90),
              ),
            ),
            SizedBox(height: 0.7.h),
            Text.rich(
              TextSpan(
                text: value,
                style: TextStyle(
                  fontSize: 18.5.sp,
                  fontWeight: FontWeight.w900,
                  color: valueColor ?? const Color(0xFF0D0D0F),
                ),
                children: [
                  if (unit.isNotEmpty)
                    TextSpan(
                      text: ' $unit',
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF8A8A90),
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

  Widget _buildTodayWorkoutCard(
    BuildContext context,
    RoutineModel? todaysRoutine,
    WidgetRef ref,
  ) {
    if (todaysRoutine == null) {
      return Container(
        width: double.infinity,
        padding: EdgeInsets.all(4.4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.4.w),
          border: Border.all(color: const Color(0xFFE5E5EA), width: 0.5),
        ),
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: const Color(0xFFFA4D5E).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                color: const Color(0xFFFA4D5E),
                size: 26.sp,
              ),
            ),
            SizedBox(height: 1.5.h),
            Text(
              'no_workout_scheduled'.tr(context),
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF1C1C1E),
                letterSpacing: -0.5,
              ),
            ),
            SizedBox(height: 0.8.h),
            Text(
              'tap_create_smart_workout_plan'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5.sp,
                color: const Color(0xFF8E8E93),
                height: 1.4,
              ),
            ),
            SizedBox(height: 2.5.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                onPressed: () =>
                    ref.read(bottomNavIndexProvider.notifier).setIndex(1),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFA4D5E),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                child: Text(
                  'go_to_workouts'.tr(context),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(1),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(4.4.w),
          border: Border.all(color: const Color(0xFFE5E5EA), width: 0.5),
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.all(3.8.w),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${todaysRoutine.category} - ${todaysRoutine.routineName}',
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1C1C1E),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.2.w,
                      vertical: 0.4.h,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDE9EB),
                      borderRadius: BorderRadius.circular(2.2.w),
                    ),
                    child: Text(
                      '${todaysRoutine.exercises.length} ${'exercises'.tr(context)}',
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFFA4D5E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Only the first exercise is listed; the rest collapse into a
            // "+N more exercises" line (tap still opens the full plan).
            ...todaysRoutine.exercises.take(1).map(
              (e) => _buildWorkoutRow(
                '1',
                e.name,
                '${e.sets} ${'sets'.tr(context).toLowerCase()} × ${e.reps} ${'reps'.tr(context).toLowerCase()} · ${e.weight} kg',
                false, // isDone
                false, // isActive
                isLast: true,
              ),
            ),
            if (todaysRoutine.exercises.length > 1)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 1.5.h),
                child: Text(
                  '+ ${todaysRoutine.exercises.length - 1} ${'more_exercises'.tr(context)}',
                  style: TextStyle(
                    color: const Color(0xFF8E8E93),
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkoutRow(
    String num,
    String name,
    String meta,
    bool isDone,
    bool isActive, {
    bool isLast = false,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.8.w, vertical: 1.7.h),
      decoration: BoxDecoration(
        color: isActive ? const Color(0xFFF8F8FF) : Colors.transparent,
        border: const Border(
          top: BorderSide(color: Color(0xFFF0F0F5), width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 7.2.w,
            height: 7.2.w,
            decoration: BoxDecoration(
              color: isDone
                  ? const Color(0xFFE8FFF0)
                  : (isActive
                        ? const Color(0xFFFDE9EB)
                        : const Color(0xFFF5F5F7)),
              borderRadius: BorderRadius.circular(1.7.w),
            ),
            alignment: Alignment.center,
            child: Text(
              num,
              style: TextStyle(
                fontSize: 14.9.sp,
                fontWeight: FontWeight.w700,
                color: isDone
                    ? const Color(0xFF1A7A30)
                    : (isActive
                          ? const Color(0xFFFA4D5E)
                          : const Color(0xFF3A3A3C)),
              ),
            ),
          ),
          SizedBox(width: 3.3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w600,
                    color: isActive
                        ? const Color(0xFFFA4D5E)
                        : const Color(0xFF1C1C1E),
                  ),
                ),
                SizedBox(height: 0.3.h),
                Text(
                  meta,
                  style: TextStyle(
                    fontSize: 13.8.sp,
                    color: const Color(0xFF8E8E93),
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 6.1.w,
            height: 6.1.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isDone
                    ? const Color(0xFF34C759)
                    : (isActive
                          ? const Color(0xFFFA4D5E)
                          : const Color(0xFFD1D1D6)),
                width: 1.5,
              ),
              color: isDone ? const Color(0xFF34C759) : Colors.transparent,
            ),
            alignment: Alignment.center,
            child: isDone
                ? Icon(Icons.check, color: Colors.white, size: 18.sp)
                : (isActive
                      ? Container(
                          width: 2.7.w,
                          height: 2.7.w,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFA4D5E),
                            shape: BoxShape.circle,
                          ),
                        )
                      : null),
          ),
        ],
      ),
    );
  }

  // Compact square coach tile (approved reference): icon chip on top, bold
  // title, one-line status/subtitle. Same taps and online logic as the old
  // full-width coach cards.
  Widget _buildCoachTile({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    required String subtitle,
    required Color subtitleColor,
    bool showOnlineDot = false,
    Widget? iconOverride,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          border: Border.all(color: const Color(0xFFE9EBEE)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 12.5.w,
              height: 12.5.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: iconOverride ??
                  Icon(icon, color: iconColor, size: 21.sp),
            ),
            SizedBox(height: 1.4.h),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15.5.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF0D0D0F),
              ),
            ),
            SizedBox(height: 0.5.h),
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
                      fontSize: 13.sp,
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
    );
  }

  Widget _buildFormCheckerCard(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AICoachLiveScreen()),
      ),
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
                color: const Color(0xFFFDE9EB),
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Icon(
                Icons.photo_camera_outlined,
                color: const Color(0xFFFA4D5E),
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
                color: const Color(0xFFFA4D5E),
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
    return ClipRRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Container(
            padding: EdgeInsets.only(
              // Use the FULL Android system-nav-bar inset (was * 0.5), so the
              // nav icons sit fully ABOVE the back/home/recents buttons instead
              // of being clipped behind them.
              bottom:
                  2.2.h +
                  (Theme.of(context).platform == TargetPlatform.android
                      ? MediaQuery.of(context).padding.bottom * 0.7
                      : 0),
              top: 1.1.h,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFF5F5F7).withValues(alpha: 0.95),
              border: const Border(
                top: BorderSide(color: Color(0xFFE5E5EA), width: 0.5),
              ),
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
    // Selected tab = accent (matches the reference bar); others grey.
    final color = isSelected
        ? const Color(0xFFFA4D5E)
        : const Color(0xFF8E8E93);
    return GestureDetector(
      onTap: () => ref.read(bottomNavIndexProvider.notifier).setIndex(index),
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 16.w,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSelected ? activeIcon : inactiveIcon,
              size: 21.sp,
              color: color,
            ),
            SizedBox(height: 0.4.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Tiny sparkline for the weight row (reference: nexus-stats-alt.html) — a
// fixed teal wave with an end dot; flipped vertically when the latest weight
// delta points down (there is no full weight-history series to plot yet).
class _SparklinePainter extends CustomPainter {
  final bool upward;

  _SparklinePainter({required this.upward});

  @override
  void paint(Canvas canvas, Size size) {
    const xs = [0.0, 0.167, 0.333, 0.5, 0.667, 0.833, 1.0];
    const upYs = [0.73, 0.59, 0.68, 0.41, 0.5, 0.27, 0.36];
    final ys = upward ? upYs : [for (final y in upYs) 1.0 - y];

    final path = Path()..moveTo(0, ys.first * size.height);
    for (var i = 1; i < xs.length; i++) {
      path.lineTo(xs[i] * size.width, ys[i] * size.height);
    }

    const color = Color(0xFF159B8F);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);

    canvas.drawCircle(
      Offset(size.width - 3, ys.last * size.height),
      2.6,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) => old.upward != upward;
}
