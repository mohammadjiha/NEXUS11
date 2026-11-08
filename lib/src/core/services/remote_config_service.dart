import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

/// Fallback Stripe publishable key, used until Remote Config answers.
///
/// Kept as a named constant rather than inline so there is exactly one place
/// to change when the account rotates, and so `stripePublishableKey` below can
/// fall back to it without repeating the literal.
const String kDefaultStripePublishableKey =
    'pk_live_51RKHZNBqKa2BwKTgsD74sVkAIuZGYAF2hJIBqO904ALfLlwuXBRmMLVsnyqqN5gHvvpaDhHEk5eSlnyxD731nfuy00yhrEYACK';

final remoteConfigProvider = Provider<RemoteConfigService>((ref) {
  return RemoteConfigService();
});

class RemoteConfigService {
  // Lazily initialized — not called until init() runs
  FirebaseRemoteConfig? _remoteConfig;

  /// Always returns a usable instance: falls back to the Firebase singleton even
  /// if [init] was never called on THIS object, so reads never silently no-op.
  FirebaseRemoteConfig get _rc =>
      _remoteConfig ??= FirebaseRemoteConfig.instance;

  Future<void> init() async {
    try {
      _remoteConfig = FirebaseRemoteConfig.instance;

      await _remoteConfig!.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 10),
          minimumFetchInterval: kDebugMode
              ? const Duration()
              : const Duration(hours: 1),
        ),
      );

      await _remoteConfig!.setDefaults({
        'onboarding_title_1': 'Enter your Gym Code',
        'onboarding_subtitle_1':
            'If your gym uses NEXUS, enter the code provided by your gym manager.',
        'onboarding_title_2': "What's your role?",
        'onboarding_subtitle_2':
            'This helps us personalize your NEXUS experience from day one.',
        'role_player_title': 'Player / Member',
        'role_player_subtitle': 'I want to track my workouts and nutrition',
        'role_coach_title': 'Coach / Personal Trainer',
        'role_coach_subtitle': 'I want to manage my clients and plans',
        'role_admin_title': 'Gym Owner / Admin',
        'role_admin_subtitle': 'I want to manage my gym facility',

        // ── Forced app update ────────────────────────────────────────────────
        // Set 'min_supported_version' in the Firebase Console (Remote Config)
        // to the lowest app version (e.g. "1.2.0") still allowed to run. Any
        // installed version below it is blocked with a mandatory update screen.
        // Leave at '0.0.0' to disable forced updates entirely.
        'min_supported_version': '0.0.0',
        'update_url_android': '',
        'update_url_ios': '',

        // ── Stripe ───────────────────────────────────────────────────────────
        // The publishable key. Overridable from the Firebase Console, so the
        // account can be rotated, or swapped to a pk_test_ key, without
        // shipping a new build.
        //
        // The live key is the DEFAULT rather than the only value: Remote
        // Config is fetched over the network and the first cold start on a new
        // install has nothing cached, so payments must still work before the
        // fetch lands. A default is what makes that safe.
        //
        // This is Stripe's *publishable* key, which is designed to sit in
        // client code — it can create payment intents but cannot move money or
        // read anything. It is here for rotation, not secrecy.
        'stripe_publishable_key': kDefaultStripePublishableKey,
      });

      await _remoteConfig!.fetchAndActivate();

      debugPrint('Remote Config initialized successfully');
    } catch (e) {
      debugPrint('Remote Config init failed: $e');
      // We do NOT set _remoteConfig to null here, so the app can still read
      // locally cached values from previous successful fetches, or default values.
    }
  }

  /// The Stripe publishable key, falling back to the bundled default.
  ///
  /// getString() returns '' when the key is missing or Remote Config never
  /// initialised, and an empty publishable key makes every Stripe call fail
  /// with an unhelpful error — so an empty answer is treated as "no answer".
  String get stripePublishableKey {
    final fromConfig = getString('stripe_publishable_key').trim();
    return fromConfig.isEmpty ? kDefaultStripePublishableKey : fromConfig;
  }

  // Safe getters — read from the live singleton; never silently no-op.
  String getString(String key) {
    try {
      return _rc.getString(key);
    } catch (caught) {
      logIgnoredError(caught, 'core.remote_config_service');
      return '';
    }
  }

  bool getBool(String key) {
    try {
      return _rc.getBool(key);
    } catch (caught) {
      logIgnoredError(caught, 'core.remote_config_service');
      return false;
    }
  }

  double getDouble(String key) {
    try {
      return _rc.getDouble(key);
    } catch (caught) {
      logIgnoredError(caught, 'core.remote_config_service');
      return 0.0;
    }
  }

  int getInt(String key) {
    try {
      return _rc.getInt(key);
    } catch (caught) {
      logIgnoredError(caught, 'core.remote_config_service');
      return 0;
    }
  }

  /// Forces a fresh fetch from the server (bypassing the cache/minimum interval)
  /// and returns the value. Use this for critical values (like API keys) so a
  /// failed/stale startup fetch never permanently breaks a feature.
  Future<String> getStringForceFetch(String key) async {
    try {
      final rc = _rc;
      // Temporarily allow an immediate fetch regardless of the interval.
      await rc.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 12),
          minimumFetchInterval: Duration.zero,
        ),
      );
      await rc.fetchAndActivate();
      return rc.getString(key);
    } catch (e) {
      debugPrint('Remote Config force fetch failed for "$key": $e');
      // Fall back to whatever is cached/activated.
      return getString(key);
    }
  }
}
