import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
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
  String? _error;

  Timer? _resendTimer;
  int _resendSeconds = 0;

  @override
  void initState() {
    super.initState();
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
    });

    final user = ref.read(authRepositoryProvider).currentUser;
    if (user == null) {
      unawaited(_abortAndGoLogin());
      return;
    }

    // Already enrolled users completed the real Firebase challenge before
    // Firebase issued this session. Do not send a redundant SMS.
    try {
      final token = await user.getIdTokenResult();
      if (token.signInSecondFactor != null) {
        final result =
            await FirebaseFunctions.instanceFor(region: 'us-central1')
                .httpsCallable('finalizeNativeMfaEnrollment')
                .call<Map<String, dynamic>>();
        if (result.data['needsReauthentication'] == true) {
          await _abortAndGoLogin();
          return;
        }
        _finishVerification();
        return;
      }
      final factors = await user.multiFactor.getEnrolledFactors();
      if (factors.isNotEmpty) {
        // An old session or an interrupted enrollment must reauthenticate.
        await _abortAndGoLogin();
        return;
      }
      final security = await FirebaseFirestore.instance
          .collection('config')
          .doc('security')
          .get();
      final pilotUids = security.data()?['nativeMfaPilotUids'];
      if (security.data()?['nativeMfaEnabled'] == true ||
          (pilotUids is List && pilotUids.contains(user.uid))) {
        if (!user.emailVerified) {
          if (mounted) {
            setState(() {
              _isLoading = false;
              _error = L.t(
                'Verify your email before enabling secure sign-in. Check your inbox or contact your gym.',
                'أكّد بريدك الإلكتروني قبل تفعيل الدخول الآمن. راجع رسائلك أو تواصل مع النادي.',
              );
            });
          }
          return;
        }
        _enrollmentSession = await user.multiFactor.getSession();
      }
    } catch (e, st) {
      reportSilentError(e, st, 'auth.mfa.prepare');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'generic_error_retry'.tr(context);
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
    String? phone = cachedModel?.phone?.trim();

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
      // No phone on record — skip 2FA
      _finishVerification();
      return;
    }

    _phone = normalizePhone(phone);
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
      // match ForgotPhoneScreen's working behavior — debug-build testing on
      // real devices should instead rely on an App Check debug token
      // (Firebase Console → App Check → Manage debug tokens), not on this.
      await ref
          .read(authRepositoryProvider)
          .verifyPhoneNumber(
            phoneNumber: phone,
            multiFactorSession: _enrollmentSession,
            forceResendingToken: isResend ? _resendToken : null,
            timeout: const Duration(seconds: 60),
            verificationCompleted: (credential) async {
              await _verifyCredential(credential);
            },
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
        await FirebaseFunctions.instanceFor(
          region: 'us-central1',
        ).httpsCallable('finalizeNativeMfaEnrollment').call<void>();
        // Enrollment is not a second-factor sign-in. Obtain a new session
        // through Firebase's resolver before allowing application access.
        await _abortAndGoLogin();
        return;
      }
      try {
        await currentUser
            .updatePhoneNumber(credential)
            .timeout(const Duration(seconds: 12));
      } on FirebaseAuthException catch (e) {
        if (e.code != 'credential-already-in-use' &&
            e.code != 'provider-already-linked') {
          rethrow;
        }
        // Shared family numbers must still prove the code. An error from
        // linking is never itself considered successful verification.
        await ref
            .read(authRepositoryProvider)
            .verifySharedPhoneCredential(credential, _phone!)
            .timeout(const Duration(seconds: 12));
      }
      _finishVerification();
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

  void _finishVerification() {
    completeLogin2FA();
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
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.w)),
        title: Text(
          'otp_abort_title'.tr(ctx),
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
        content: Text(
          'otp_abort_body'.tr(ctx),
          style: TextStyle(fontSize: 14.sp, height: 1.55, color: Hp.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'otp_abort_stay'.tr(ctx),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'otp_abort_leave'.tr(ctx),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Hp.orangeText,
              ),
            ),
          ),
        ],
      ),
    );
    if (leave ?? false) await _abortAndGoLogin();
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
                            'otp_sending_now'.tr(context),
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

                          // Resend timer — centred under the boxes it belongs
                          // to, not tucked into a corner in grey.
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
                                        : () => _sendOtp(isResend: true),
                                    icon: AppGlyph(
                                      PhosphorIconsDuotone.arrowClockwise,
                                      size: 17.sp,
                                      color: Hp.orangeText,
                                    ),
                                    label: Text(
                                      'otp_resend_code'.tr(context),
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
                                onPressed: _isLoading ? null : _verifyOtp,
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
