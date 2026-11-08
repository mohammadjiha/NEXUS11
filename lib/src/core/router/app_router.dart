import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../../main.dart' as app_main;
import '../../core/utils/role_utils.dart';
import '../../core/utils/subscription_dates.dart';
import '../../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../../features/ai_tracking/presentation/screens/ai_tracking_screen.dart';
import '../../features/app_tour/tour_practice.dart' show tourPracticeRoutine;
import '../../features/auth/presentation/screens/change_password_screen.dart';
import '../../features/auth/presentation/screens/forgot_phone_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/onboarding_gym_screen.dart';
import '../../features/auth/presentation/screens/signup_screen.dart';
import '../../features/auth/presentation/screens/terms_consent_screen.dart';
import '../../features/auth/presentation/screens/verify_phone_2fa_screen.dart';
import '../../features/buddy/presentation/buddy_screen.dart';
import '../../features/coach/presentation/screens/coach_dashboard_screen.dart';
import '../../features/coach/presentation/screens/coach_monitoring_screen.dart';
import '../../features/coach/presentation/screens/coach_notifications_view.dart';
import '../../features/coach/presentation/screens/coach_player_detail_screen.dart';
import '../../features/coach/presentation/screens/coach_templates_screen.dart';
import '../../features/coach/presentation/screens/members_management_screen.dart';
import '../../features/coach/presentation/screens/player_detail_link_screen.dart';
import '../../features/coaching/presentation/screens/chat_link_screen.dart';
import '../../features/device_lock/device_lock_service.dart';
import '../../features/device_lock/device_locked_screen.dart';
import '../../features/feedback/presentation/contact_developer_screen.dart';
import '../../features/feedback/presentation/feedback_screen.dart';
import '../../features/gym/models/exercise_model.dart';
import '../../features/gym/presentation/screens/exercise_details_screen.dart';
import '../../features/library_submissions/presentation/my_submissions_screen.dart';
import '../../features/machines/presentation/gym_machines_screen.dart';
import '../../features/meal_vendors/presentation/screens/meal_market_screen.dart';
import '../../features/meal_vendors/presentation/screens/my_meal_orders_screen.dart';
import '../../features/meal_vendors/presentation/screens/vendor_dashboard_screen.dart';
import '../../features/meal_vendors/presentation/screens/vendor_phone_login_screen.dart';
import '../../features/onboarding/views/onboarding_view.dart';
import '../../features/onboarding/views/splash_screen.dart';
import '../../features/onboarding/views/user_goal_onboarding_screen.dart';
import '../../features/payment/presentation/screens/payment_screen.dart';
import '../../features/plan/presentation/screens/favorites_screen.dart';
import '../../features/player/presentation/screens/player_dashboard_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/profile/presentation/screens/profile_settings_screen.dart';
import '../../features/progress_mirror/mirror_home_screen.dart';
import '../../features/progress_report/progress_report_screen.dart';
import '../../features/smart_workout/models/routine_model.dart';
import '../../features/smart_workout/presentation/screens/active_session_screen.dart';
import '../../features/smart_workout/presentation/screens/exercise_selection_screen.dart';
import '../../features/smart_workout/presentation/screens/quick_log_screen.dart';
import '../../features/smart_workout/presentation/screens/routine_overview_screen.dart';
import '../../features/spotter/spot_chat_screen.dart';
import '../../features/spotter/spotter_widgets.dart';
import '../../features/super_admin/presentation/shell/super_admin_shell.dart';
import '../../features/support/support_chat.dart';
import '../../features/trial/data/trial_service.dart';
import '../../features/trial/domain/trial_info.dart';
import '../../features/trial/presentation/trial_expired_screen.dart';
import '../../features/trial/presentation/trial_request_screen.dart';
import '../../features/trial/presentation/trial_status_screen.dart';
import '../../features/user/models/user_model.dart';
import '../../features/user/presentation/screens/account_frozen_screen.dart';
import '../../features/user/presentation/screens/account_suspended_screen.dart';
import '../../features/user/presentation/screens/force_update_screen.dart';
import '../../features/user/presentation/screens/gym_inactive_screen.dart';
import '../../features/user/presentation/screens/maintenance_screen.dart';
import '../../features/user/presentation/screens/subscription_expired_screen.dart';
import '../data/session_repository.dart';
import '../services/ad_manager.dart';
import '../services/device_id_service.dart';
import '../services/force_update_service.dart';
import '../services/maintenance_gate.dart';

part 'app_router/auth_change_notifier.dart';
part 'app_router/router_recovery_screen.dart';

final appRouter = GoRouter(
  initialLocation: '/splash',
  refreshListenable: _authNotifier,
  observers: [AdNavigationObserver()],
  // ── The phone-verification hand-back never becomes a navigation ───────────
  //
  // THIS IS THE FIX FOR THE PASSWORD-RESET DEAD END, AND WHY IT IS HERE.
  //
  // When iOS cannot verify the app by silent push, Firebase opens reCAPTCHA
  // in a browser sheet and the browser hands control back through a URL such
  // as  com.googleusercontent.apps.…://firebaseauth/link?deep_link_id=…
  // Firebase Auth consumes that URL natively — that is how the SMS gets sent.
  // But Flutter's deep linking (on by default since Flutter 3.27, and this
  // Info.plist does not turn it off) ALSO pushes it into this router as if
  // the user had navigated there.
  //
  // What that used to do, traced against go_router 17.2.3's own source:
  //
  //  1. The top-level redirect runs for unmatched locations too, and receives
  //     `matchedLocation` = matchList.uri.PATH — go_router strips the scheme
  //     and host before redirect ever sees it (buildTopLevelGoRouterState).
  //     So redirect saw "/link", and _rememberLocation stored it as the
  //     "last good location", overwriting /forgot_phone. Its guard
  //     `if (!loc.startsWith('/'))` was written for a scheme it never gets.
  //  2. errorBuilder showed the hand-off screen and bounced to that last
  //     good location — "/link" — which is itself unmatched.
  //  3. The bounce landed back in errorBuilder. The second bounce produced an
  //     identical configuration, so the delegate did not rebuild at all, and
  //     the screen froze. Meanwhile the forgot-password screen had been
  //     disposed, so when `codeSent` fired it hit `if (!mounted) return`.
  //
  // The player sat on "تعذر التحقق من هذا الجهاز" (1.3.x) or on a spinner
  // promising to take them back (1.4.0+14) indefinitely, with the SMS already
  // on their phone and nowhere to type it. Changing that screen's words, as
  // 1.4.0+14 did, changed nothing about where it went.
  //
  // Blocking here removes the whole chain rather than repairing a link of it.
  // Block.stop() makes the parser return routerDelegate.currentConfiguration
  // unchanged: nothing is disposed, nothing is rebuilt, the legacy redirect
  // below never runs, and the screen that asked for the code is still mounted
  // when `codeSent` arrives — the same path as a device that never needed the
  // browser. It covers every caller of verifyPhoneNumber at once.
  //
  // Which of them were actually broken, per a simulation of this router
  // against go_router 17.2.3's parser (not assumed): password reset and the
  // phone change in profile settings were; the login 2FA screen was not. A
  // signed-in user awaiting 2FA is caught by the blocking chain below, which
  // redirects any location — the callback included — to /phone_2fa, which is
  // where they already were, so nothing rebuilt. Password reset has no such
  // rule (the user is signed out) and profile settings is not blocked, so
  // both fell through to errorBuilder and froze.
  //
  // Only UNMATCHED external locations are stopped. A deep link that resolves
  // to a real route has no error and is allowed through untouched.
  onEnter: (_, _, next, _) =>
      (next.error != null && _isExternalCallback(next.uri))
          ? const Block.stop()
          : const Allow(),
  // Catches any location GoRouter can't match — most commonly a native
  // auth-verification redirect leaking into app navigation (e.g. Firebase
  // Phone Auth's reCAPTCHA/App-Check fallback handing control back to the
  // app via an intent whose data URL becomes the "initial route"). Without
  // this, GoRouter shows its raw default error page, which displays the
  // entire incoming URL as visible text — including a one-time reCAPTCHA
  // token. Instead, silently bounce back into the app; the redirect logic
  // above will route the user to wherever they actually belong.
  errorBuilder: (context, state) {
    // Specifically recognize the Firebase Phone Auth verification redirect
    // (reCAPTCHA/App-Check fallback) rather than treating every unmatched
    // location the same way. This is the case most likely to strand a user
    // mid-flow (e.g. on the forgot-password-via-phone screen) with zero
    // feedback — most commonly on iOS, where phone auth always falls back to
    // this web-based challenge unless Firebase's APNs silent-push
    // verification is configured (Push Notifications capability + an APNs
    // key uploaded in Firebase Console — the iOS equivalent of the Android
    // SHA-fingerprint/Play Integrity setup).
    final isAuthRedirectLeak = _isExternalCallback(state.uri);

    // Scheme and path only — the query string of a verification callback
    // carries a one-time token, which is why this screen never prints the
    // raw URL. Without this line an unrecognised callback leaves no trace at
    // all to debug from, which is how the phone-reset dead end went two
    // sessions without an explanation.
    assert(() {
      debugPrint(
        'Router: unmatched location scheme="${state.uri.scheme}" '
        'path="${state.uri.path}" external=$isAuthRedirectLeak',
      );
      return true;
    }());

    if (isAuthRedirectLeak) {
      // Return to the screen the user was on — NOT /splash. This is the
      // reCAPTCHA hop coming back from the browser mid-flow (e.g. an admin
      // adding a player); restarting the app from scratch here is what made
      // the OTP step impossible to finish.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.delayed(const Duration(milliseconds: 600));
        if (context.mounted) context.go(_lastGoodLocation);
      });
      // NOT an error screen — and, since onEnter, almost never reached.
      //
      // onEnter stops external callbacks before they navigate, by returning
      // the current configuration unchanged. The one case it cannot cover is
      // a cold start: the app LAUNCHED by the callback URL, with no current
      // configuration to return to, so go_router surfaces the block as an
      // error. Here that means _lastGoodLocation is still '/splash', and this
      // screen hands over to a normal start-up.
      //
      // So the copy promises nothing about where it goes. 1.4.0+14 said
      // "تم التحقق. جارٍ إعادتك لإدخال الرمز…" and claimed in this comment that
      // the OTP step reappeared after ~600ms. It did not: the bounce target
      // had been overwritten with the callback's own path, and this screen
      // froze. The claim was written without tracing where the bounce went.
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation(Color(0xFFF97316)),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  L.t('Taking you back…', 'جارٍ إعادتك…'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Escape hatch. This screen used to be a bare spinner that silently bounced
    // to /splash — if the redirect logic ever disagreed with itself, the user
    // was stranded here with no way out but reinstalling. Now the bounce is
    // delayed a few seconds and a sign-out button is always offered, so the
    // user can always get back to the login screen and try another account.
    return const _RouterRecoveryScreen();
  },
  redirect: (context, state) {
    final loc = state.matchedLocation;
    // A phone-code session found anywhere but its own screen was abandoned
    // half-way (back button, killed app, a link): it is not a sign-in.
    // See _AuthChangeNotifier.beginAuthFlow.
    if (_authNotifier.authFlowPending && !_phoneAuthFlowPaths.contains(loc)) {
      _authNotifier._abandonAuthFlow();
    }
    final isAuthenticated = _authNotifier.isAuthenticated;
    final mustChangePassword = _authNotifier.mustChangePassword;

    // Remember where the user actually was, so a hijacked navigation can put
    // them back instead of dumping them at the splash screen. See
    // _lastGoodLocation's declaration for why this matters.
    //
    // ONLY WHEN THIS LOCATION IS A REAL ROUTE.
    //
    // go_router runs this redirect for unmatched locations as well, and hands
    // it `state.error` set and a path-only `matchedLocation`. Storing that
    // path is what turned every unmatched location into its own return
    // target: errorBuilder then bounced to a place that could not be shown,
    // and landed back in errorBuilder. onEnter above now stops external
    // callbacks before they get here; this line is the second lock, for any
    // unmatched location that is NOT a callback — a mistyped route in code, a
    // link nobody anticipated. A return target must be somewhere that exists.
    if (state.error == null) _rememberLocation(loc);

    // ── -1. Mandatory app update — overrides everything, even auth state ──────
    // Checked once at startup (main.dart) against 'min_supported_version' in
    // Remote Config. No route (including login/onboarding) is reachable while
    // this is true; the user's only path out is /force_update.
    if (ForceUpdateGate.required && loc != '/force_update') {
      return '/force_update';
    }

    // ── ForgotPhoneScreen manages its own internal steps (phone → OTP → new
    // password) entirely by itself, without ever calling GoRouter to
    // navigate. Its OTP step calls FirebaseAuth.signInWithCredential() to
    // verify the code, which makes `isAuthenticated` true for a moment
    // before the password is actually reset — briefly signed in as whatever
    // account owns that phone number. None of the account-state guards below
    // (temp password, suspended, frozen, subscription expired, gym inactive,
    // needsPhone2FA) were written with this screen in mind, so without this
    // exception any of them can yank the user away from /forgot_phone
    // mid-flow with zero warning if that account happens to have one of
    // those flags set. The screen's own _resetPassword() explicitly
    // context.go()'s to /login once the flow is genuinely done.
    if (loc == '/forgot_phone') {
      return null;
    }
    // Same reason for the kitchen's phone sign-in: signInWithCredential makes
    // the user authenticated before the screen has checked the number really
    // belongs to a kitchen. The screen go()'s to /vendor itself once it has.
    if (loc == '/vendor_login') {
      return null;
    }
    // And the sign-up wizard. Its first step creates the Firebase account —
    // signed in from then on — but users/{uid} only exists once the email is
    // verified (step 3), and the gym (with the role it confirms) comes after
    // that (step 4). Judged half-way, the account looked like one without
    // consent: the consent gate pulled every new member off the wizard right
    // after step 1, onto a screen whose «agree» cannot be saved with no
    // document to save it on; and once the role arrived in step 3, the rule
    // for signed-in users on an auth path sent them home before the gym step.
    // The wizard go()'s to /dashboard itself at the end, and every gate
    // applies from there.
    if (loc == '/signup') {
      return null;
    }
    // And the trial request, for the same reason as /vendor_login: the SMS
    // code signs the person in before their request exists, and with no
    // account behind them the gates below would send them to the waiting
    // screen mid-form. The screen go()'s to /trial_status itself once sent.
    if (loc == '/trial_request') {
      return null;
    }

    // The email sign-in has not finished its own checks yet (gym, gym open).
    // Hold the user on /login until it has — every gate below, and the
    // rule that sends a signed-in user home, would otherwise judge an
    // account that may be signed straight back out. See signInInProgress.
    //
    // NOT keyed on loc == '/login'. The login form is PUSHED over
    // /onboarding_gym, and go_router's push keeps the match list's uri — so
    // the redirect re-run by a refresh sees '/onboarding_gym', not '/login'.
    // Keyed on '/login', this hold never applied on the real path: the
    // document arrived, armed the OTP, and the user was sent to /phone_2fa
    // (and an SMS) before the gym check had a chance to refuse them.
    if (isAuthenticated && _authNotifier.signInInProgress) {
      return null;
    }

    // NOTE on 0/0a/0b/0b2 below: these are UX-only — they make the blocked
    // state feel instant and give the player a dedicated screen instead of a
    // wall of permission-denied errors. None of them are the real security
    // boundary; a modified client could skip straight past this redirect()
    // entirely. The actual enforcement is firestore.rules' accountUsable(),
    // which independently blocks read/write on every player-feature
    // subcollection server-side whenever isActive/isFrozen/subscriptionEnd
    // says the account isn't usable, regardless of what this router does.

    // ── 0. BLOCKING STATES — one chain, one winner ────────────────────────────
    //
    // WHY THIS IS AN IF/ELSE CHAIN AND NOT EIGHT SEPARATE RULES
    // ─────────────────────────────────────────────────────────
    // Each of these used to be its own rule shaped like:
    //
    //     if (condition && loc != myScreen) return myScreen;
    //
    // which is correct in isolation and broken together. The check excuses
    // the rule's OWN screen but does nothing about the rules BELOW it, so a
    // player parked on /gym_inactive still fell through to the suspended
    // check, got sent to /account_suspended, and was sent straight back by
    // the gym check. GoRouter gives up on a loop like that and hands control
    // to errorBuilder — the "جارٍ إعادة توجيهك…" spinner.
    //
    // Replaying every rule over every combination of the eight flags, eight
    // roles and thirty-six routes found thirty distinct loops of this shape,
    // covering 84,624 state/route pairs; 11,760 of them need no pending app
    // update to happen. Any account with two problems at once — expired and
    // frozen, gym closed and suspended, terms not accepted and subscription
    // lapsed — was one of them. So was every single user the moment
    // min_supported_version is raised, because /force_update excused only
    // itself too and the terms check below it would bounce them out of it.
    //
    // The 0-PRE comment that used to sit here described exactly this deadlock
    // and fixed it for /phone_2fa alone, by collapsing that one rule into a
    // single early return. This is that same fix applied to all of them: the
    // chain picks at most ONE destination, and if the player is already there
    // it returns null and stops. Two states cannot argue, because the second
    // one is never consulted.
    //
    // Order is priority, and it preserves what the separate rules worked out
    // to: a pending app update outranks everything; a temporary password
    // outranks the account's state (it was the !mustChangePassword guard
    // repeated on every rule); identity (2FA) is proven before the account is
    // judged; consent comes last.
    String? blocked;
    if (ForceUpdateGate.required) {
      blocked = '/force_update';
    } else if (isAuthenticated &&
        MaintenanceGate.on &&
        !AppRole.isSuperAdmin(_authNotifier.role)) {
      // Everyone but the super admin, who has to be able to switch it off.
      blocked = '/maintenance';
    } else if (isAuthenticated && _authNotifier.deviceLocked) {
      // Before everything about the account: this phone isn't the one it's
      // bound to, so nothing else — not even the 2FA code — happens here.
      blocked = '/device_locked';
    } else if (isAuthenticated && mustChangePassword) {
      blocked = '/change_password';
    } else if (isAuthenticated && _authNotifier.needsPhone2FA) {
      blocked = '/phone_2fa';
    } else if (isAuthenticated && _authNotifier.needsTrialStatus) {
      // A requester: they reach their own request and nothing else, until
      // a super admin's approval creates their account.
      blocked = '/trial_status';
    } else if (isAuthenticated && _authNotifier.gymInactive) {
      blocked = '/gym_inactive';
    } else if (isAuthenticated && _authNotifier.userSuspended) {
      blocked = '/account_suspended';
    } else if (isAuthenticated && _authNotifier.userFrozen) {
      blocked = '/account_frozen';
    } else if (isAuthenticated &&
        _authNotifier.isTrialAccount &&
        (_authNotifier.trialEnded || _authNotifier.subscriptionExpired)) {
      blocked = '/trial_expired';
    } else if (isAuthenticated && _authNotifier.subscriptionExpired) {
      blocked = '/subscription_expired';
    } else if (isAuthenticated &&
        // Gated on userDocLoaded, NOT on `role != null`. The role is restored
        // from SharedPreferences before the app has spoken to Firestore at
        // all, so it is set on the very first frame while termsAccepted is
        // still its default false — which sent every returning user to the
        // consent screen and then bounced them home. userDocLoaded is only
        // ever set by the snapshot itself, so a cache cannot satisfy it.
        _authNotifier.userDocLoaded &&
        // And only once there IS a document: consent is recorded on it, and
        // with none the screen's «agree» is refused (creating users/{uid}
        // needs the email and role the sign-up writes).
        _authNotifier.userDocExists &&
        // A kitchen is not a gym member and never sees this screen.
        //
        // /terms_consent presents the membership terms a player agrees to
        // when they join a club. A vendor account has no gymId at all — by
        // design, so isSameGym() can never return true for it — so that text
        // describes a contract it is not party to and cannot meaningfully
        // accept. Without this the consent gate traps every kitchen on a page
        // about somebody else's agreement, with no way past it to the
        // dashboard they signed in for.
        //
        // createMealVendor also writes termsAccepted: true on new vendor
        // documents. This clause is what covers the ones created before that
        // change, which would otherwise need a migration to unstick.
        !AppRole.isVendor(_authNotifier.role) &&
        !_authNotifier.termsAccepted) {
      blocked = '/terms_consent';
    }

    if (blocked != null) {
      return loc == blocked ? null : blocked;
    }

    // ── 0c. Nothing blocks any more — let the player off the block screen ─────
    // Unfrozen, renewed, terms accepted, password changed, update installed.
    // Without this they sit on a screen describing a problem they no longer
    // have. Unauthenticated visitors fall through to rule 2 instead, which
    // already sends them to /onboarding.
    const blockScreens = {
      '/force_update',
      '/maintenance',
      '/device_locked',
      '/change_password',
      '/phone_2fa',
      '/gym_inactive',
      '/account_suspended',
      '/account_frozen',
      '/subscription_expired',
      '/terms_consent',
      '/trial_status',
      '/trial_expired',
    };
    if (isAuthenticated && blockScreens.contains(loc)) {
      // Never guess while the answer is still loading: the flags above all
      // default to "fine" before the user document arrives, so leaving early
      // here would flash the player off a screen they do belong on.
      //
      // userDocLoaded is the only wait. Waiting on `role != null` as well
      // would strand an account whose document simply has no role field:
      // _role and _userDocLoaded are assigned from the same snapshot, role
      // first, so once the document has answered the role is as known as it
      // is ever going to be. homeRouteForCurrentRole already treats an
      // unknown role as a player and sends them to /dashboard.
      if (!_authNotifier.userDocLoaded) return null;
      return homeRouteForCurrentRole();
    }

    // ── 2. Unauthenticated trying to access a protected path ─────────────────
    if (!isAuthenticated && _protectedPaths.contains(loc)) {
      return '/onboarding';
    }

    // ── 3. Authenticated (password OK) on an auth/onboarding path ────────────
    if (isAuthenticated && !mustChangePassword && _authPaths.contains(loc)) {
      final role = _authNotifier.role?.toLowerCase();
      // Wait for the role — and, coming from /login, for the user document
      // itself. A fresh sign-in has no cached role, but the role is not the
      // only thing that document carries: it is what arms the phone OTP, the
      // temporary password and the consent screen above. Sending the user on
      // before it lands showed the home screen for a frame before those gates
      // caught up. (From /splash a cached role is still enough, so relaunches
      // stay instant; the cached flags in the constructor cover that path.)
      // Once the document HAS answered, a missing role is just a player —
      // homeRouteForCurrentRole sends an unknown role to /dashboard — instead
      // of waiting on /login forever.
      if (!_authNotifier.userDocLoaded) {
        // Same go_router push caveat: a fresh sign-in may be judged on
        // '/onboarding_gym'. Only /splash may trust a cached role.
        if (role == null || loc != '/splash') return null;
      } else if (!_authNotifier.userDocExists) {
        // Signed in, but there is no account behind it — a half-made sign-up
        // or a phone number nobody registered. Never a home screen.
        return null;
      }

      // homeRouteForCurrentRole, not a copy of it. This used to repeat the
      // role switch inline — without the vendor branch, which was added to
      // homeRouteForCurrentRole only — so a kitchen signing in was sent to
      // /dashboard and landed on the PLAYER home screen.
      return homeRouteForCurrentRole();
    }

    if (isAuthenticated && loc == '/dashboard') {
      final role = _authNotifier.role?.toLowerCase();
      if (AppRole.isSuperAdmin(role)) return '/super_admin';
      // The net under every other path to /dashboard. Three screens send a
      // freshly signed-in user there directly — change_password_screen after
      // the forced first-login change (which is exactly a new kitchen's first
      // path), and login_screen's own role switch twice — and none of them
      // knows about kitchens. Catching it here covers all three and any
      // future one, instead of patching each caller.
      if (AppRole.isVendor(role)) return '/vendor';
      if (role == AppRole.admin || role == AppRole.owner || role == AppRole.gymAdmin) {
        return '/admin';
      }
      if (AppRole.isPrivileged(role)) {
        return '/coach_dashboard';
      }
    }

    // ── 3.5. /admin is gym-admin-level only (admin/owner/gym_admin).
    // _protectedPaths above only checks "is signed in" for this route, with
    // no role check — AdminDashboardScreen enforces the real role gate
    // itself (and bounces anyone else straight back to /dashboard), and
    // Firestore rules protect the actual admin data either way. But that
    // means a coach — who sees an "open admin dashboard" shortcut on their
    // own dashboard just from AppRole.isPrivileged() including coach —
    // briefly mounts AdminDashboardScreen only to be kicked out of it a
    // moment later. Catch it here too so the wrong screen never builds.
    if (isAuthenticated && !mustChangePassword && loc == '/admin') {
      final role = _authNotifier.role?.toLowerCase();
      if (!AppRole.isAdminLevel(role)) {
        if (AppRole.isSuperAdmin(role)) return '/super_admin';
        if (AppRole.isPrivileged(role)) return '/coach_dashboard';
        return '/dashboard';
      }
    }

    return null; // no redirect needed
  },
  routes: [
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
          _buildPageWithFastFade(state, const VerifyPhone2FAScreen()),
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
  ],
);
