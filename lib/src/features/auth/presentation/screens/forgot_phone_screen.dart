import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/router/app_router.dart'
    show beginPhoneAuthFlow, endPhoneAuthFlow;
import '../../../../core/services/device_id_service.dart';
import '../../../../core/utils/otp_rate_limiter.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../data/auth_repository.dart';

enum _Step { phone, otp, newPassword }

/// REDESIGN NOTE — restyled only. Every branch of _sendOtp / _verifyOtp /
/// _resetPassword, the rate limiter, the device-id rebind, the error mappers
/// and the AppBar's three-way back logic are byte-for-byte unchanged. What
/// moved: the black button and black focus ring became #F97316, the fields
/// picked up the pill/rounded look of the login screen, and the three steps
/// now show a progress bar — which only reads the existing `_step`.

class ForgotPhoneScreen extends ConsumerStatefulWidget {
  const ForgotPhoneScreen({super.key});

  @override
  ConsumerState<ForgotPhoneScreen> createState() => _ForgotPhoneScreenState();
}

/// The phone verification in flight, held OUTSIDE any widget.
///
/// WHY THIS IS NOT STATE ON THE SCREEN
/// ───────────────────────────────────
/// On iOS, Firebase phone auth opens a reCAPTCHA page in a browser and hands
/// control back through a URL. GoRouter does not match that URL, the error
/// route replaces this screen, and the State object — with `_verificationId`
/// and `_step` inside it — is disposed. When the router bounces back, a FRESH
/// screen is built at step one.
///
/// So the SMS arrives and the app is asking for the phone number again, with
/// nowhere to type the code. From the outside the app looks like it broke at
/// the exact moment somebody asked for help getting back in.
///
/// Keeping it here means the round-trip cannot erase it, whatever the router
/// does with the callback URL and whatever shape that URL takes next year.
class PendingPhoneVerification {
  PendingPhoneVerification._();

  static String? verificationId;
  static int? resendToken;
  static String phone = '';

  /// When the browser hop could still hand control back.
  ///
  /// WHY A DEADLINE AND NOT A BOOLEAN
  /// ────────────────────────────────
  /// This exists so app_router can tell a returning reCAPTCHA callback from a
  /// genuinely bad route. As a plain bool it was raised before
  /// `verifyPhoneNumber` and lowered again inside `codeSent` — and that is one
  /// step too early. The iOS order is: the player solves reCAPTCHA in the
  /// browser → Firebase accepts the token → the SMS request goes out →
  /// `codeSent` fires → and only THEN does the browser close and hand the URL
  /// back to the app. The flag was already false by the time the thing it was
  /// meant to identify arrived, so the callback fell through to the router's
  /// recovery screen — the "جارٍ إعادة توجيهك…" spinner.
  ///
  /// A deadline cannot be lowered too early by a callback firing out of the
  /// order someone assumed. Two minutes is longer than any hop and short
  /// enough that a genuinely broken route a minute later still gets the
  /// recovery screen it deserves.
  static DateTime? _hopDeadline;

  /// True while a browser hand-back is still plausible.
  static bool get inFlight =>
      _hopDeadline != null && DateTime.now().isBefore(_hopDeadline!);

  /// Call immediately before anything that may open the browser.
  static void expectHop() =>
      _hopDeadline = DateTime.now().add(const Duration(minutes: 2));

  static bool get hasCode =>
      (verificationId ?? '').isNotEmpty;

  static void clear() {
    verificationId = null;
    resendToken = null;
    phone = '';
    _hopDeadline = null;
  }
}

class _ForgotPhoneScreenState extends ConsumerState<ForgotPhoneScreen> {
  final _phoneController    = TextEditingController();
  final _otpController      = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController  = TextEditingController();

  _Step   _step          = _Step.phone;

  @override
  void initState() {
    super.initState();
    // Resume, do not restart. A verification already in flight means the
    // browser hop happened and the SMS is either here or on its way — asking
    // for the phone number again is the failure this holder exists to stop.
    if (PendingPhoneVerification.hasCode) {
      _step = _Step.otp;
      _phoneController.text = PendingPhoneVerification.phone;
    }
  }
  bool    _isLoading     = false;
  String? _error;

  // Proxied onto PendingPhoneVerification so a browser round-trip cannot
  // take them with it. The local names stay so every call site reads the same.
  String? get _verificationId => PendingPhoneVerification.verificationId;
  set _verificationId(String? v) => PendingPhoneVerification.verificationId = v;
  int? get _resendToken => PendingPhoneVerification.resendToken;
  set _resendToken(int? v) => PendingPhoneVerification.resendToken = v;

  Timer? _resendTimer;
  int    _resendSeconds = 0;

  bool _showPassword = false;
  bool _showConfirm  = false;

  @override
  void dispose() {
    _phoneController.dispose();
    _otpController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------


  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      setState(() {
        _resendSeconds--;
        if (_resendSeconds <= 0) t.cancel();
      });
    });
  }

  String _functionError(FirebaseFunctionsException e) {
    switch (e.code) {
      // The number found an account, but that account's Auth record is gone
      // — see _authUpdateError in functions/index.js. Distinct from
      // 'not-found' below, which means the number matched nothing at all:
      // one is "we don't know you", the other is "we know you and something
      // is broken on our side". Telling the player the first when it is the
      // second sends them off to re-check a phone number that was correct.
      case 'data-loss':
        return 'auth_account_missing'.tr(context);
      case 'not-found':
        return 'no_account_for_number'.tr(context);
      case 'unauthenticated':
      case 'failed-precondition':
        return 'verification_session_expired'.tr(context);
      case 'invalid-argument':
        return 'password_min_6_chars'.tr(context);
      case 'internal':
        return 'internal_error_contact_coach'.tr(context);
      default:
        return 'generic_error_retry'.tr(context);
    }
  }

  String _authError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-verification-code':
        return 'otp_invalid_code'.tr(context);
      case 'session-expired':
        return 'otp_session_expired'.tr(context);
      case 'too-many-requests':
        return 'otp_too_many_requests'.tr(context);
      case 'invalid-phone-number':
        return 'otp_invalid_phone_generic'.tr(context);
      case 'invalid-app-credential':
      case 'app-not-authorized':
      case 'missing-client-identifier':
      case 'missing-recaptcha-token':
      case 'captcha-check-failed':
        // Five different setup faults share this message, so show which one.
        return '${'otp_app_verification_failed'.tr(context)} (${e.code})';
      default:
        return 'generic_error_retry'.tr(context);
    }
  }

  // ---------------------------------------------------------------------------
  // Step 1 — Send OTP
  // ---------------------------------------------------------------------------

  Future<void> _sendOtp({bool isResend = false}) async {
    final phone = normalizePhone(_phoneController.text);
    if (phone.length < 10) {
      setState(() => _error = 'enter_valid_phone'.tr(context));
      return;
    }

    if (!OtpRateLimiter.canSend(phone)) {
      final mins = (OtpRateLimiter.secondsUntilReset(phone) / 60).ceil().clamp(1, 999);
      setState(() => _error = 'otp_rate_limited'.trP(context, {'minutes': mins}));
      return;
    }

    // The browser hop may start on the next line. Marked BEFORE the call so
    // a callback that arrives faster than the setState still finds the flag.
    PendingPhoneVerification.expectHop();
    setState(() { _isLoading = true; _error = null; });

    await ref.read(authRepositoryProvider).verifyPhoneNumber(
      phoneNumber: phone,
      forceResendingToken: isResend ? _resendToken : null,
      timeout: const Duration(seconds: 60),
      verificationCompleted: (credential) async {
        await _signInWithCredential(credential);
      },
      verificationFailed: (e) {
        debugPrint('[ForgotPhone] verificationFailed: code=${e.code} msg=${e.message}');
        if (!mounted) return;
        setState(() { _isLoading = false; _error = _authError(e); });
      },
      codeSent: (verificationId, resendToken) {
        OtpRateLimiter.recordSend(phone);

        // Stored BEFORE the mounted check, and this ordering is the whole
        // point. The reCAPTCHA hop can dispose this screen while the request
        // is still open; codeSent then fires on a dead State, hit
        // `if (!mounted) return` and threw the verificationId away. The SMS
        // arrived and the app had nothing to match it against — which is
        // exactly what a user sees as "the code came but the app went back to
        // asking for my number".
        PendingPhoneVerification.verificationId = verificationId;
        PendingPhoneVerification.resendToken = resendToken;
        PendingPhoneVerification.phone = phone;
        // Deliberately NOT ending the hop window here. On iOS the browser
        // hands its URL back AFTER this fires — see _hopDeadline's note.

        if (!mounted) return;
        setState(() {
          _verificationId = verificationId;
          _resendToken    = resendToken;
          _isLoading      = false;
          if (!isResend) _step = _Step.otp;
          _error = null;
        });
        _startResendCountdown();
      },
      codeAutoRetrievalTimeout: (verificationId) {
        PendingPhoneVerification.verificationId = verificationId;
        _verificationId = verificationId;
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Step 2 — Verify OTP
  // ---------------------------------------------------------------------------

  Future<void> _verifyOtp() async {
    final code = _otpController.text.trim();
    final vid  = _verificationId;
    if (vid == null || code.length < 4) {
      setState(() => _error = 'otp_enter_code'.tr(context));
      return;
    }
    await _signInWithCredential(
      PhoneAuthProvider.credential(verificationId: vid, smsCode: code),
    );
  }

  Future<void> _signInWithCredential(PhoneAuthCredential credential) async {
    setState(() { _isLoading = true; _error = null; });
    // Armed BEFORE the code is checked: from the moment it succeeds this
    // device is signed in as whoever owns the number — a coach, an admin —
    // and only finishing the new password makes that a real sign-in. See
    // beginAuthFlow in app_router.
    beginPhoneAuthFlow();
    try {
      await ref.read(authRepositoryProvider).signInWithCredential(credential);
      if (!mounted) return;
      setState(() { _isLoading = false; _step = _Step.newPassword; });
    } on FirebaseAuthException catch (e) {
      await _signOutOfFlow();
      if (!mounted) return;
      setState(() { _isLoading = false; _error = _authError(e); });
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_phone_screen');
      await _signOutOfFlow();
      if (!mounted) return;
      setState(() { _isLoading = false; _error = 'generic_error_retry'.tr(context); });
    }
  }

  /// Ends the code's sign-in. Whatever the flow did not finish, this device
  /// must not stay signed in as the account behind that number.
  Future<void> _signOutOfFlow() async {
    try {
      if (ref.read(authRepositoryProvider).currentUser != null) {
        await ref.read(authRepositoryProvider).endSession();
      }
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_phone_screen');
      // The router still treats the session as signed out and retries the
      // sign-out, because the flow flag is only cleared below on success.
      return;
    }
    endPhoneAuthFlow();
  }

  /// One back step. The arrow and the system back button both come here.
  Future<void> _goBack() async {
    if (_isLoading) return;
    if (_step == _Step.otp) {
      setState(() { _step = _Step.phone; _error = null; });
    } else if (_step == _Step.newPassword) {
      // Back from the new password used to step to the code entry STILL
      // SIGNED IN as the account — and one more back left the screen with
      // that session alive, which the router took for a real sign-in and
      // sent to the account's home (a coach's dashboard, an admin's). The
      // code is spent anyway, so going back means starting over: sign out,
      // forget the verification, ask for the number again.
      setState(() => _isLoading = true);
      await _signOutOfFlow();
      PendingPhoneVerification.clear();
      _otpController.clear();
      _passwordController.clear();
      _confirmController.clear();
      if (!mounted) return;
      setState(() { _isLoading = false; _step = _Step.phone; _error = null; });
    } else {
      await _signOutOfFlow();
      PendingPhoneVerification.clear();
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        // Reached here via context.go (canonical location), so there's
        // nothing to pop — go back to login explicitly.
        context.go('/login');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Step 3 — Reset Password via Cloud Function
  // ---------------------------------------------------------------------------

  Future<void> _resetPassword() async {
    final pass    = _passwordController.text.trim();
    final confirm = _confirmController.text.trim();

    if (pass.length < 6) {
      setState(() => _error = 'password_min_6_chars'.tr(context));
      return;
    }
    if (pass != confirm) {
      setState(() => _error = 'passwords_dont_match'.tr(context));
      return;
    }

    setState(() { _isLoading = true; _error = null; });

    try {
      // Send this device's id so the server auto-rebinds the one-device lock
      // to it (ownership already proven by the SMS OTP) — the owner won't get
      // locked out of their own account after resetting the password.
      final device = await DeviceIdService.identity();

      final auth = ref.read(authRepositoryProvider);
      final payload = <String, dynamic>{
        'newPassword': pass,
        'deviceId': device.id,
        'deviceName': device.name,
        'platform': device.platform,
      };
      var data = _asMap(await auth.resetPasswordViaPhone(payload));

      // A number shared by several accounts (a family on one line). The
      // server refuses to guess and changes NOTHING — it answers
      // {success: false, needsChoice: true, candidates: [...]}. This screen
      // never read that answer: it signed out and told the user «password
      // changed» when no password had been touched, so everybody on a shared
      // number was locked out of a reset that claimed to have worked. Ask
      // which account is theirs, then ask the server again for that one (it
      // validates the choice against its own list).
      if (data['needsChoice'] == true) {
        final candidates = ((data['candidates'] as List?) ?? const [])
            .map(_asMap)
            .where((c) => (c['uid'] as String? ?? '').isNotEmpty)
            .toList();
        if (!mounted) return;
        final chosenUid = await _pickAccount(candidates);
        if (chosenUid == null) {
          // Still signed in on purpose: they can press «change» again and
          // pick. Leaving the screen signs out (_goBack).
          if (mounted) setState(() => _isLoading = false);
          return;
        }
        data = _asMap(
          await auth.resetPasswordViaPhone({...payload, 'chosenUid': chosenUid}),
        );
      }
      // Only an explicit success counts. Anything else must never reach the
      // «password changed» message below.
      if (data['success'] != true) {
        throw StateError('resetPasswordViaPhone did not succeed: $data');
      }
      final email = data['email'] as String?;

      await ref.read(authRepositoryProvider).endSession();
      endPhoneAuthFlow();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('password_changed_can_login'.tr(context)),
          backgroundColor: Hp.good,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Redirect to login with email pre-filled — user only needs to type new password
      final emailParam = (email != null && email.isNotEmpty)
          ? '?email=${Uri.encodeComponent(email)}'
          : '';
      // Done. Left behind, this would send the NEXT person who opens this
      // screen straight to a code entry for a verification that has already
      // been spent.
      PendingPhoneVerification.clear();
      context.go('/login$emailParam');
    } on FirebaseFunctionsException catch (e) {
      await _signOutOfFlow();
      _restartAfterFailedReset();
      if (!mounted) return;
      setState(() { _isLoading = false; _error = _functionError(e); });
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_phone_screen');
      await _signOutOfFlow();
      _restartAfterFailedReset();
      if (!mounted) return;
      setState(() { _isLoading = false; _error = 'generic_error_retry'.tr(context); });
    }
  }

  /// Signed out after a failed reset, the new-password step can only fail
  /// again («session expired»): the code that proved the number is spent.
  /// Start over from the number, keeping the error on screen.
  void _restartAfterFailedReset() {
    PendingPhoneVerification.clear();
    _otpController.clear();
    if (mounted) setState(() => _step = _Step.phone);
  }

  static Map<String, dynamic> _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  /// Which of the accounts on this shared number is theirs. Shows only what
  /// the server chose to reveal: a first name and a masked email.
  Future<String?> _pickAccount(List<Map<String, dynamic>> candidates) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Which account is yours?', 'أي حساب إلك؟'),
          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t(
                'More than one account uses this phone number. Pick the one whose password you want to change.',
                'في أكثر من حساب على هالرقم. اختار الحساب اللي بدك تغيّر كلمة مروره.',
              ),
              style: TextStyle(fontSize: 13.5.sp, height: 1.5, color: Hp.inkSoft),
            ),
            SizedBox(height: 1.5.h),
            for (final c in candidates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${c['name'] ?? '—'}',
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                subtitle: Text('${c['emailHint'] ?? ''}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                onTap: () => Navigator.pop(ctx, c['uid'] as String),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.muted)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return PopScope(
      // The system back button takes the same steps as the arrow, so it
      // cannot leave this screen with the code's sign-in still alive.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          // No grey wash when the form scrolls under the bar.
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          leadingWidth: 16.w,
          leading: IconButton(
            // arrow_back carries matchTextDirection — Flutter mirrors it for
            // Arabic. Do not swap it manually as well.
            icon: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                size: 15.sp,
                color: Hp.ink,
              ),
            ),
            onPressed: _goBack,
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
            child: Column(
              // stretch, not start: the AnimatedSwitcher below shrink-wraps
              // under loose constraints, which would stop the primary button
              // from filling the width the way it did as the scroll view's
              // direct child.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StepBar(current: _step.index + 1, total: _Step.values.length),
                SizedBox(height: 3.h),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: switch (_step) {
                      _Step.phone       => _buildPhoneStep(),
                      _Step.otp         => _buildOtpStep(),
                      _Step.newPassword => _buildPasswordStep(),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }

  // ---------------------------------------------------------------------------
  // Step widgets
  // ---------------------------------------------------------------------------

  Widget _buildPhoneStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          title: 'account_recovery_title'.tr(context),
          subtitle: 'account_recovery_subtitle'.tr(context),
        ),
        SizedBox(height: 4.h),
        _inputField(
          controller: _phoneController,
          label: 'phone_number_label'.tr(context),
          hint: '+9627xxxxxxxx',
          icon: PhosphorIconsDuotone.deviceMobile,
          keyboard: TextInputType.phone,
        ),
        _errorWidget(),
        SizedBox(height: 4.h),
        _primaryButton(
          label: 'send_otp_code'.tr(context),
          onPressed: _sendOtp,
        ),
      ],
    );
  }

  Widget _buildOtpStep() {
    final displayPhone = normalizePhone(_phoneController.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          title: 'verification_code_title'.tr(context),
          subtitle: '${'otp_sent_to_number_prefix'.tr(context)}$displayPhone',
        ),
        SizedBox(height: 4.h),
        _inputField(
          controller: _otpController,
          label: 'otp_code_label'.tr(context),
          hint: '123456',
          icon: PhosphorIconsDuotone.password,
          keyboard: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        _errorWidget(),
        SizedBox(height: 2.h),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _resendSeconds > 0
              ? Text(
                  'otp_resend_in_seconds'.trP(context, {'seconds': _resendSeconds}),
                  style: TextStyle(fontSize: 13.sp, color: Hp.muted),
                )
              : TextButton(
                  onPressed: _isLoading ? null : () => _sendOtp(isResend: true),
                  child: Text(
                    'otp_resend_code'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.orangeText,
                    ),
                  ),
                ),
        ),
        SizedBox(height: 3.h),
        _primaryButton(
          label: 'confirm_code'.tr(context),
          onPressed: _verifyOtp,
        ),
      ],
    );
  }

  Widget _buildPasswordStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          title: 'new_password_title'.tr(context),
          subtitle: 'new_password_subtitle'.tr(context),
        ),
        SizedBox(height: 4.h),
        _passwordField(
          controller: _passwordController,
          label: 'new_password_label'.tr(context),
          show: _showPassword,
          onToggle: () => setState(() => _showPassword = !_showPassword),
        ),
        SizedBox(height: 2.h),
        _passwordField(
          controller: _confirmController,
          label: 'confirm_password_label'.tr(context),
          show: _showConfirm,
          onToggle: () => setState(() => _showConfirm = !_showConfirm),
        ),
        _errorWidget(),
        SizedBox(height: 4.h),
        _primaryButton(
          label: 'change_password_btn'.tr(context),
          onPressed: _resetPassword,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Reusable sub-widgets
  // ---------------------------------------------------------------------------

  Widget _stepHeader({required String title, required String subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 24.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
            height: 1.25,
            letterSpacing: -0.3,
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w500,
            height: 1.6,
            color: Hp.muted,
          ),
        ),
      ],
    );
  }

  Widget _inputField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required DuoIcon icon,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      inputFormatters: formatters,
      textDirection: TextDirection.ltr,
      cursorColor: Hp.orange,
      style: TextStyle(
        fontSize: 15.sp,
        fontWeight: FontWeight.w600,
        color: Hp.ink,
      ),
      decoration: _decoration(label: label, hint: hint, prefix: AppGlyph(icon)),
    );
  }

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required bool show,
    required VoidCallback onToggle,
  }) {
    return TextField(
      controller: controller,
      obscureText: !show,
      textDirection: TextDirection.ltr,
      cursorColor: Hp.orange,
      style: TextStyle(
        fontSize: 15.sp,
        fontWeight: FontWeight.w600,
        color: Hp.ink,
      ),
      decoration: _decoration(
        label: label,
        hint: '••••••',
        prefix: const AppGlyph(PhosphorIconsDuotone.lock),
        suffix: IconButton(
          icon: AppGlyph(show ? PhosphorIconsDuotone.eyeSlash : PhosphorIconsDuotone.eye),
          onPressed: onToggle,
        ),
      ),
    );
  }

  InputDecoration _decoration({
    required String label,
    required String hint,
    required Widget prefix,
    Widget? suffix,
  }) {
    final radius = BorderRadius.all(Radius.circular(3.5.w));
    const side   = BorderSide(color: Hp.line);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: prefix,
      suffixIcon: suffix,
      // The label sits ON the border once it floats, so it has to be the same
      // colour as the ring it interrupts.
      // The deep orange: the floating label is text, and #F97316 as text
      // on white is 2.8:1.
      floatingLabelStyle: const TextStyle(
        color: Hp.orangeText,
        fontWeight: FontWeight.w700,
      ),
      labelStyle: const TextStyle(color: Hp.muted),
      hintStyle: const TextStyle(color: Hp.faint),
      prefixIconColor: Hp.muted,
      suffixIconColor: Hp.muted,
      filled: true,
      fillColor: Hp.fill,
      contentPadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      border:        OutlineInputBorder(borderRadius: radius, borderSide: side),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: side),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: const BorderSide(color: Hp.orange, width: 1.5),
      ),
    );
  }

  Widget _errorWidget() {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 1.5.h),
      child: Text(
        _error!,
        style: TextStyle(
          color: Hp.danger,
          fontSize: 13.sp,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _primaryButton({required String label, required VoidCallback onPressed}) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          // White on indigo is 6.3:1.
          foregroundColor: Hp.onOrange,
          disabledBackgroundColor: Hp.fill,
          elevation: 0,
          padding: EdgeInsets.symmetric(vertical: 2.2.h),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: Hp.onOrange),
              )
            : Text(label, style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

/// Three orange segments, one per _Step. Purely a readout of `_step`.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.current, required this.total});

  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(total, (i) {
        final done = i < current;
        return Expanded(
          child: Container(
            height: 0.5.h,
            margin: EdgeInsetsDirectional.only(end: i == total - 1 ? 0 : 1.5.w),
            decoration: BoxDecoration(
              color: done ? Hp.orange : Hp.line,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        );
      }),
    );
  }
}
