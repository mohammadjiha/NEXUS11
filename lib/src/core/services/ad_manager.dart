import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../features/user/models/user_model.dart';

/// Central controller for all fullscreen ads (App Open + Interstitial).
///
/// Behaviour:
///  • App Open ad ONLY on cold start (triggered from main.dart, independent of
///    routing). It is NOT shown when returning from the background.
///  • Interstitial at natural breakpoints only — screen transitions, finishing
///    a nutrition plan, moving to the next exercise — with a 10-minute cap
///    between them. Never on an arbitrary tap (Disruptive Ads policy).
///  • Ads are suppressed while [adsSuppressed] is true (e.g. during an active
///    workout), and no ad is ever shown on top of another fullscreen ad.
class AdManager {
  static final AdManager _instance = AdManager._internal();
  factory AdManager() => _instance;
  AdManager._internal();

  // ══════════════════════════════════════════════════════════════════════════
  // CONFIG SWITCHES
  // ══════════════════════════════════════════════════════════════════════════

  /// Whether members with an active GYM subscription still see ads.
  ///
  /// IMPORTANT: `user.subscriptionEnd` is the *gym membership* end date (set by
  /// payment_provider when a player pays their gym dues) — it is NOT an
  /// "ad-free / premium" purchase. Treating it as ad-free hid every ad from
  /// virtually all real users, since almost every active player has a valid
  /// membership.
  ///
  /// true  = everyone sees ads (gym membership does not remove ads).
  /// false = active gym members are ad-free (the previous behaviour).
  static const bool showAdsToSubscribedMembers = true;

  /// Whether the cold-start App Open ad may be shown. **Keep this false.**
  ///
  /// App Review rejected version 1.1.0 under Guideline 4 (Design) on
  /// 19 Aug 2026, submission 271dd828-0bea-461b-a4e3-8fe5b5dd520a:
  ///
  ///   "We noticed that the app requires customers to view advertisements
  ///    prior to using it. To resolve this issue, please remove the forced
  ///    advertising… consider offering passive advertising."
  ///
  /// The App Open ad ran from main.dart immediately after the first frame, so
  /// the reviewer met a fullscreen ad before reaching any content. Apple draws
  /// the line at *prior to* use: an ad that gates entry to the app is forced
  /// advertising, whereas one that appears at a break during use is passive.
  ///
  /// The interstitials are unaffected — they only fire at natural transitions
  /// once the user is already inside the app, which is the passive pattern
  /// Apple pointed us toward. Nothing else in the ad stack changed.
  ///
  /// Turning this back on will get the next update rejected the same way.
  static const bool appOpenAdEnabled = false;

  /// TEST ONLY. When true (and running in debug), the 10-minute interstitial gap
  /// is shortened to [_debugInterstitialInterval] so ads can be verified in
  /// seconds instead of waiting 10 real minutes. Has no effect in release
  /// builds.
  ///
  /// Turn ON to watch interstitials on an emulator: at the production ten
  /// minutes a test session usually ends before the first ad is even due,
  /// which reads as "ads are broken" when nothing is wrong.
  ///
  /// It cannot leak to users either way — [_interstitialInterval] gates it
  /// behind kDebugMode, so release and TestFlight builds always use the
  /// ten-minute gap. Kept false so the committed code states the real
  /// behaviour.
  static const bool debugFastAds = false;

  static const Duration _debugInterstitialInterval = Duration(seconds: 20);

  /// Minimum gap between two interstitial ads in production.
  static const Duration _prodInterstitialInterval = Duration(minutes: 10);

  Duration get _interstitialInterval =>
      (kDebugMode && debugFastAds)
          ? _debugInterstitialInterval
          : _prodInterstitialInterval;

  // ══════════════════════════════════════════════════════════════════════════

  // ── Interstitial state ────────────────────────────────────────────────────
  InterstitialAd? _interstitialAd;
  bool _isInterstitialLoading = false;
  bool _isShowingInterstitial = false;
  DateTime? _lastInterstitialTime;

  // Separate cooldown for workout exercise-transition ads. Kept short: it only
  // exists to swallow a double-tap on "next exercise". At the previous 60s a
  // normal workout pace outran it, so transitions 2, 3, 4... were all silently
  // skipped and only the first exercise ever showed an ad.
  DateTime? _lastTransitionAdTime;
  static const Duration _transitionAdMinGap = Duration(seconds: 10);

  // ── Exercise-open cadence ─────────────────────────────────────────────────
  /// Opening an exercise shows an ad every Nth time, not every time.
  ///
  /// 5 means opens 1, 6, 11, 16 … carry an ad and the four in between are clean.
  static const int exerciseAdEveryNOpens = 5;

  /// How many exercise screens have been opened this session.
  ///
  /// Session-scoped on purpose: it resets on a cold start, so the first
  /// exercise a user opens in a session is always the one that carries the ad.
  int _exerciseOpens = 0;

  /// Only long enough to swallow a double-tap on a list row. This path is
  /// deliberately NOT under the five-minute cap — the whole point of the count
  /// is that the count, not the clock, decides.
  DateTime? _lastExerciseAdTime;
  static const Duration _exerciseAdMinGap = Duration(seconds: 5);

  // ── App Open state ────────────────────────────────────────────────────────
  AppOpenAd? _appOpenAd;
  bool _isShowingAppOpenAd = false;
  bool _appOpenShown = false; // Cold-start App Open ad is shown only once.
  DateTime? _appOpenLoadTime;

  /// True while an App Open ad request is in flight.
  ///
  /// Without this, showAppOpenAdWhenReady()'s 250 ms polling loop fired a fresh
  /// AppOpenAd.load() on every tick — an ad takes seconds to load, so a single
  /// cold start queued ~20 simultaneous requests. Each one that landed spun up
  /// its own ExoPlayer, VP9 video decoder and 25 MB graphics buffer pool, which
  /// is what produced the "Skipped 291 frames" stutter and the constant 20 MB
  /// garbage collections during startup. The interstitial loader already had
  /// this guard (_isInterstitialLoading); this one was simply missing it.
  bool _isAppOpenLoading = false;

  /// When true, ALL fullscreen ads are suppressed. Set this to true while the
  /// user is in a flow that must not be interrupted (e.g. an active workout).
  bool adsSuppressed = false;

  bool get _isAnyFullScreenAdShowing =>
      _isShowingAppOpenAd || _isShowingInterstitial;

  // ══════════════════════════════════════════════════════════════════════════
  // TEST DEVICES — read this before running the app on your own phone.
  // ══════════════════════════════════════════════════════════════════════════
  //
  // The ad unit IDs below are LIVE. Any tap on an ad from a device that isn't
  // listed here counts as real traffic — and tapping your own live ads is the
  // single most common reason AdMob permanently bans a publisher account.
  //
  // A device listed here is served Google's test ads instead, which are safe
  // to tap and generate no revenue and no policy risk. Real users are
  // unaffected and keep seeing real ads.
  //
  // HOW TO ADD YOUR DEVICE:
  //   1. Run the app once on it.
  //   2. In the console, find the line the Google Mobile Ads SDK prints:
  //        Android → "Use RequestConfiguration.Builder().setTestDeviceIds(
  //                    Arrays.asList("33BE2250B43518CCDA7DE426D04EE231"))"
  //        iOS     → "GADMobileAds.sharedInstance.requestConfiguration
  //                    .testDeviceIdentifiers = @[ @"2077ef9a63d2b398840261c8221a0c9b" ]"
  //   3. Paste that hex string into the list below.
  //
  // Each physical device (and each simulator) has its own ID — add one entry
  // per device you test on.
  static const List<String> testDeviceIds = <String>[
    // 'PASTE_YOUR_DEVICE_ID_HERE',
  ];

  /// Registers [testDeviceIds] with the Mobile Ads SDK. Call once at startup,
  /// straight after MobileAds.instance.initialize().
  static Future<void> applyTestDeviceConfiguration() async {
    if (testDeviceIds.isEmpty) {
      debugPrint(
        'AdManager: WARNING — no test devices registered. This device will '
        'receive LIVE ads. Do not tap them. Add its ID to '
        'AdManager.testDeviceIds (see the console line printed by the Ads SDK).',
      );
      return;
    }
    await MobileAds.instance.updateRequestConfiguration(
      RequestConfiguration(testDeviceIds: testDeviceIds),
    );
    debugPrint(
      'AdManager: ${testDeviceIds.length} test device(s) registered — '
      'this build serves TEST ads on those devices.',
    );
  }

  // ── Ad unit IDs (LIVE) ────────────────────────────────────────────────────
  // Publisher: pub-5042589312000747. The matching AdMob App IDs live in
  // android/app/src/main/AndroidManifest.xml and ios/Runner/Info.plist
  // (GADApplicationIdentifier).
  final String interstitialAdUnitId = Platform.isAndroid
      ? 'ca-app-pub-5042589312000747/7796853635' // NEXUS Android - Interstitial (live)
      : 'ca-app-pub-5042589312000747/3195313973'; // NEXUS iOS - Interstitial (live)

  final String appOpenAdUnitId = Platform.isAndroid
      ? 'ca-app-pub-5042589312000747/2736098647' // NEXUS Android - App Open (live)
      : 'ca-app-pub-5042589312000747/4039135126'; // NEXUS iOS - App Open (live)

  // Cached user so globally-triggered ads (any tap) can respect premium.
  UserModel? _cachedUser;

  void updateCachedUser(UserModel? user) {
    _cachedUser = user;
  }

  /// Whether the player's GYM has been switched to ad-free by the super admin.
  ///
  /// Cached rather than read here, because this class is a plain singleton with
  /// no Firestore access and is called from paint paths that must not await.
  /// Fed by AuthNotifier's existing gym-doc listener in app_router.dart — the
  /// same stream that already watches `isActive`, so this costs no extra read.
  ///
  /// Defaults to false: until the gym doc has actually answered, ads show. The
  /// wrong default in the other direction would hand every gym a free ad-free
  /// window on every cold start.
  bool _gymAdsDisabled = false;

  /// Called by AuthNotifier whenever the player's gym document changes.
  void setGymAdsDisabled(bool disabled) {
    if (_gymAdsDisabled == disabled) return;
    _gymAdsDisabled = disabled;
    debugPrint('AdManager: gym ads disabled = $disabled');
  }

  /// Whether this user should be excluded from ads entirely.
  ///
  /// Three independent reasons, any one of which is enough:
  ///
  ///  1. The super admin marked THIS PLAYER ad-free (`user.adsDisabled`).
  ///  2. The super admin marked their WHOLE GYM ad-free ([_gymAdsDisabled]).
  ///  3. The legacy gym-membership rule — off by default, see
  ///     [showAdsToSubscribedMembers].
  ///
  /// The two switches are checked BEFORE [showAdsToSubscribedMembers] returns.
  /// That constant answers a different question ("does paying gym dues remove
  /// ads?") and returning early on it would have made both new switches dead
  /// code the moment they were added.
  bool isUserPremium(UserModel? user) {
    if (user == null) return false;

    if (user.adsDisabled) return true;

    // Gym-wide. Only trusted once the user is actually in a gym: the cached
    // flag belongs to whichever gym the listener last saw, and an independent
    // user (no gymId) must not inherit it.
    if (_gymAdsDisabled && (user.gymId?.isNotEmpty ?? false)) return true;

    if (showAdsToSubscribedMembers) return false;
    if (user.subscriptionEnd != null &&
        user.subscriptionEnd!.isAfter(DateTime.now())) {
      return true;
    }
    return false;
  }

  /// Call once at startup (after MobileAds is initialized). Seeds the frequency
  /// cap so the first interstitial only appears one full interval after launch —
  /// the App Open ad already covers the launch moment.
  void init() {
    _lastInterstitialTime ??= DateTime.now();
    debugPrint(
      'AdManager: init — interval=${_interstitialInterval.inSeconds}s, '
      'showAdsToSubscribedMembers=$showAdsToSubscribedMembers',
    );
  }

  /// Show an interstitial at a natural breakpoint (currently: a screen
  /// transition, via [AdNavigationObserver]), honouring the frequency cap and
  /// suppression rules.
  ///
  /// Do NOT wire this to raw taps. An ad that interrupts an arbitrary tap is a
  /// Google Play Disruptive Ads violation — see the note in main.dart's builder.
  void maybeShowInterstitialOnInteraction() {
    showInterstitialIfAppropriate(_cachedUser);
  }

  /// True once MobileAds.instance.initialize() has completed.
  ///
  /// Requests made before that are dropped by the SDK **without invoking
  /// either callback** — and that silence used to be permanent. The very first
  /// route push happens inside runApp(), before _initDeferredServices() has
  /// initialised the SDK, so AdNavigationObserver called loadInterstitialAd(),
  /// which set _isInterstitialLoading = true and then never heard back. With
  /// the flag stuck true, every later load returned early at the guard, and no
  /// interstitial could ever load for the rest of the session:
  ///
  ///   AdManager: interstitial not ready yet — loading   ← before init
  ///   AdManager: init — interval=20s                    ← too late
  ///   AdManager: no ad ready at transition …            ← forever after
  static bool _sdkReady = false;

  /// Call immediately after MobileAds.instance.initialize() resolves.
  static void markSdkReady() => _sdkReady = true;

  // ── Interstitial ──────────────────────────────────────────────────────────
  void loadInterstitialAd() {
    if (!_sdkReady) {
      debugPrint('AdManager: SDK not ready — skipping load');
      return;
    }
    if (_isInterstitialLoading || _interstitialAd != null) return;

    _isInterstitialLoading = true;
    InterstitialAd.load(
      adUnitId: interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          debugPrint('AdManager: interstitial LOADED');
          _interstitialAd = ad;
          _isInterstitialLoading = false;
          _setFullScreenContentCallback(ad);
        },
        onAdFailedToLoad: (error) {
          debugPrint('AdManager: interstitial FAILED to load: $error');
          _isInterstitialLoading = false;
        },
      ),
    );
  }

  void _setFullScreenContentCallback(InterstitialAd ad) {
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        _isShowingInterstitial = true;
        _lastInterstitialTime = DateTime.now();
        debugPrint('AdManager: interstitial SHOWN');
      },
      onAdDismissedFullScreenContent: (ad) {
        _isShowingInterstitial = false;
        ad.dispose();
        _interstitialAd = null;
        loadInterstitialAd(); // Preload the next one.
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('AdManager: interstitial failed to SHOW: $error');
        _isShowingInterstitial = false;
        ad.dispose();
        _interstitialAd = null;
        loadInterstitialAd();
      },
    );
  }

  /// Show interstitial if ready, the frequency cap is met, ads aren't
  /// suppressed, and no other fullscreen ad is showing.
  void showInterstitialIfAppropriate(UserModel? user) {
    if (adsSuppressed) {
      debugPrint('AdManager: skip interstitial — suppressed (active workout)');
      return;
    }
    if (_isAnyFullScreenAdShowing) return;
    if (isUserPremium(user)) {
      debugPrint('AdManager: skip interstitial — user is ad-free');
      return;
    }

    if (_lastInterstitialTime != null) {
      final diff = DateTime.now().difference(_lastInterstitialTime!);
      if (diff < _interstitialInterval) {
        // Still inside the cooldown window — do nothing.
        return;
      }
    }

    if (_interstitialAd == null) {
      debugPrint('AdManager: interstitial not ready yet — loading');
      loadInterstitialAd();
      return;
    }

    _interstitialAd!.show();
  }

  /// Interstitial shown when the athlete finishes an exercise and moves to the
  /// next one during an active workout.
  ///
  /// This deliberately IGNORES [adsSuppressed]: suppression exists so ads never
  /// interrupt the middle of a set, but an exercise transition is a natural
  /// break — Google explicitly recommends these "level change" moments for
  /// interstitials. It also ignores the 10-minute tap cooldown, since the user
  /// wants an ad at each transition.
  ///
  /// It keeps a short guard ([_transitionAdMinGap]) so a double-tap on "next"
  /// can't fire two ads back to back — but it is deliberately short, so every
  /// genuine exercise transition gets its ad.
  ///
  /// **Never waits.** It shows the preloaded ad or does nothing.
  ///
  /// This used to poll for up to 5 seconds when the next interstitial hadn't
  /// finished loading. The call is fire-and-forget, so the athlete moved on
  /// immediately — and then the ad landed several seconds later, on top of the
  /// set they had already started. An ad that interrupts an exercise is worse
  /// than no ad at all, and it is the same "interrupts user action" pattern
  /// that Play's Disruptive Ads policy targets.
  ///
  /// Skipping is cheap because the ad is almost always ready: the next one
  /// starts preloading the moment the previous is dismissed, and a full
  /// exercise (sets plus rest) takes far longer than a load. If it genuinely
  /// isn't ready we kick off a load so the *next* transition has one.
  void showInterstitialAtWorkoutTransition() {
    if (_isAnyFullScreenAdShowing) return;
    if (isUserPremium(_cachedUser)) return;

    if (_lastTransitionAdTime != null &&
        DateTime.now().difference(_lastTransitionAdTime!) <
            _transitionAdMinGap) {
      debugPrint('AdManager: skip transition ad — too soon after the last one');
      return;
    }

    if (_interstitialAd == null) {
      debugPrint('AdManager: no ad ready at transition — preloading for next');
      loadInterstitialAd();
      return;
    }

    // Claim the slot only now that an ad is actually going up, so a skipped
    // transition doesn't burn the cooldown for the one after it.
    _lastTransitionAdTime = DateTime.now();
    _interstitialAd!.show();
  }

  /// Interstitial on opening an exercise — every [exerciseAdEveryNOpens]th
  /// time, counting from the first.
  ///
  /// A screen transition is one of the breakpoints Google names for
  /// interstitials, so this is the same trigger [AdNavigationObserver] already
  /// uses; only the cap differs. The observer is time-based (ten minutes) and
  /// this is count-based, and the two would fight over the same opens — so the
  /// observer now skips this route and lets the count decide alone.
  ///
  /// Format note: this is an INTERSTITIAL, not an App Open ad, even though App
  /// Open is the one with the five-second frame the request described. App
  /// Open ads are specified for the moment an app is brought to the
  /// foreground; using one for in-app navigation is off-label. And
  /// [appOpenAdEnabled] is false anyway, after the Guideline 4 rejection.
  /// Interstitials carry their own countdown before the close button appears,
  /// so what the user sees is the same.
  void showInterstitialOnExerciseOpen() {
    if (adsSuppressed) return;
    if (_isAnyFullScreenAdShowing) return;
    if (isUserPremium(_cachedUser)) return;

    if (_lastExerciseAdTime != null &&
        DateTime.now().difference(_lastExerciseAdTime!) < _exerciseAdMinGap) {
      debugPrint('AdManager: skip exercise ad — double-tap guard');
      return;
    }

    _exerciseOpens++;
    final isAdTurn = _exerciseOpens % exerciseAdEveryNOpens == 1;

    if (!isAdTurn) {
      debugPrint(
        'AdManager: exercise open #$_exerciseOpens — no ad this turn',
      );
      // Keep one warm so the turn that IS due doesn't arrive empty-handed.
      loadInterstitialAd();
      return;
    }

    if (_interstitialAd == null) {
      // Give the turn back rather than burning it on an ad that wasn't ready.
      // Otherwise a single slow load pushes the whole cadence out by five
      // opens, and the user sees an ad far more rarely than every fifth time.
      _exerciseOpens--;
      debugPrint('AdManager: exercise ad due but not loaded — turn held');
      loadInterstitialAd();
      return;
    }

    _lastExerciseAdTime = DateTime.now();
    debugPrint('AdManager: exercise open #$_exerciseOpens — SHOWING ad');
    _interstitialAd!.show();
  }

  // ── App Open (cold start only) ────────────────────────────────────────────
  void loadAppOpenAd() {
    // Disabled since the Guideline 4 rejection — see [appOpenAdEnabled]. There
    // is no point paying for the load either: each request spins up a video
    // decoder and a 25 MB buffer pool for an ad that will never be shown.
    if (!appOpenAdEnabled) return;

    // One request at a time. A second concurrent load buys nothing (we can only
    // ever show one ad) and costs a full media pipeline per request.
    if (_isAppOpenLoading || _appOpenAd != null) return;
    _isAppOpenLoading = true;

    AppOpenAd.load(
      adUnitId: appOpenAdUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _isAppOpenLoading = false;
          debugPrint('AdManager: app open ad LOADED');
          // Defensive: if a stale ad somehow survives, release its decoder
          // rather than leaking it.
          _appOpenAd?.dispose();
          _appOpenLoadTime = DateTime.now();
          _appOpenAd = ad;
        },
        onAdFailedToLoad: (error) {
          _isAppOpenLoading = false;
          debugPrint('AdManager: app open ad FAILED to load: $error');
        },
      ),
    );
  }

  bool get _isAdAvailable {
    return _appOpenAd != null &&
        _appOpenLoadTime != null &&
        DateTime.now().difference(_appOpenLoadTime!) < const Duration(hours: 4);
  }

  void showAppOpenAdIfAvailable() {
    if (!appOpenAdEnabled) return; // Guideline 4 — see [appOpenAdEnabled].
    // Cold start only: never show more than once per app launch.
    if (_appOpenShown) return;
    if (adsSuppressed) return;
    if (isUserPremium(_cachedUser)) {
      debugPrint('AdManager: skip app open — user is ad-free');
      return;
    }
    if (_isAnyFullScreenAdShowing) return;
    if (!_isAdAvailable) {
      debugPrint('AdManager: app open ad not available — loading');
      loadAppOpenAd();
      return;
    }

    _appOpenShown = true;
    _appOpenAd!.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        _isShowingAppOpenAd = true;
        debugPrint('AdManager: app open ad SHOWN');
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('AdManager: app open ad failed to SHOW: $error');
        _isShowingAppOpenAd = false;
        ad.dispose();
        _appOpenAd = null;
      },
      onAdDismissedFullScreenContent: (ad) {
        _isShowingAppOpenAd = false;
        ad.dispose();
        _appOpenAd = null;
      },
    );

    _appOpenAd!.show();
  }

  /// Reliable cold-start show. Waits (up to [maxWait]) for the App Open ad to
  /// finish loading, then shows it once.
  ///
  /// Called from main.dart right after the first frame, so it does NOT depend
  /// on the splash screen staying mounted — a signed-in user is redirected off
  /// /splash immediately by the router, which previously cancelled the ad.
  Future<void> showAppOpenAdWhenReady({
    Duration maxWait = const Duration(seconds: 6),
  }) async {
    if (!appOpenAdEnabled) return; // Guideline 4 — see [appOpenAdEnabled].
    if (_appOpenShown || adsSuppressed) return;

    final deadline = DateTime.now().add(maxWait);
    while (!_isAdAvailable && DateTime.now().isBefore(deadline)) {
      // Safe to call every tick: loadAppOpenAd() ignores the call while a
      // request is already in flight. It is here only to recover if the very
      // first load (fired in main.dart) failed outright.
      loadAppOpenAd();
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    showAppOpenAdIfAvailable();
  }
}

class AdNavigationObserver extends NavigatorObserver {
  /// Must match the path registered in the router.
  static const String _exerciseDetailsRoute = '/exercise_details';

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    // Secondary interstitial trigger; the frequency cap means it can't stack
    // with the global-tap trigger. Skips system dialogs / bottom sheets.
    // The exercise screen runs its own count-based cadence
    // (showInterstitialOnExerciseOpen). If the observer also fired here, the
    // time-based cap could put an ad on an open the count meant to leave
    // clean — two rules disagreeing about the same moment.
    if (route.settings.name == _exerciseDetailsRoute) return;

    if (route is MaterialPageRoute || route.settings.name != null) {
      AdManager().maybeShowInterstitialOnInteraction();
    }
  }
}
