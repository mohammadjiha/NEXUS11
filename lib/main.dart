import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_stripe/flutter_stripe.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import 'core/localization/app_localizations.dart';
import 'core/providers/locale_provider.dart';
import 'firebase_options.dart';
import 'src/core/constants/app_constants.dart';
import 'src/core/providers/shared_preferences_provider.dart';
import 'src/core/router/app_router.dart';
import 'src/core/security/certificate_pinning.dart';
import 'src/core/services/ad_consent_service.dart';
import 'src/core/services/ad_manager.dart';
import 'src/core/services/force_update_service.dart';
import 'src/core/services/notification_service.dart';
import 'src/core/services/perf.dart';
import 'src/core/services/remote_config_service.dart';
import 'src/core/theme/app_theme.dart';
import 'src/core/units/weight_unit.dart';
import 'src/core/utils/intl_formatter.dart';
import 'src/core/widgets/app_error_boundary.dart';
import 'src/core/widgets/root_messenger.dart';
import 'src/features/auth/data/auth_repository.dart';
import 'src/features/feedback/presentation/global_feedback_overlay.dart';
import 'src/features/nutrition/services/alarm_service.dart';
import 'src/features/presence/presence.dart';
import 'src/features/spotter/spot_incoming_watcher.dart';

late final SharedPreferences globalSharedPrefs;

void main() async {
  // ── SSL / TLS certificate pinning ─────────────────────────────────────────
  // Pins Dart-layer HTTP calls (Gemini API, any future http/dio calls) to
  // Google Trust Services root CAs.  Firebase native-SDK traffic is already
  // pinned by the Firebase SDK itself and is unaffected by this override.
  // Bypassed automatically in debug mode to allow Charles / Proxyman proxies.
  HttpOverrides.global = NexusCertificatePinning();

  WidgetsFlutterBinding.ensureInitialized();

  // Date symbols for every locale, so DateFormat(..., 'ar') works even before
  // MaterialApp has built or off the widget tree. See AppIntl.ensureLocaleData.
  await AppIntl.ensureLocaleData();

  // ══════════════════════════════════════════════════════════════════════════
  // STARTUP BUDGET
  //
  // Everything awaited here delays the first frame — the user stares at a
  // blank screen until it finishes. This block is therefore limited to work
  // the very first screen genuinely cannot render without, and each network
  // call is bounded so a slow connection can't hold the app hostage.
  //
  // Ads, consent, Stripe, notifications and alarms were all awaited here
  // before. None of them are needed to draw a screen, and together they could
  // add tens of seconds on a bad connection (the consent step alone allowed
  // 16s). They now run in _initDeferredServices() after the first frame.
  // ══════════════════════════════════════════════════════════════════════════

  // Lock the whole app to portrait — no landscape on any screen.
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  RemoteConfigService? initializedRemoteConfig;

  // Seeded from the bundled default so Stripe is usable from the first line —
  // Remote Config has not been fetched yet at this point, and on a fresh
  // install there is nothing cached to read. It is re-assigned below once the
  // fetch lands, which is what allows the key to be rotated from the Firebase
  // Console instead of requiring a new release.
  //
  // Assigning the key is local and instant; applySettings() is the slow part
  // and is deferred.
  Stripe.publishableKey = kDefaultStripePublishableKey;

  try {
    // Required before the router: auth state drives the very first redirect.
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // APKs launched directly from Android Studio are not installed by Google
    // Play, so Play Integrity cannot validate their distribution. Use the
    // supported reCAPTCHA fallback for local Android debug builds. Release
    // builds keep Firebase's normal Play Integrity verification.
    if (kDebugMode && Platform.isAndroid) {
      await AuthRepository.useRecaptchaVerification();
    }

    // ── Performance monitoring ──────────────────────────────────────────────
    // Not awaited: a settings write, nothing the first frame needs.
    unawaited(Perf.init());

    // ── Crashlytics + Error boundaries ──────────────────────────────────────
    // Synchronous — swaps the red debug screen for the app's AppErrorScreen.
    configureGlobalErrorHandling();

    // Catch asynchronous errors that escape the Flutter zone (e.g. Isolates).
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };

    // ── App Check ────────────────────────────────────────────────────────────
    // Kept in the blocking path on purpose: it must be active before the first
    // Firestore/Functions call, and the router starts those immediately.
    // Debug mode skips it entirely (the debug token must be registered
    // per-device, which breaks Phone Auth on unregistered devices).
    if (!kDebugMode) {
      await FirebaseAppCheck.instance.activate(
        providerApple: const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
    }

    // ── Remote Config + mandatory update gate ───────────────────────────────
    // Blocking, because ForceUpdateGate decides whether the user may enter the
    // app at all — letting them in first and yanking them out afterwards is
    // worse than a short wait.
    //
    // But bounded: setDefaults() has already run locally by then, and Remote
    // Config serves the previous cached fetch, so timing out just means "use
    // what we already know" rather than failing. Without this cap a slow
    // network could block the first frame for the full 10s fetch timeout.
    initializedRemoteConfig = RemoteConfigService();
    try {
      await initializedRemoteConfig
          .init()
          .then((_) => ForceUpdateGate.check(initializedRemoteConfig!))
          .timeout(const Duration(seconds: 3));
    } on TimeoutException {
      debugPrint('Startup: remote config slow — continuing with cached values');
    }

    // Now that Remote Config has answered (or timed out onto its cache), take
    // the key it holds. Unchanged in the common case — this only matters on
    // the run after somebody rotates the key in the console.
    final configuredKey = initializedRemoteConfig.stripePublishableKey;
    if (configuredKey != Stripe.publishableKey) {
      Stripe.publishableKey = configuredKey;
      debugPrint('Startup: Stripe key taken from Remote Config');
    }
  } catch (e) {
    debugPrint('Firebase init failed: $e');
  }

  // Local read, milliseconds — and the router's auth notifier reads it during
  // construction, so it must be ready before runApp.
  final sharedPrefs = await SharedPreferences.getInstance();
  // kg | lb for training weights, known before any screen asks.
  currentWeightUnit = sharedPrefs.getString('weight_unit') == 'lb'
      ? WeightUnit.lb
      : WeightUnit.kg;
  globalSharedPrefs = sharedPrefs;

  // The channel the background step counter talks to the app through. Must
  // exist before any screen listens for it.
  FlutterForegroundTask.initCommunicationPort();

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

  // Everything the first screen doesn't need runs here, once it's on screen.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(_initDeferredServices());
  });
} //

/// Services started after the first frame is visible.
///
/// Each one is independent and failure-tolerant: if any of them throws, the app
/// keeps running without that feature rather than refusing to start. None of
/// them affect what the first screen renders.
Future<void> _initDeferredServices() async {
  // ── Real app version ──────────────────────────────────────────────────────
  // First, and deliberately: user_repository stamps `appVersion` onto the
  // player's Firestore document on login, and the Settings screen prints it.
  // Reading the bundle takes a millisecond or two, so getting it out of the
  // way here means neither ever falls back to the placeholder literal.
  try {
    await initAppVersion();
  } catch (e) {
    debugPrint('Deferred: app version lookup failed — $e');
  }

  // ── Push notifications ────────────────────────────────────────────────────
  // First, because it reads the message that launched the app (deep-link
  // routing) and the user may be waiting to land on that screen.
  try {
    await NotificationService.init();
  } catch (e) {
    debugPrint('Deferred: notifications failed — $e');
  }

  // ── Local alarms (meal reminders) ─────────────────────────────────────────
  try {
    await AlarmService().init();
  } catch (e) {
    debugPrint('Deferred: alarms failed — $e');
  }

  // ── Stripe ────────────────────────────────────────────────────────────────
  // Only needed by the payment screen, which is several taps away.
  try {
    await Stripe.instance.applySettings();
  } catch (e) {
    debugPrint('Deferred: stripe failed — $e');
  }

  // ── Ads ───────────────────────────────────────────────────────────────────
  // Order matters: consent (UMP + ATT) must complete before the SDK
  // initializes, and test devices must be registered before the first ad
  // request.
  //
  // NOTE: there is deliberately NO App Open ad here any more.
  //
  // This block used to end with loadAppOpenAd() + showAppOpenAdWhenReady(),
  // which put a fullscreen ad on screen seconds after launch — before the user
  // had reached any content. App Review rejected 1.1.0 for exactly that under
  // Guideline 4 (Design): "the app requires customers to view advertisements
  // prior to using it… please remove the forced advertising."
  //
  // Interstitials stay: they fire only at natural transitions once the user is
  // already using the app, which is the "passive advertising" Apple asked for.
  // Do not reintroduce an ad on the launch path. See AdManager.appOpenAdEnabled.
  try {
    await AdConsentService.gather();
    await MobileAds.instance.initialize();
    // Must come before the first load: requests issued while the SDK is still
    // uninitialised are dropped silently, and AdManager can't tell that apart
    // from a request that is merely slow. See AdManager.markSdkReady.
    AdManager.markSdkReady();
    await AdManager.applyTestDeviceConfiguration();
    AdManager().init();
    AdManager().loadInterstitialAd();
  } catch (e) {
    debugPrint('Deferred: ads failed — $e');
  }
}

class NexusApp extends ConsumerWidget {
  const NexusApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocale = ref.watch(localeProvider);
    // Keep the context-free translation helper in sync with the app locale
    // (whole tree rebuilds on locale change, so L.t() values stay fresh).
    L.code = appLocale.languageCode;

    // Switching language only rebuilds widgets that read Localizations. Every
    // widget that reads L.t()/L.isAr instead (most of the app) kept the text
    // of the old language, so a screen ended up half English, half Arabic
    // («Hello, Mohammad» above «السعرات»). After the frame that applied the
    // new locale, mark the whole tree dirty so every string is rebuilt.
    ref.listen<Locale>(localeProvider, (previous, next) {
      if (previous?.languageCode == next.languageCode) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        _rebuildSubtree(context as Element);
      });
    });

    // «متصل الآن» in chats: keep this user's own presence document in step
    // with the app being open or not. listen, not watch: nothing here
    // depends on it, so the whole app must not rebuild when it changes.
    ref.listen(presenceTrackerProvider, (_, _) {});

    // Keep AdManager's cached user fresh so globally-triggered ads (App Open on
    // resume, interstitial on any tap) correctly skip premium subscribers.
    ref.listen(
      currentUserModelProvider,
      (previous, next) {
        AdManager().updateCachedUser(next.asData?.value);
      },
      // Without this a failure on the user stream is swallowed whole: the ad
      // manager keeps whatever user it last cached, and nothing anywhere saysFUNCTIONS_DISCOVERY_TIMEOUT=60 firebase deploy --only functions
      // the stream stopped.
      onError: (error, stack) =>
          debugPrint('main: currentUserModelProvider stream error: $error'),
    );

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
          // App-wide SnackBars that outlive a screen (see root_messenger.dart).
          scaffoldMessengerKey: rootMessengerKey,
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
                    // Spot requests pop up as a centre box while the app is
                    // open (push covers the background).
                    child: SpotIncomingWatcher(
                      child: child ?? const SizedBox.shrink(),
                    ),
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

/// Marks every element under [root] as needing a rebuild, so text built with
/// the context-free [L] helper picks up a language change.
void _rebuildSubtree(Element root) {
  void visit(Element element) {
    element.markNeedsBuild();
    element.visitChildren(visit);
  }

  root.visitChildren(visit);
}
