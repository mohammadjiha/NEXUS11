import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/router/app_router.dart'
    show completeLogin2FA, getAuthRole;
import '../../../../core/utils/otp_rate_limiter.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../../core/widgets/otp_code_boxes.dart';
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart'
    show authRepositoryProvider, currentUserModelProvider;
import '../../services/account_notice.dart' show SignInMethod;

part 'verify_phone_2fa_screen/ask_to_leave.dart';

/// REDESIGN NOTE — restyled only. The device gate, the phone lookup, the OTP
/// send/verify/resend paths, the role routing in _finishVerification and the
/// sign-out in _abortAndGoLogin were unchanged (the sign-out order has since
/// been fixed — see _abortAndGoLogin). Only colours,
/// radii and the back button's shape moved: the screen's old red (#FA4D5E)
/// is now the brand orange (#F97316).
class VerifyPhone2FAScreen extends ConsumerStatefulWidget {
  const VerifyPhone2FAScreen({super.key});

  @override
  ConsumerState<VerifyPhone2FAScreen> createState() =>
      _VerifyPhone2FAScreenState();
}

class _VerifyPhone2FAScreenState extends ConsumerState<VerifyPhone2FAScreen> {
  final _otpCtrl = TextEditingController();
  final _otpFocus = FocusNode();

  MultiFactorSession? _enrollmentSession;
  String? _phone;
  String? _verificationId;
  int? _resendToken;
  bool _isLoading = true;
  bool _otpSent = false;
  bool _needsEmailVerification = false;
  String? _error;

  Timer? _resendTimer;
  int _resendSeconds = 0;
  String? _verificationUid;

  @override
  void initState() {
    super.initState();
    _verificationUid = ref.read(authRepositoryProvider).currentUser?.uid;
    _loadPhoneAndSend();
  }

  @override
  void dispose() {
    _otpCtrl.dispose();
    _otpFocus.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Load phone from Firestore, then send OTP
  // ---------------------------------------------------------------------------
  Future<void> _loadPhoneAndSend() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _needsEmailVerification = false;
    });

    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      unawaited(_abortAndGoLogin());
      return;
    }

    // Already enrolled users completed the real Firebase challenge before
    // Firebase issued this session. Do not send a redundant SMS.
    //
    // [step] names the call that failed, so the message on screen (and the
    // Crashlytics report) says WHERE it broke instead of a bare "حدث خطأ".
    var step = 'token';
    try {
      final token = await user.getIdTokenResult();
      if (token.signInSecondFactor != null &&
          ref.read(authRepositoryProvider).consumeFreshMfaProof(user.uid)) {
        // The resolver proof is fresh. Finalization also checks enrollment
        // still exists and removes any primary-phone bypass.
        final needsReauthentication = await ref
              .read(authRepositoryProvider)
              .finalizeNativeMfaEnrollment();
        if (needsReauthentication) {
          await _abortAndGoLogin();
          return;
        }
        if (!mounted || ref.read(authRepositoryProvider).currentUser?.uid != user.uid) return;
        _finishVerification();
        return;
      }
      step = 'factors';
      final factors = await user.multiFactor.getEnrolledFactors();
      if (factors.isNotEmpty) {
        // An old session or an interrupted enrollment must reauthenticate.
        await _abortAndGoLogin();
        return;
      }
      step = 'config';
      if (await ref.read(authRepositoryProvider).nativeMfaRequired(user.uid)) {
        if (!user.emailVerified) {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _needsEmailVerification = true;
              _error = L.t(
                'Verify your email before enabling secure sign-in. Check your inbox or contact your gym.',
                'أكّد بريدك الإلكتروني قبل تفعيل الدخول الآمن. راجع رسائلك أو تواصل مع النادي.',
              );
            });
          }
          return;
        }
        step = 'session';
        _enrollmentSession = await user.multiFactor.getSession();
      }
    } catch (e, st) {
      reportSilentError(e, st, 'auth.mfa.prepare.$step');
      if (mounted) {
        final code = e is FirebaseException ? e.code : e.runtimeType.toString();
        setState(() {
          _isLoading = false;
          if (code == 'unverified-email') {
            // Firebase refuses MFA enrollment until the email is verified:
            // offer the send/recheck buttons rather than a dead end.
            _needsEmailVerification = true;
            _error = L.t(
              'Verify your email before enabling secure sign-in. Check your inbox or contact your gym.',
              'أكّد بريدك الإلكتروني قبل تفعيل الدخول الآمن. راجع رسائلك أو تواصل مع النادي.',
            );
          } else if (code == 'operation-not-allowed' ||
              code == 'admin-restricted-operation') {
            _error = L.t(
              'Secure sign-in (SMS) is not enabled for this app yet. Contact NEXUS support. ($step: $code)',
              'الدخول الآمن (SMS) مش مفعّل للتطبيق لسا. تواصل مع دعم NEXUS. ($step: $code)',
            );
          } else {
            _error =
                '${'generic_error_prefix'.tr(context)}$step: $code. ${'generic_error_retry'.tr(context)}';
          }
        });
      }
      return;
    }

    // ── One-device gate BEFORE any OTP is sent ─────────────────────────────
    // The router sends a phone that isn't the account's to /device_locked
    // before 2FA, but it may land here a beat before the bound device has
    // been read. Ask the server first, so a second phone never fires an SMS
    // code for the same account. Fails open.
    final deviceAllowed = await ref
        .read(authRepositoryProvider)
        .isCurrentDeviceAllowed(user.uid);
    if (!deviceAllowed) {
      // No code sent. The router moves this phone to /device_locked as soon
      // as it has the bound device; the button there is the way on.
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = L.t(
          'This account is open on another phone. Move it to this phone or ask your gym to approve it.',
          'هالحساب مفتوح على جهاز ثاني. انقله لهاد الجهاز أو اطلب موافقة النادي.',
        );
      });
      return;
    }

    // Try the already-loaded Riverpod stream first (fast path)
    final cachedModel = ref.read(currentUserModelProvider).asData?.value;
    String? phone = cachedModel?.uid == user.uid ? cachedModel?.phone?.trim() : null;

    // Fallback: direct Firestore read
    if (phone == null || phone.isEmpty) {
      try {
        final model = await ref.read(userRepositoryProvider).getUser(user.uid);
        phone = model?.phone?.trim();
      } catch (e, st) {
        reportSilentError(e, st, 'auth.verify2fa.loadPhone');
      }
    }

    if (phone == null || phone.isEmpty) {
      // Missing profile/phone must never turn a pending challenge into success.
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = L.t(
          'Unable to load your phone number. Retry, or ask your gym to add a valid number.',
          'تعذّر تحميل رقم هاتفك. أعد المحاولة أو اطلب من النادي إضافة رقم صحيح.',
        );
      });
      return;
    }

    _phone = normalizePhone(phone);
    if (!mounted || ref.read(authRepositoryProvider).currentUser?.uid != _verificationUid) return;
    await _sendOtp();
  }

  void _startCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        _resendSeconds--;
        if (_resendSeconds <= 0) t.cancel();
      });
    });
  }

  Future<void> _sendOtp({bool isResend = false}) async {
    final phone = _phone;
    if (phone == null) return;

    if (!OtpRateLimiter.canSend(phone)) {
      final mins = (OtpRateLimiter.secondsUntilReset(phone) / 60).ceil().clamp(
        1,
        999,
      );
      setState(() {
        _isLoading = false;
        _error = 'otp_rate_limited'.trP(context, {'minutes': mins});
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      // NOTE: this used to force
      // `setSettings(appVerificationDisabledForTesting: true)` whenever
      // kDebugMode was true. That flag tells Firebase Auth "this is an
      // automated test — expect one of the Firebase-Console-registered test
      // phone numbers", which silently breaks verification for every real
      // phone number tested from a debug build (ForgotPhoneScreen never had
      // this override and verifies real numbers fine in debug). Removed to
      // match ForgotPhoneScreen's working behavior. Local Android debug APKs
      // use Firebase's reCAPTCHA fallback, configured once during startup;
      // release builds continue to use Play Integrity.
      await ref
          .read(authRepositoryProvider)
          .verifyPhoneNumber(
            phoneNumber: phone,
            multiFactorSession: _enrollmentSession,
            forceResendingToken: isResend ? _resendToken : null,
            timeout: const Duration(seconds: 60),
            // Explicit code entry is required for each login. In particular,
            // Android instant verification must not silently open the account.
            verificationCompleted: (_) {},
            verificationFailed: (e) {
              if (!mounted) return;
              setState(() {
                _isLoading = false;
                _error = _authError(e);
              });
            },
            codeSent: (verificationId, resendToken) {
              OtpRateLimiter.recordSend(phone);
              if (!mounted) return;
              setState(() {
                _verificationId = verificationId;
                _resendToken = resendToken;
                _isLoading = false;
                _otpSent = true;
                _error = null;
              });
              _startCountdown();
            },
            codeAutoRetrievalTimeout: (verificationId) {
              _verificationId = verificationId;
              if (!mounted || _otpSent) return;
              setState(() {
                _isLoading = false;
                _error = 'otp_send_timeout_generic'.tr(context);
              });
            },
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      if (!mounted || _otpSent) return;
      setState(() {
        _isLoading = false;
        _error = 'otp_send_took_too_long'.tr(context);
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = _authError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = '${'otp_send_failed_prefix'.tr(context)}$e';
      });
    }
  }

  Future<void> _verifyOtp() async {
    final code = _otpCtrl.text.trim();
    final vid = _verificationId;
    if (vid == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'otp_enter_code'.tr(context));
      return;
    }
    try {
      await _verifyCredential(
        PhoneAuthProvider.credential(verificationId: vid, smsCode: code),
      ).timeout(const Duration(seconds: 12));
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'otp_confirm_took_too_long'.tr(context);
      });
    }
  }

  Future<void> _verifyCredential(PhoneAuthCredential credential) async {
    if (!mounted) return;
    if (_verificationUid == null ||
        ref.read(authRepositoryProvider).currentUser?.uid != _verificationUid) {
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final currentUser = ref.read(authRepositoryProvider).currentUser;
      if (currentUser == null) {
        unawaited(_abortAndGoLogin());
        return;
      }

      if (_enrollmentSession != null) {
        await currentUser.multiFactor.enroll(
          PhoneMultiFactorGenerator.getAssertion(credential),
          displayName: 'NEXUS',
        );
        await currentUser.getIdToken(true);
        await ref.read(authRepositoryProvider).finalizeNativeMfaEnrollment();
        // Enrollment is not a second-factor sign-in. Obtain a new session
        // through Firebase's resolver before allowing application access.
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => AlertDialog(
            title: Text(L.t('Secure sign-in enabled', 'تم تفعيل الدخول الآمن')),
            content: Text(
              L.t(
                'Your phone is verified. Sign in again with your current password and a new SMS code to finish setup. If your password is temporary, you will change it afterwards.',
                'تم التحقق من رقمك. سجّل دخولك من جديد بكلمة المرور الحالية ورمز جديد لإكمال التفعيل. إذا كانت كلمة المرور مؤقتة، ستغيّرها بعد التحقق.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(L.t('Continue to sign in', 'متابعة تسجيل الدخول')),
              ),
            ],
          ),
        );
        if (!mounted) return;
        await _abortAndGoLogin();
        return;
      }
      // A linked phone is not an MFA sign-in. Never fall back to linking a
      // primary phone provider if enrollment was not prepared successfully.
      throw FirebaseAuthException(code: 'multi-factor-auth-required');
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'phone_confirm_took_too_long'.tr(context);
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = _authError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = '${'generic_error_prefix'.tr(context)}$e';
      });
    }
  }

  Future<void> _sendVerificationEmail() async {
    setState(() => _isLoading = true);
    try {
      final user = ref.read(authRepositoryProvider).currentUser;
      if (user == null) return;
      await user.sendEmailVerification();
      if (!mounted) return;
      setState(
        () => _error = L.t(
          'Verification email sent. Open it, then tap “I verified my email”.',
          'تم إرسال رسالة التأكيد. افتحها ثم اضغط «أكّدت بريدي».',
        ),
      );
    } catch (e, st) {
      reportSilentError(e, st, 'auth.mfa.sendVerificationEmail');
      if (mounted) {
        setState(
          () => _error = L.t(
            'Could not send the email. Retry later or contact your gym.',
            'تعذّر إرسال الرسالة. حاول لاحقاً أو تواصل مع النادي.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _changeSetupEmail() async {
    final input = TextEditingController();
    final form = GlobalKey<FormState>();
    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(L.t('Use your real email', 'استخدم بريدك الحقيقي')),
        content: Form(
          key: form,
          child: TextFormField(
            controller: input,
            keyboardType: TextInputType.emailAddress,
            textDirection: TextDirection.ltr,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(labelText: L.t('Email', 'البريد الإلكتروني')),
            validator: (value) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '')
                ? null
                : L.t('Enter a valid email.', 'أدخل بريداً صالحاً.'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(L.t('Cancel', 'إلغاء'))),
          TextButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(dialogContext, input.text.trim());
              }
            },
            child: Text(L.t('Send confirmation link', 'إرسال رابط التأكيد')),
          ),
        ],
      ),
    );
    // The closing dialog can still use its controller during its animation.
    Future<void>.delayed(const Duration(seconds: 1), input.dispose);
    if (email == null || !mounted) return;
    setState(() => _isLoading = true);
    try {
      final user = ref.read(authRepositoryProvider).currentUser;
      if (user == null || user.uid != _verificationUid) return;
      await user.verifyBeforeUpdateEmail(email);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(L.t('Check your new email', 'شيّك بريدك الجديد')),
          content: Text(L.t(
            'Open the confirmation link sent to $email. Your login email changes only after confirmation. Then sign in with the new email and your current password to finish phone setup.',
            'افتح رابط التأكيد المرسل إلى $email. بريد الدخول يتغيّر بعد التأكيد فقط. بعدها سجّل دخولك بالبريد الجديد وكلمة المرور الحالية لإكمال تهيئة الهاتف.',
          )),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(L.t('Continue', 'متابعة')))],
        ),
      );
      if (mounted) await _abortAndGoLogin();
    } on FirebaseAuthException catch (e) {
      if (mounted) {
        setState(() => _error = L.t(
          'Could not change email (${e.code}). Try again or sign in again.',
          'تعذّر تغيير البريد (${e.code}). حاول مجدداً أو أعد تسجيل الدخول.',
        ));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _reloadVerification() async {
    setState(() => _isLoading = true);
    try {
      await ref.read(authRepositoryProvider).currentUser?.reload();
      await ref.read(authRepositoryProvider).currentUser?.getIdToken(true);
      if (mounted) await _loadPhoneAndSend();
    } catch (e, st) {
      reportSilentError(e, st, 'auth.mfa.reloadVerification');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = L.t(
            'Could not check verification. Retry.',
            'تعذّر فحص التأكيد. أعد المحاولة.',
          );
        });
      }
    }
  }

  void _finishVerification() {
    // The sign-in is done: the gym code kept for a retry is not needed now.
    ref.read(pendingGymIdProvider.notifier).set(null);
    ref.read(pendingGymCodeProvider.notifier).set(null);
    completeLogin2FA(method: SignInMethod.sms);
    if (!mounted) return;
    final role = getAuthRole()?.toLowerCase();

    // للاعبين: تحقق من الحالة قبل التوجيه
    if (!AppRole.isSuperAdmin(role) &&
        role != AppRole.admin &&
        role != AppRole.owner &&
        role != AppRole.gymAdmin &&
        !AppRole.isPrivileged(role)) {
      final userModel = ref.read(currentUserModelProvider).asData?.value;
      if (userModel != null) {
        if (userModel.isFreezeActive) {
          context.go('/account_frozen');
          return;
        }
        if (userModel.isActive == false) {
          context.go('/account_suspended');
          return;
        }
      }
    }

    if (AppRole.isVendor(role)) {
      context.go('/vendor');
    } else if (AppRole.isSuperAdmin(role)) {
      context.go('/super_admin');
    } else if (role == AppRole.admin ||
        role == AppRole.owner ||
        role == AppRole.gymAdmin) {
      context.go('/admin');
    } else if (AppRole.isPrivileged(role)) {
      context.go('/coach_dashboard');
    } else {
      context.go('/dashboard');
    }
  }

  /// Asks before signing out.
  ///
  /// Only the ARROW routes through here. The explicit "Cancel & Sign Out"
  /// button still calls _abortAndGoLogin directly — it already states the
  /// consequence in its own label, and confirming a choice the user just read
  /// out loud is noise.
  Future<void> _confirmAbort() async {
    if (await _askToLeave(context)) await _abortAndGoLogin();
  }

  bool _aborting = false;

  Future<void> _abortAndGoLogin() async {
    if (_aborting) return;
    _aborting = true;
    // SIGN OUT FIRST, clear the 2FA flag SECOND. The order is the whole fix.
    //
    // completeLogin2FA() clears needsPhone2FA and notifies the router. Called
    // while the user is still signed in, the router saw a signed-in account
    // sitting on /phone_2fa with nothing blocking it any more, and rule 0c
    // sent it home — the user's dashboard flashed for a frame before the
    // sign-out landed and bounced it back to /login. Somebody who abandoned
    // the OTP must never see the inside of the account, not even for a frame.
    //
    // Signed out first, currentUser is already null when the flag clears, so
    // no redirect can pick a home screen. (The sign-out listener resets the
    // in-memory flag too; completeLogin2FA is still needed for the copy kept
    // in SharedPreferences.)
    try {
      await ref.read(authRepositoryProvider).endSession();
    } catch (caught) {
      logIgnoredError(caught, 'auth.verify_phone_2fa_screen');
      // Still signed in: keep the 2FA flag armed so the router keeps the
      // account on this screen rather than letting it through.
      _aborting = false;
      return;
    }
    completeLogin2FA();
    if (!mounted) return;
    context.go('/login');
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
        return 'otp_invalid_phone'.tr(context);
      case 'invalid-app-credential':
      case 'app-not-authorized':
      case 'missing-client-identifier':
      case 'missing-recaptcha-token':
      case 'captcha-check-failed':
        // Five different setup faults share this message, so show which one.
        return '${'otp_app_verification_failed'.tr(context)} (${e.code})';
      default:
        return '${'generic_error_prefix'.tr(context)}${e.code}. ${'generic_error_retry'.tr(context)}';
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    // The system back gesture/button goes through the same confirm-and-sign-out
    // as the on-screen arrow. Popping this route on its own would leave a
    // signed-in account behind with the OTP unproven.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_aborting) _confirmAbort();
      },
      child: Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.h),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Cancel / go back ─────────────────────────────────────────
                        //
                        // Confirms first. This arrow is not a "back" — it signs
                        // the user out. The text button lower down says so
                        // ("Cancel & Sign Out"); the arrow said nothing, so a tap
                        // meant to review the phone number ended the session
                        // instead, and the code already sent became useless.
                        GestureDetector(
                          onTap: _confirmAbort,
                          child: Container(
                            width: 11.w,
                            height: 11.w,
                            decoration: const BoxDecoration(
                              color: Hp.fill,
                              shape: BoxShape.circle,
                            ),
                            // arrow_back carries matchTextDirection — Flutter
                            // mirrors it for Arabic. Do not swap it manually.
                            child: AppGlyph(
                              PhosphorIconsDuotone.arrowLeft,
                              matchTextDirection: true,
                              size: 15.sp,
                              color: Hp.ink,
                            ),
                          ),
                        ),
                        SizedBox(height: 4.h),

                        // ── Shield ────────────────────────────────────────────
                        Container(
                          width: 18.w,
                          height: 18.w,
                          decoration: BoxDecoration(
                            color: Hp.orangeBg,
                            borderRadius: BorderRadius.circular(5.w),
                            border: Border.all(
                              color: Hp.orange.withValues(alpha: 0.18),
                            ),
                          ),
                          alignment: Alignment.center,
                          child: AppGlyph(
                            PhosphorIconsDuotone.shieldCheck,
                            size: 26.sp,
                            color: Hp.orangeText,
                          ),
                        ),
                        SizedBox(height: 2.5.h),

                        // ── Title ─────────────────────────────────────────────
                        Text(
                          'two_factor_verification_title'.tr(context),
                          style: TextStyle(
                            fontSize: 26.sp,
                            fontWeight: FontWeight.w900,
                            color: Hp.ink,
                            height: 1.2,
                            letterSpacing: -0.3,
                          ),
                        ),
                        SizedBox(height: 1.2.h),
                        // The number is its own bold run, isolated left to
                        // right. Dropped raw into the Arabic sentence, bidi
                        // moved its "+" to the far end: "962786996670+".
                        if (_phone != null)
                          Text.rich(
                            TextSpan(
                              text: 'otp_sent_to_prefix'.tr(context),
                              children: [
                                TextSpan(
                                  text: '\u2066$_phone\u2069',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: Hp.ink,
                                  ),
                                ),
                              ],
                            ),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w500,
                              color: Hp.muted,
                              height: 1.6,
                            ),
                          )
                        else
                          Text(
                            _needsEmailVerification
                                ? L.t(
                                    'Email verification is required to enable MFA.',
                                    'تأكيد البريد مطلوب لتفعيل MFA.',
                                  )
                                : _error != null
                                ? L.t(
                                    'Verification is not complete.',
                                    'التحقق لم يكتمل بعد.',
                                  )
                                : 'otp_sending_now'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w500,
                              color: Hp.muted,
                              height: 1.6,
                            ),
                          ),
                        SizedBox(height: 4.5.h),

                        // ── Body ─────────────────────────────────────────────────────
                        if (_isLoading && !_otpSent)
                          const Center(
                            child: CircularProgressIndicator(color: Hp.orange),
                          )
                        else ...[
                          // OTP input — 6 separate boxes over one hidden field.
                          if (_otpSent && !_needsEmailVerification)
                            OtpCodeBoxes(
                              controller: _otpCtrl,
                              focusNode: _otpFocus,
                            ),
                          SizedBox(height: 2.h),

                          if (_error != null)
                            Container(
                              width: double.infinity,
                              margin: EdgeInsets.only(bottom: 1.5.h),
                              padding: EdgeInsets.symmetric(
                                horizontal: 3.5.w,
                                vertical: 1.2.h,
                              ),
                              decoration: BoxDecoration(
                                color: Hp.dangerBg,
                                borderRadius: BorderRadius.circular(3.w),
                              ),
                              child: Row(
                                children: [
                                  AppGlyph(
                                    PhosphorIconsDuotone.warningCircle,
                                    size: 16.sp,
                                    color: Hp.danger,
                                  ),
                                  SizedBox(width: 2.w),
                                  Expanded(
                                    child: Text(
                                      _error!,
                                      style: TextStyle(
                                        fontSize: 13.sp,
                                        color: Hp.danger,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          if (_needsEmailVerification) ...[
                            Text(L.t(
                              'Confirm your email once to set up SMS verification. If this email was created for you or you cannot open it, use your real email below.',
                              'أكّد بريدك مرة واحدة لتهيئة التحقق بالهاتف. إذا البريد معمول إلك من النظام أو ما بتقدر تفتحه، استخدم بريدك الحقيقي أدناه.',
                            )),
                            TextButton(
                              onPressed: _isLoading ? null : _changeSetupEmail,
                              child: Text(L.t('Use a different email', 'استخدام بريد حقيقي آخر')),
                            ),
                            TextButton(
                              onPressed: _isLoading
                                  ? null
                                  : _sendVerificationEmail,
                              child: Text(
                                L.t(
                                  'Send verification email',
                                  'إرسال رسالة تأكيد البريد',
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _isLoading
                                  ? null
                                  : _reloadVerification,
                              child: Text(
                                L.t(
                                  'I verified my email — retry',
                                  'أكّدت بريدي — إعادة المحاولة',
                                ),
                              ),
                            ),
                          ],

                          // Resend timer — centred under the boxes it belongs
                          // to, not tucked into a corner in grey.
                          if (!_needsEmailVerification)
                            Center(
                              child: _resendSeconds > 0
                                  ? Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AppGlyph(
                                          PhosphorIconsDuotone.clock,
                                          size: 15.sp,
                                          color: Hp.muted,
                                        ),
                                        SizedBox(width: 1.5.w),
                                        Text(
                                          'otp_resend_in_seconds'.trP(context, {
                                            'seconds': _resendSeconds,
                                          }),
                                          style: TextStyle(
                                            fontSize: 13.5.sp,
                                            fontWeight: FontWeight.w600,
                                            color: Hp.muted,
                                          ),
                                        ),
                                      ],
                                    )
                                  : TextButton.icon(
                                      onPressed: _isLoading
                                          ? null
                                          : _needsEmailVerification
                                          ? _reloadVerification
                                          : _phone == null
                                          ? _loadPhoneAndSend
                                          : () => _sendOtp(isResend: true),
                                      icon: AppGlyph(
                                        PhosphorIconsDuotone.arrowClockwise,
                                        size: 17.sp,
                                        color: Hp.orangeText,
                                      ),
                                      label: Text(
                                        _phone == null
                                            ? L.t(
                                                'Retry verification',
                                                'إعادة محاولة التحقق',
                                              )
                                            : 'otp_resend_code'.tr(context),
                                        style: TextStyle(
                                          fontSize: 14.sp,
                                          fontWeight: FontWeight.w800,
                                          color: Hp.orangeText,
                                        ),
                                      ),
                                    ),
                            ),
                          SizedBox(height: 4.h),

                          // Confirm button
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              boxShadow: _isLoading ? null : Hp.orangeShadow,
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed:
                                    _isLoading ||
                                        !_otpSent ||
                                        _needsEmailVerification
                                    ? null
                                    : _verifyOtp,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Hp.orange,
                                  disabledBackgroundColor: Hp.fill,
                                  padding: EdgeInsets.symmetric(
                                    vertical: 2.3.h,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  elevation: 0,
                                ),
                                child: _isLoading
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(
                                          color: Hp.onOrange,
                                          strokeWidth: 2.5,
                                        ),
                                      )
                                    : Text(
                                        'confirm_and_login'.tr(context),
                                        style: TextStyle(
                                          fontSize: 17.sp,
                                          fontWeight: FontWeight.w800,
                                          // White on indigo is 6.3:1.
                                          color: Hp.onOrange,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          SizedBox(height: 1.5.h),

                          // Cancel
                          SizedBox(
                            width: double.infinity,
                            child: TextButton(
                              onPressed: _abortAndGoLogin,
                              style: TextButton.styleFrom(
                                padding: EdgeInsets.symmetric(vertical: 1.6.h),
                              ),
                              child: Text(
                                'cancel_and_logout'.tr(context),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Hp.muted,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
