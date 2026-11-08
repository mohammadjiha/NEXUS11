// lib/src/core/constants/app_constants.dart
//
// Single source of truth for magic numbers used across the Nexus app.
// Import this file instead of scattering literal durations / limits everywhere.

import 'package:nexus/src/core/utils/report_error.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The running app's version, e.g. "1.1.0".
///
/// This used to be a hand-written `const` that had to be kept in sync with
/// pubspec.yaml. It drifted — pubspec moved on while this stayed at 1.0.0, so
/// the Settings screen showed the wrong version AND every player document in
/// Firestore recorded `appVersion: "1.0.0"` no matter which build they were
/// actually running, quietly corrupting the version data coaches see.
///
/// It is now filled in from the real bundle at startup by [initAppVersion], so
/// it cannot drift again. The literal below is only the value used before that
/// call completes (and in unit tests, where there is no platform to ask).
String kAppVersion = '1.7.0';

/// Reads the true version out of the app bundle and publishes it to
/// [kAppVersion]. Safe to call more than once; failures leave the fallback in
/// place rather than throwing.
Future<void> initAppVersion() async {
  try {
    final info = await PackageInfo.fromPlatform();
    if (info.version.trim().isNotEmpty) kAppVersion = info.version;
  } catch (caught) {
    logIgnoredError(caught, 'core.app_constants');
    // Keep the fallback — a missing version string must never block startup.
  }
}

/// Animation and transition durations.
abstract final class AppDurations {
  /// Standard page / widget transition — 300 ms.
  static const standard = Duration(milliseconds: 300);

  /// Fast in/out animation — 200 ms.
  static const fast = Duration(milliseconds: 200);

  /// Touch feedback, finger going DOWN — 90 ms.
  ///
  /// Short on purpose. This is the acknowledgement of a touch, and anything a
  /// person can perceive as a delay before their own finger registers reads as
  /// lag, not polish.
  static const pressIn = Duration(milliseconds: 90);

  /// Touch feedback, springing back UP — 160 ms.
  ///
  /// Longer than [pressIn]: the press must be instant, the release can breathe.
  static const pressOut = Duration(milliseconds: 160);

  /// Very fast micro-interaction — 150 ms.
  static const veryFast = Duration(milliseconds: 150);

  /// Scroll-to animation — 500 ms.
  static const scroll = Duration(milliseconds: 500);

  /// Debounce delay for search inputs — 400 ms.
  static const searchDebounce = Duration(milliseconds: 400);

  /// Debounce delay for search boxes that only filter a list already in
  /// memory — 250 ms. Short enough to feel live, long enough that a fast
  /// typist rebuilds the list once per pause instead of once per letter.
  static const localFilterDebounce = Duration(milliseconds: 250);

  /// Spinning dumbbell loader rotation — 700 ms.
  static const loaderSpin = Duration(milliseconds: 700);

  /// Trophy / celebration animation — 800 ms.
  static const trophy = Duration(milliseconds: 800);

  /// Short delay for async UX feedback — 1 s.
  static const shortDelay = Duration(seconds: 1);

  /// Trophy dialog auto-dismiss — 3 s.
  static const trophyAutoDismiss = Duration(seconds: 3);

  /// Email resend cooldown — 45 s.
  static const emailResendCooldown = Duration(seconds: 45);

  /// Warning banner auto-hide — 4 s.
  static const warningAutoDismiss = Duration(seconds: 4);

  /// Delay before deep-link routing after cold start — 600 ms.
  /// Gives GoRouter time to finish bootstrapping before we call go().
  static const coldStartRouteDelay = Duration(milliseconds: 600);

  /// AI analysis mock-step delay — 500 ms.
  static const aiStepDelay = Duration(milliseconds: 500);
}

/// Firestore query limits — prevent unbounded reads.
abstract final class AppLimits {
  /// Maximum notifications fetched per user session.
  static const notifications = 50;

  /// Maximum food search results returned per query.
  static const foodSearch = 10;

  /// Maximum leaderboard entries shown.
  static const leaderboard = 20;

  /// Maximum community posts per fetch.
  static const communityPosts = 20;

  /// Maximum challenges per fetch.
  static const challenges = 20;
}

/// GoRouter route paths — single source of truth for navigation.
abstract final class AppRoutes {
  static const splash = '/onboarding';
  static const login = '/login';
  static const signup = '/signup';
  static const dashboard = '/dashboard';
  static const coachDash = '/coach_dashboard';
  static const admin = '/admin';
  static const profile = '/profile';
  static const settings = '/profile_settings';
  static const quickLog = '/quick-log';
  static const activeSession = '/active-session';
  static const exercises = '/exercise_selection';
  static const coachNotifs = '/coach_notifications';
  static const coachMonitor = '/coach_monitoring';
  static const members = '/members_management';
}
