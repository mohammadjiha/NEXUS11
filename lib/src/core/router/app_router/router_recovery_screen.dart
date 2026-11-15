part of '../app_router.dart';

final _authNotifier = _AuthChangeNotifier();

// ── Package-level 2FA helpers (used by LoginScreen & VerifyPhone2FAScreen) ──

/// Arm the 2FA trigger — call this immediately before signIn().
void prepareLogin2FA() => _authNotifier.prepareFreshLogin();

/// True when a fresh login is waiting for phone OTP confirmation.
bool get isLogin2FAPending => _authNotifier.needsPhone2FA;

/// The login screen's sign-in call has finished (success or failure).
void finishSignInAttempt() => _authNotifier.finishSignInAttempt();

/// Call right before a phone-code screen (/forgot_phone, /vendor_login,
/// /trial_request) checks the SMS code — see _AuthChangeNotifier.beginAuthFlow.
void beginPhoneAuthFlow() => _authNotifier.beginAuthFlow();

/// The phone-code flow is over: its session was signed out, or it is now a
/// real sign-in (a confirmed kitchen, a sent trial request).
void endPhoneAuthFlow() => _authNotifier.endAuthFlow();

/// True while a phone-code screen's own sign-in is still unfinished.
bool get isPhoneAuthFlowPending => _authNotifier.authFlowPending;

/// Mark 2FA as complete — router will then allow navigation to dashboard.
void completeLogin2FA({SignInMethod? method}) =>
    _authNotifier.markPhone2FADone(method: method);

/// Mark the required password change as complete before navigating to OTP.
void completeRequiredPasswordChange() => _authNotifier.markPasswordChangeDone();

/// Current role from the auth notifier (used by VerifyPhone2FAScreen).
String? getAuthRole() => _authNotifier.role;

/// Mark legal consent as accepted — call right after writing termsAccepted to
/// Firestore so the router immediately lets the user through.
void completeTermsConsent() => _authNotifier.markTermsAccepted();

/// The role-appropriate home route (used after consent is accepted).
String homeRouteForCurrentRole() {
  final role = _authNotifier.role?.toLowerCase();
  if (AppRole.isSuperAdmin(role)) return '/super_admin';
  // Before the fallthrough, not after. An unknown role lands on /dashboard,
  // and the player dashboard reads the gym the user belongs to — which a
  // kitchen does not have. It would not have been a permission error so much
  // as a screen quietly querying nothing, forever.
  if (AppRole.isVendor(role)) return '/vendor';
  if (role == AppRole.admin || role == AppRole.owner || role == AppRole.gymAdmin) {
    return '/admin';
  }
  return AppRole.isPrivileged(role) ? '/coach_dashboard' : '/dashboard';
}

/// المسارات المحمية — تتطلب تسجيل الدخول
const _protectedPaths = {
  '/dashboard',
  '/coach_dashboard',
  '/super_admin',
  '/admin',
  '/vendor',
  // Ordering food is done AS somebody: the screen reads the player's own
  // calorie target and copies their name, phone and address onto the order.
  '/meal_market',
  // Somebody's own order history, and the screen where they confirm or
  // dispute a delivery. The query is `where uid == me` — signed out there is
  // no "me", and the stream would come back empty rather than refused.
  '/my_meal_orders',
  '/subscription_expired',
  '/account_suspended',
  '/account_frozen',
  '/gym_inactive',
  '/change_password',
  '/device_locked',
  '/trial_status',
  '/trial_start',
  '/trial_expired',
  '/maintenance',
};

/// Screens whose SMS code signs the user in before the flow is finished.
const _phoneAuthFlowPaths = {'/forgot_phone', '/vendor_login', '/trial_request'};

/// المسارات التي يجب تجاوزها إذا كان المستخدم مسجّلاً
const _authPaths = {'/splash', '/onboarding', '/onboarding_gym', '/login', '/signup'};

CustomTransitionPage<T> _buildPageWithFastFade<T>(
  GoRouterState state,
  Widget child,
) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    // Naming the page is what makes it visible to AdNavigationObserver.
    //
    // Every route in this app is page-based (CustomTransitionPage), so the
    // route Flutter creates is NOT a MaterialPageRoute, and `route.settings`
    // is this Page — whose `name` defaults to null. The observer's check
    // (`route is MaterialPageRoute || route.settings.name != null`) therefore
    // failed on BOTH arms, and not one of the app's ~77 context.push/go
    // navigations ever triggered an interstitial. Only the older
    // Navigator.push(MaterialPageRoute(...)) call sites did, which is why ads
    // appeared in some corners of the app and never in others.
    name: state.fullPath ?? state.uri.path,
    child: child,
    // A gentle fade + slight rise with an ease-out curve. Feels premium and
    // smooth, and the short motion hides the first build frame so transitions
    // never look like they "hang" or stutter.
    transitionDuration: const Duration(milliseconds: 260),
    reverseTransitionDuration: const Duration(milliseconds: 210),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.035),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// The last route the user was genuinely on.
///
/// Firebase Phone Auth verifies the app via Play Integrity; when that isn't
/// available it falls back to a **web reCAPTCHA challenge**, which opens a
/// browser and hands control back through a deep link the app doesn't
/// recognise. GoRouter can't match it, so errorBuilder runs — and it used to
/// dump the user at /splash.
///
/// That is what breaks "add a player": the OTP is sent successfully, but the
/// return trip from the browser throws the admin/coach out of the add-player
/// screen before they can type the code, so the flow can never complete.
///
/// Sending them back here instead keeps them on (or next to) the screen they
/// were using. It doesn't restore an open dialog's contents — only fixing the
/// SHA-256 / Play Integrity setup removes the browser hop entirely — but it
/// turns "kicked to the start of the app" into "still where I was".
String _lastGoodLocation = '/splash';

/// Locations that are the *result* of an auth round-trip rather than somewhere
/// the user chose to be. Never remembered as a return target.
bool _isAuthRoundTripUrl(String s) =>
    s.contains('firebaseauth') ||
    s.contains('authType=verifyApp') ||
    s.contains('recaptcha') ||
    s.startsWith('com.googleusercontent.apps.');

/// Whether [s] is something outside the app handing control back, rather than
/// a route inside it.
///
/// WHY NOT JUST [_isAuthRoundTripUrl]
/// ──────────────────────────────────
/// That function lists four things a Firebase callback has looked like. A
/// callback that matches none of them — a different scheme, a renamed path,
/// a provider that changes its URL format — used to fall through to the
/// recovery screen, which is the "جارٍ إعادة توجيهك…" spinner a player hits
/// after entering their phone number to reset a password. From the outside
/// it reads as the app breaking at the exact moment they asked for help
/// getting back in.
///
/// _rememberLocation has always had the right test one line away: a location
/// that does not start with '/' is a custom-scheme callback, not a route.
/// Every route in this file is '/'-rooted, and a URI with a scheme cannot be
/// one, so anything carrying a scheme came from outside and belongs back
/// wherever the user was — no list to keep up to date.
///
/// An unmatched location that IS '/'-rooted is a genuine bad route and still
/// gets the recovery screen, which is what that screen is for.
/// ADDENDUM — THE "FIFTH SHAPE" WAS OUR OWN BOUNCE (corrected in 1.4.0+15)
/// ────────────────────────────────────────────────────────────────────────
/// A screenshot from 1.3.1 on iPhone showed the player on
/// _RouterRecoveryScreen — the branch taken when this function returns FALSE
/// — and that was read as Firebase handing back a '/'-rooted URL of some new
/// shape. It was not. Traced against go_router 17.2.3's source:
///
///   the callback arrived WITH its scheme → this returned true → the
///   hand-off screen bounced to _lastGoodLocation → which the redirect had
///   just overwritten with the callback's bare PATH, "/link" (go_router
///   gives the redirect uri.path, not the full URI) → so the bounce went to
///   a scheme-less "/link" → which this function could not recognise → the
///   recovery screen.
///
/// The '/'-rooted location was the app navigating to itself. The in-flight
/// window below was added to catch it, and it did — by turning the recovery
/// screen into the hand-off screen, bouncing to "/link" for two minutes.
/// The real fixes are in onEnter (callbacks never navigate) and in the
/// redirect (unmatched locations are never remembered).
///
/// The window is kept, because it is still right on its own terms: while a
/// phone verification is in the air, an unmatched location is overwhelmingly
/// the browser coming back, and onEnter now answers that by staying put. It
/// also covers platforms that deliver the callback without its scheme.
bool _isExternalCallback(Uri uri) {
  if (uri.hasScheme) return true;
  final s = uri.toString();
  if (!s.startsWith('/') || _isAuthRoundTripUrl(s)) return true;
  return PendingPhoneVerification.inFlight;
}

void _rememberLocation(String loc) {
  if (!loc.startsWith('/')) return; // custom-scheme callback, not a route
  if (_isAuthRoundTripUrl(loc)) return;
  // Transient screens are poor return targets — bouncing back to a splash or
  // an error screen would just restart the loop.
  const transient = {'/splash', '/force_update'};
  if (transient.contains(loc)) return;
  _lastGoodLocation = loc;
}

/// Shown by [GoRouter.errorBuilder] when a location can't be matched.
///
/// Deliberately not a bare spinner: this screen is the last line of defence
/// when routing goes wrong (an unmatched deep link, or — as happened with an
/// account that had both 2FA pending and an expired subscription — a redirect
/// loop). It auto-recovers by bouncing back into the app, but always offers a
/// sign-out button so a user can never be permanently stranded here.
class _RouterRecoveryScreen extends StatefulWidget {
  const _RouterRecoveryScreen();

  @override
  State<_RouterRecoveryScreen> createState() => _RouterRecoveryScreenState();
}

class _RouterRecoveryScreenState extends State<_RouterRecoveryScreen> {
  Timer? _bounceTimer;
  bool _signingOut = false;

  @override
  void initState() {
    super.initState();
    // Delayed (not immediate) so the sign-out button below is actually
    // tappable before the app tries to route itself back out of here.
    _bounceTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) context.go(_lastGoodLocation);
    });
  }

  @override
  void dispose() {
    _bounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _signOut() async {
    if (_signingOut) return;
    setState(() => _signingOut = true);
    _bounceTimer?.cancel();
    try {
      await SessionRepository.instance.signOut();
    } catch (caught) {
      logIgnoredError(caught, 'core.router_recovery_screen');
      // Ignore — the goal is to get the user out, not to report failures.
    }
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: Hp.ink),
              const SizedBox(height: 28),
              Text(
                L.t('Redirecting you…', 'جارٍ إعادة توجيهك…'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Hp.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                L.t('If the screen stays like this, sign out and try again.', 'إذا بقيت الشاشة كما هي، سجّل الخروج وجرّب مرة أخرى.'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  color: Hp.muted,
                ),
              ),
              const SizedBox(height: 24),
              TextButton(
                onPressed: _signingOut ? null : _signOut,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFA4D5E),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
                child: Text(
                  _signingOut ? L.t('Signing out…', 'جارٍ تسجيل الخروج…') : L.t('Sign out', 'تسجيل الخروج'),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
