import 'dart:async';
import 'dart:io';

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Gathers the consent required before ads may be requested.
///
/// Two separate, legally distinct things happen here, in this order:
///
///  1. **UMP (Google's consent platform)** — required by Google's EU User
///     Consent Policy for users in the EEA / UK. Serving ads to those users
///     without a certified consent form violates AdMob policy and can get the
///     publisher account suspended. Outside those regions the form simply
///     never appears, so this is a no-op for most users.
///
///  2. **ATT (Apple's App Tracking Transparency)** — required by Apple
///     guideline 5.1.2 before any SDK may read the IDFA. Denying it does not
///     break ads; they just become non-personalized (lower revenue).
///
/// Order matters and is prescribed by Google: show the UMP form first, then
/// ATT. Asking for ATT first leads users to deny it without context.
///
/// Everything here fails **open**: if consent collection errors out, the app
/// still starts and still shows ads (non-personalized where required). An ad
/// SDK problem must never block someone from opening their workout.
class AdConsentService {
  const AdConsentService._();

  /// Runs the full consent flow. Safe to await at startup — it is bounded by
  /// [timeout] so a hung network can't delay app launch indefinitely.
  static Future<void> gather({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      await _gatherUmpConsent().timeout(timeout);
    } catch (e) {
      debugPrint('AdConsent: UMP step skipped ($e)');
    }

    try {
      await _requestAttIfNeeded().timeout(timeout);
    } catch (e) {
      debugPrint('AdConsent: ATT step skipped ($e)');
    }
  }

  // ── 1. Google UMP ─────────────────────────────────────────────────────────
  static Future<void> _gatherUmpConsent() async {
    final params = ConsentRequestParameters();
    final completer = Completer<void>();

    ConsentInformation.instance.requestConsentInfoUpdate(
      params,
      () async {
        // Shows the form only when one is actually required (i.e. the user is
        // in a region that mandates it and hasn't answered yet).
        unawaited(ConsentForm.loadAndShowConsentFormIfRequired((formError) {
          if (formError != null) {
            debugPrint('AdConsent: consent form error — ${formError.message}');
          }
          if (!completer.isCompleted) completer.complete();
        }));
      },
      (requestError) {
        debugPrint('AdConsent: consent update failed — ${requestError.message}');
        if (!completer.isCompleted) completer.complete();
      },
    );

    await completer.future;

    final canRequest = await ConsentInformation.instance.canRequestAds();
    debugPrint('AdConsent: canRequestAds = $canRequest');
  }

  // ── 2. Apple ATT ──────────────────────────────────────────────────────────
  static Future<void> _requestAttIfNeeded() async {
    if (!Platform.isIOS) return;

    final status =
        await AppTrackingTransparency.trackingAuthorizationStatus;
    if (status != TrackingStatus.notDetermined) {
      debugPrint('AdConsent: ATT already decided ($status)');
      return;
    }

    // Small delay: iOS silently ignores the prompt if it is requested before
    // the app is fully foregrounded, which shows up as "the dialog never
    // appeared" and leaves the app permanently non-personalized.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final result =
        await AppTrackingTransparency.requestTrackingAuthorization();
    debugPrint('AdConsent: ATT result = $result');
  }
}
