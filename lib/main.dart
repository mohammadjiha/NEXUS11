import 'dart:io';
import 'dart:ui';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import 'core/localization/app_localizations.dart';
import 'core/providers/locale_provider.dart';
import 'firebase_options.dart';
import 'src/core/providers/shared_preferences_provider.dart';
import 'src/core/router/app_router.dart';
import 'src/core/security/certificate_pinning.dart';
import 'src/core/services/force_update_service.dart';
import 'src/core/services/notification_service.dart';
import 'src/core/services/remote_config_service.dart';
import 'src/core/services/ad_consent_service.dart';
import 'src/core/services/ad_manager.dart';
import 'src/core/theme/app_theme.dart';
import 'src/core/theme/theme_provider.dart';
import 'src/core/widgets/app_error_boundary.dart';
import 'src/features/auth/data/auth_repository.dart';
import 'src/features/feedback/presentation/global_feedback_overlay.dart';
import 'src/features/nutrition/services/alarm_service.dart';

late final SharedPreferences globalSharedPrefs;

void main() async {
  // ── SSL / TLS certificate pinning ─────────────────────────────────────────
  // Pins Dart-layer HTTP calls (Gemini API, any future http/dio calls) to
  // Google Trust Services root CAs.  Firebase native-SDK traffic is already
  // pinned by the Firebase SDK itself and is unaffected by this override.
  // Bypassed automatically in debug mode to allow Charles / Proxyman proxies.
  HttpOverrides.global = NexusCertificatePinning();

  WidgetsFlutterBinding.ensureInitialized();
  // Consent BEFORE ads. Requesting an ad before the UMP form has been answered
  // violates Google's EU User Consent Policy, and reading the IDFA before the
  // ATT prompt violates Apple guideline 5.1.2. Both are gathered here; the call
  // is time-bounded and fails open, so it can never block app launch.
  await AdConsentService.gather();

  await MobileAds.instance.initialize();
  // Must run before any ad is requested, otherwise the first ads of the
  // session are served live even on a registered test device.
  await AdManager.applyTestDeviceConfiguration();
  AdManager().init();
  AdManager().loadInterstitialAd();
  AdManager().loadAppOpenAd();

  // Lock the whole app to portrait — no landscape on any screen.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  RemoteConfigService? initializedRemoteConfig;

  // ── Stripe ───────────────────────────────────────────────────────────────
  Stripe.publishableKey =
      'pk_live_51RKHZNBqKa2BwKTgsD74sVkAIuZGYAF2hJIBqO904ALfLlwuXBRmMLVsnyqqN5gHvvpaDhHEk5eSlnyxD731nfuy00yhrEYACK';

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // ── Stripe ───────────────────────────────────────────────────────────────
    await Stripe.instance.applySettings();

    // ── Crashlytics + Error boundaries ──────────────────────────────────────
    // Forward all Flutter framework err
    //
    // ors to Crashlytics and swap the ugly
    // red debug screen for the app's own AppErrorScreen.
    configureGlobalErrorHandling();

    // ── Push notifications ───────────────────────────────────────────────────
    // Sets up FCM foreground/background/terminated listeners and deep-link
    // routing.  Must run after Firebase.initializeApp.
    await NotificationService.init();

    // Catch asynchronous errors that escape the Flutter zone (e.g. Isolates).
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };

    // ── App Check ────────────────────────────────────────────────────────────
    // Blocks unauthorized clients from accessing Firebase APIs.
    // Debug mode: App Check is skipped entirely — the debug token must be
    // manually registered in Firebase Console per-device, which breaks Phone
    // Auth on un-registered devices.  Production enforces Play Integrity /
    // App Attest normally.
    if (!kDebugMode) {
      await FirebaseAppCheck.instance.activate(
        appleProvider: AppleProvider.appAttestWithDeviceCheckFallback,
      );
    }

    initializedRemoteConfig = RemoteConfigService();
    await initializedRemoteConfig.init();

    // ── Mandatory update check ──────────────────────────────────────────────
    // Compares the installed version against 'min_supported_version' (Remote
    // Config) and — if it's too old — flips ForceUpdateGate.required so the
    // router sends every route to /force_update instead of the app itself.
    await ForceUpdateGate.check(initializedRemoteConfig);
  } catch (e) {
    debugPrint('Firebase init failed: $e');
  }

  final sharedPrefs = await SharedPreferences.getInstance();
  globalSharedPrefs = sharedPrefs;
  await AlarmService().init();

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPrefs),
        if (initializedRemoteConfig != null)
          remoteConfigProvider.overrideWithValue(initializedRemoteConfig),
      ],
      child: const NexusApp(),
    ),
  );

  // Cold-start App Open ad. Triggered here (after the first frame) rather than
  // from the splash screen: a signed-in user is redirected off /splash by the
  // router almost immediately, which cancelled the splash timer and meant the
  // ad never appeared for anyone who was already logged in.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    AdManager().showAppOpenAdWhenReady();
  });
} //
class NexusApp extends ConsumerWidget {
  const NexusApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocale = ref.watch(localeProvider);
    // Keep the context-free translation helper in sync with the app locale
    // (whole tree rebuilds on locale change, so L.t() values stay fresh).
    L.code = appLocale.languageCode;

    // Keep AdManager's cached user fresh so globally-triggered ads (App Open on
    // resume, interstitial on any tap) correctly skip premium subscribers.
    ref.listen(currentUserModelProvider, (previous, next) {
      AdManager().updateCachedUser(next.asData?.value);
    });

    return Sizer(
      builder: (context, orientation, deviceType) {
        return MaterialApp.router(
          title: 'NEXUS',
          // Force the app to ALWAYS use our designed light theme, regardless of
          // the device's OS dark-mode setting. On Android, following the system
          // dark theme was flipping some text to white on white backgrounds and
          // making it unreadable. darkTheme is set to the light theme too so no
          // dark styling can ever slip through.
          themeMode: ThemeMode.light,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.lightTheme,
          routerConfig: appRouter,
          debugShowCheckedModeBanner: false,
          locale: appLocale,
          supportedLocales: const [Locale('en', ''), Locale('ar', '')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            // NOTE: there used to be an app-wide pointer Listener here that
            // fired an interstitial on the first tap after every 5-minute
            // window, anywhere in the app.
            //
            // It was removed deliberately. An ad triggered by an arbitrary tap
            // lands on top of whatever the user was actually pressing — a
            // button, a text field, a video — which is precisely what Google
            // Play's Disruptive Ads policy prohibits ("interstitials must
            // appear at natural transition points, not interrupt user action").
            // The penalty is not just a rejected update: it can suspend the
            // AdMob account and cut off ad revenue entirely.
            //
            // Interstitials now fire only at natural breakpoints — screen
            // transitions (AdNavigationObserver), finishing a nutrition plan,
            // and moving between exercises — all still governed by the same
            // 5-minute cap, so the frequency is comparable.
            return GestureDetector(
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              behavior: HitTestBehavior.translucent,
              child: Directionality(
                textDirection: appLocale.languageCode == 'ar'
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: AppErrorBoundary(
                  child: GlobalFeedbackOverlay(
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
