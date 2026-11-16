import 'dart:async';
import 'dart:math' show cos, sin;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/providers/pro_features_provider.dart';
import '../../../../core/services/notification_links.dart' show kDashboardTabs;
import '../../../../core/utils/image_decode.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/utils/subscription_dates.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/fade_indexed_stack.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/pro_lock_sheet.dart';
import '../../../../core/widgets/push_permission_banner.dart';
import '../../../../features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import '../../../../features/ai_tracking/providers/followed_plan_provider.dart';
import '../../../../features/ai_tracking/services/ai_tracking_service.dart';
import '../../../../features/app_tour/app_tour_gate.dart';
import '../../../../features/app_tour/tour_practice.dart';
import '../../../../features/auth/data/auth_repository.dart';
import '../../../../features/coach/presentation/screens/notifications_sheet.dart';
import '../../../../features/coach/providers/notifications_provider.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_chat_screen.dart';
import '../../../../features/coaching/presentation/screens/ai_coach_live_screen.dart';
import '../../../../features/coaching/presentation/screens/human_coach_chat_screen.dart';
import '../../../../features/community/presentation/screens/community_screen.dart';
import '../../../../features/gym/presentation/screens/exercises_screen.dart';
import '../../../../features/hub/presentation/screens/hub_screen.dart';
import '../../../../features/meal_vendors/presentation/widgets/meal_market_entry.dart';
import '../../../../features/nutrition/presentation/screens/ai_food_scanner_screen.dart';
import '../../../../features/nutrition/presentation/screens/nutrition_flow_coordinator.dart';
import '../../../../features/presence/presence.dart';
import '../../../../features/profile/presentation/screens/profile_screen.dart';
import '../../../../features/profile/providers/body_metrics_provider.dart';
import '../../../../features/shop/presentation/screens/nexus_shop_screen.dart';
import '../../../../features/smart_workout/models/routine_model.dart';
import '../../../../features/smart_workout/presentation/screens/ai_coach_flow_coordinator.dart';
import '../../../../features/smart_workout/providers/coach_plan_provider.dart';
import '../../../../features/smart_workout/providers/routines_provider.dart';
import '../../../../features/smart_workout/providers/split_setup_provider.dart';
import '../../../../features/smart_workout/providers/week_pool_provider.dart';
import '../../../../features/smart_workout/services/week_pool_engine.dart';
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
import '../../../journey/journey_widgets.dart';
import '../../../nutrition/data/water_repository.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../smart_workout/presentation/widgets/plan_questionnaire_widgets.dart';
import '../../../spotter/auto_attendance.dart';
import '../../../trial/domain/trial_info.dart';
import '../../../trial/presentation/trial_gate.dart';
import '../../../user/models/user_model.dart';
import '../../providers/dashboard_providers.dart';
import '../../providers/weather_provider.dart';
import 'fitness_score_screen.dart';
import 'steps_detail_screen.dart';
import 'water_detail_screen.dart';

part 'player_dashboard_screen/status_pills.dart';
part 'player_dashboard_screen/steps_bar_card.dart';
part 'player_dashboard_screen/tick_dial_painter.dart';
part 'player_dashboard_screen/today_foods_card.dart';
part 'player_dashboard_screen/week_strip.dart';
part 'player_dashboard_screen/weight_card.dart';
part 'player_dashboard_screen/home_scroll.dart';
part 'player_dashboard_screen/top_bar.dart';
part 'player_dashboard_screen/meals_strip.dart';
part 'player_dashboard_screen/quick_actions.dart';
part 'player_dashboard_screen/bottom_nav_index_notifier.dart';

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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _attendanceSighting();
      _refreshWatch();
    }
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

  @override
  Widget build(BuildContext context) {
    // ONE watch. See _getTab: everything the home tab reads is watched inside
    // the home tab now, so nothing but a tab change can reach this build.
    final tabIndex = ref.watch(bottomNavIndexProvider);
    // Keeps an AI-built plan in step with the player's answers (it rebuilds
    // when they change). A listen, so it never rebuilds this screen.
    ref.listen(aiPlanKeeperProvider, (_, _) {});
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
}
