import 'package:in_app_review/in_app_review.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Handles the native "rate this app" prompt (Google Play in-app review /
/// App Store review sheet). Two entry points:
///  - [maybePrompt] : time-gated, called on app open. Shows the native review
///    request at most once every [_minDaysBetween] days.
///  - [openStoreListing] : always opens the store page (used by the explicit
///    "Rate the app" button on the feedback screen).
class StoreReviewService {
  StoreReviewService._();

  static final InAppReview _inAppReview = InAppReview.instance;

  static const _kLastPromptKey = 'store_review_last_prompt_ms';
  static const _kFirstOpenKey = 'store_review_first_open_ms';
  static const int _minDaysBetween = 30;
  static const int _minDaysSinceInstall = 3;

  /// Time-based prompt. Safe to call on every app open — it self-throttles.
  static Future<void> maybePrompt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;

      // Record first-ever open so we don't nag brand-new installs.
      final firstOpen = prefs.getInt(_kFirstOpenKey);
      if (firstOpen == null) {
        await prefs.setInt(_kFirstOpenKey, now);
        return;
      }
      final daysSinceInstall = (now - firstOpen) / 86400000;
      if (daysSinceInstall < _minDaysSinceInstall) return;

      final last = prefs.getInt(_kLastPromptKey);
      if (last != null) {
        final daysSince = (now - last) / 86400000;
        if (daysSince < _minDaysBetween) return;
      }

      if (await _inAppReview.isAvailable()) {
        await _inAppReview.requestReview();
        await prefs.setInt(_kLastPromptKey, now);
      }
    } catch (caught) {
      logIgnoredError(caught, 'core.store_review_service');
      // Never let a review prompt failure affect app startup.
    }
  }

  /// Opens the store listing directly (explicit user action).
  static Future<void> openStoreListing() async {
    try {
      await _inAppReview.openStoreListing();
    } catch (caught) {
      logIgnoredError(caught, 'core.store_review_service');
      // ignore — nothing actionable if the store can't open.
    }
  }
}
