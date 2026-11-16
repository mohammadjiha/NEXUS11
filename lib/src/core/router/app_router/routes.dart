part of '../app_router.dart';

/// Every screen the app can navigate to, by path.
final List<RouteBase> _appRoutes = [
  GoRoute(
    path: '/splash',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const SplashScreen()),
  ),
  GoRoute(
    path: '/onboarding',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const OnboardingView()),
  ),
  GoRoute(
    path: '/account_suspended',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const AccountSuspendedScreen()),
  ),
  GoRoute(
    path: '/account_frozen',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const AccountFrozenScreen()),
  ),
  GoRoute(
    path: '/gym_inactive',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const GymInactiveScreen()),
  ),
  GoRoute(
    path: '/force_update',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ForceUpdateScreen()),
  ),
  GoRoute(
    path: '/maintenance',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const MaintenanceScreen()),
  ),
  GoRoute(
    path: '/subscription_expired',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const SubscriptionExpiredScreen()),
  ),
  GoRoute(
    path: '/change_password',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ChangePasswordScreen()),
  ),
  GoRoute(
    path: '/onboarding_goal',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const UserGoalOnboardingScreen()),
  ),
  GoRoute(
    path: '/onboarding_gym',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const OnboardingGymScreen()),
  ),
  GoRoute(
    path: '/login',
    pageBuilder: (context, state) => _buildPageWithFastFade(
      state,
      LoginScreen(initialEmail: state.uri.queryParameters['email']),
    ),
  ),
  GoRoute(
    path: '/forgot_phone',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ForgotPhoneScreen()),
  ),
  GoRoute(
    path: '/forgot_email',
    pageBuilder: (context, state) => _buildPageWithFastFade(
      state,
      ForgotEmailScreen(initialEmail: state.uri.queryParameters['email']),
    ),
  ),
  GoRoute(
    path: '/vendor_login',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const VendorPhoneLoginScreen()),
  ),
  GoRoute(
    path: '/device_locked',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const DeviceLockedScreen()),
  ),
  GoRoute(
    path: '/phone_2fa',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const LoginVerificationScreen()),
  ),
  GoRoute(
    path: '/signup',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const SignupScreen()),
  ),
  GoRoute(
    path: '/trial_request',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const TrialRequestScreen()),
  ),
  GoRoute(
    path: '/trial_start',
    builder: (context, state) => const TrialStartScreen(),
  ),
  GoRoute(
    path: '/trial_status',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const TrialStatusScreen()),
  ),
  GoRoute(
    path: '/trial_expired',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const TrialExpiredScreen()),
  ),
  GoRoute(
    path: '/dashboard',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(
          state,
          // ?tab=… and ?post=… come from a tapped notification
          // (notification_links.dart).
          PlayerDashboardScreen(
            linkTab: state.uri.queryParameters['tab'],
            linkPost: state.uri.queryParameters['post'],
          ),
        ),
  ),
  GoRoute(
    path: '/vendor',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const VendorDashboardScreen()),
  ),
  // The player side of the same feature. Pushed (not go'd) from four
  // screens via MealMarketEntry, so it keeps a back button to wherever the
  // player came from instead of replacing their tab.
  GoRoute(
    path: '/meal_market',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const MealMarketScreen()),
  ),
  GoRoute(
    // The route the delivery notification opens. onMealDelivered writes
    // this exact string into the notification document — if one is renamed
    // the other must be, or the push lands on the router's error page.
    path: '/my_meal_orders',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const MyMealOrdersScreen()),
  ),
  GoRoute(
    path: '/coach_dashboard',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const CoachDashboardScreen()),
  ),
  GoRoute(
    path: '/admin',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const AdminDashboardScreen()),
  ),
  GoRoute(
    path: '/super_admin',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(
          state,
          SuperAdminShell(
            linkOpen: state.uri.queryParameters['open'],
            linkId: state.uri.queryParameters['id'],
          ),
        ),
  ),
  GoRoute(
    path: '/coach_player_detail',
    pageBuilder: (context, state) {
      final extra = state.extra;
      if (extra is UserModel) {
        return _buildPageWithFastFade(
          state,
          CoachPlayerDetailScreen(player: extra),
        );
      }
      // From a notification: only the uid travels in a link.
      final uid = state.uri.queryParameters['uid'] ?? '';
      if (extra == null && uid.isNotEmpty) {
        return _buildPageWithFastFade(state, PlayerDetailLinkScreen(uid: uid));
      }
      final playerName = extra as String? ?? 'Player';
      return _buildPageWithFastFade(
        state,
        CoachPlayerDetailScreen(playerName: playerName),
      );
    },
  ),
  GoRoute(
    path: '/quick-log',
    pageBuilder: (context, state) {
      // extra may be a single muscle (String) or a day's muscle list (List).
      final extra = state.extra;
      final List<String>? restricted = extra is List
          ? extra.map((e) => e.toString()).toList()
          : (extra is String ? [extra] : null);
      return _buildPageWithFastFade(
        state,
        QuickLogScreen(restrictedMuscles: restricted),
      );
    },
  ),
  GoRoute(
    path: '/exercise_details',
    pageBuilder: (context, state) {
      final exercise = state.extra as ExerciseModel;
      return _buildPageWithFastFade(
        state,
        ExerciseDetailsScreen(exercise: exercise),
      );
    },
  ),
  GoRoute(
    path: '/active-session',
    pageBuilder: (context, state) {
      if (state.extra is Map<String, dynamic>) {
        final extra = state.extra as Map<String, dynamic>;
        final routine = extra['routine'] as RoutineModel;
        final isViewOnly = extra['isViewOnly'] as bool? ?? false;
        final scheduledDay = extra['scheduledDay'] as String?;
        final source = extra['source'] as String? ?? 'self';
        final machine = extra['machine'];
        return _buildPageWithFastFade(
          state,
          ActiveSessionScreen(
            routine: routine,
            isViewOnly: isViewOnly,
            scheduledDay: scheduledDay,
            source: source,
            startMachine: machine is Map
                ? {
                    for (final e in machine.entries)
                      if (e.key is String && e.value is String)
                        e.key as String: e.value as String,
                  }
                : null,
          ),
        );
      } else {
        final routine = state.extra as RoutineModel;
        return _buildPageWithFastFade(
          state,
          ActiveSessionScreen(routine: routine),
        );
      }
    },
  ),
  GoRoute(
    path: '/routine_overview',
    pageBuilder: (context, state) => _buildPageWithFastFade(
      state,
      RoutineOverviewScreen(routine: state.extra as RoutineModel),
    ),
  ),
  GoRoute(
    path: '/exercise_selection',
    pageBuilder: (context, state) {
      final data = state.extra as Map<String, dynamic>;
      return _buildPageWithFastFade(
        state,
        ExerciseSelectionScreen(
          routine: data['routine'] as RoutineModel,
          exerciseIndex: data['exerciseIndex'] as int,
        ),
      );
    },
  ),
  GoRoute(
    path: '/profile',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ProfileScreen()),
  ),
  GoRoute(
    path: '/spot_chat',
    pageBuilder: (context, state) => _buildPageWithFastFade(
      state,
      SpotChatRoute(id: state.uri.queryParameters['id'] ?? ''),
    ),
  ),
  GoRoute(
    path: '/spot_chats',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const SpotChatsScreen()),
  ),
  GoRoute(
    // Spot requests: the notification to helpers and the "X is coming"
    // one to the requester both open this with ?id=<requestId>.
    path: '/spot_request',
    pageBuilder: (context, state) => _buildPageWithFastFade(
      state,
      SpotRequestScreen(
        requestId: state.uri.queryParameters['id'] ?? '',
      ),
    ),
  ),
  GoRoute(
    // The route the coach's-note notification opens (onProgressNoteWritten
    // writes this exact string) — keep them in step.
    path: '/progress_report',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ProgressReportScreen()),
  ),
  GoRoute(
    path: '/favorites',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const FavoritesScreen()),
  ),
  GoRoute(
    path: '/profile_settings',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ProfileSettingsScreen()),
  ),
  GoRoute(
    path: '/payment',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const PaymentScreen()),
  ),
  GoRoute(
    path: '/members_management',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const MembersManagementScreen()),
  ),
  GoRoute(
    path: '/coach_notifications',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const CoachNotificationsView()),
  ),
  // The tour's hands-on step: the real workout screen on a practice
  // exercise; nothing is saved. Pops true to go on, false to end the tour.
  GoRoute(
    path: '/tour_practice',
    pageBuilder: (context, state) => _buildPageWithFastFade(
        state, ActiveSessionScreen(routine: tourPracticeRoutine(), practice: true)),
  ),
  GoRoute(
    path: '/buddy',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const BuddyScreen()),
  ),
  GoRoute(
    path: '/gym_machines',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const GymMachinesScreen()),
  ),
  GoRoute(
    path: '/coach_monitoring',
    pageBuilder: (context, state) {
      final player = state.extra as UserModel?;
      return _buildPageWithFastFade(
        state,
        CoachMonitoringScreen(player: player),
      );
    },
  ),
  GoRoute(
    path: '/coach_templates',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const CoachTemplatesScreen()),
  ),
  GoRoute(
    path: '/ai_tracking',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const AiTrackingScreen()),
  ),
  GoRoute(
    path: '/progress_mirror',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const MirrorHomeScreen()),
  ),
  GoRoute(
    path: '/support_chat',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const SupportChatScreen()),
  ),
  // A coach ↔ player conversation, opened from its notification.
  GoRoute(
    path: '/chat',
    pageBuilder: (context, state) => _buildPageWithFastFade(
      state,
      ChatLinkScreen(
        chatId: state.uri.queryParameters['id'] ?? '',
        name: state.uri.queryParameters['name'],
      ),
    ),
  ),
  // The user's library suggestions — also where a review's push lands.
  GoRoute(
    path: '/my_submissions',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const MySubmissionsScreen()),
  ),
  GoRoute(
    path: '/feedback',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const FeedbackScreen()),
  ),
  GoRoute(
    path: '/contact_developer',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const ContactDeveloperScreen()),
  ),
  GoRoute(
    path: '/terms_consent',
    pageBuilder: (context, state) =>
        _buildPageWithFastFade(state, const TermsConsentScreen()),
  ),
];
