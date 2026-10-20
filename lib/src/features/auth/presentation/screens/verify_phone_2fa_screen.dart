import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/router/app_router.dart'
    show completeLogin2FA, getAuthRole;
import '../../../../core/utils/otp_rate_limiter.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart'
    show authRepositoryProvider, currentUserModelProvider;

/// REDESIGN NOTE — restyled only. The device gate, the phone lookup, the OTP
/// send/verify/resend paths, the role routing in _finishVerification and the
/// sign-out in _abortAndGoLogin are byte-for-byte unchanged. Only colours,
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

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _abortAndGoLogin();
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
      } catch (_) {}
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
      final mins = (OtpRateLimiter.secondsUntilReset(phone) / 60).ceil().clamp(1, 999);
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
      await FirebaseAuth.instance
          .verifyPhoneNumber(
            phoneNumber: phone,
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
    if (vid == null || code.length < 4) {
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
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        _abortAndGoLogin();
        return;
      }

      await currentUser
          .updatePhoneNumber(credential)
          .timeout(const Duration(seconds: 12));
      _finishVerification();
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'phone_confirm_took_too_long'.tr(context);
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      if (e.code == 'provider-already-linked' ||
          e.code == 'credential-already-in-use') {
        _finishVerification();
        return;
      }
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
    } else if (role == AppRole.admin || role == AppRole.owner || role == AppRole.gymAdmin) {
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5.w),
        ),
        title: Text(
          'otp_abort_title'.tr(ctx),
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: Ax.ink,
          ),
        ),
        content: Text(
          'otp_abort_body'.tr(ctx),
          style: TextStyle(fontSize: 14.sp, height: 1.55, color: Ax.inkSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'otp_abort_stay'.tr(ctx),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Ax.muted,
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
                color: Ax.orangeText,
              ),
            ),
          ),
        ],
      ),
    );
    if (leave ?? false) await _abortAndGoLogin();
  }

  Future<void> _abortAndGoLogin() async {
    completeLogin2FA();
    // AWAIT the sign-out: if we navigate before it propagates, the router still
    // sees an authenticated user and redirects to the terms/consent (or home)
    // screen instead of login. After awaiting, the user is truly signed out, so
    // '/login' sticks.
    await FirebaseAuth.instance.signOut();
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
        return 'otp_app_verification_failed'.tr(context);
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
    return Directionality(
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
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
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
                            color: Ax.fill,
                            shape: BoxShape.circle,
                          ),
                          // arrow_back carries matchTextDirection — Flutter
                          // mirrors it for Arabic. Do not swap it manually.
                          child: Icon(
                            Icons.arrow_back_rounded,
                            size: 15.sp,
                            color: Ax.ink,
                          ),
                        ),
                      ),
                      SizedBox(height: 4.h),

                      // ── Shield ────────────────────────────────────────────
                      Container(
                        width: 18.w,
                        height: 18.w,
                        decoration: BoxDecoration(
                          color: Ax.orangeBg,
                          borderRadius: BorderRadius.circular(5.w),
                          border: Border.all(
                            color: kBrandOrange.withValues(alpha: 0.18),
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.verified_user_rounded,
                          size: 26.sp,
                          color: Ax.orangeText,
                        ),
                      ),
                      SizedBox(height: 2.5.h),

                      // ── Title ─────────────────────────────────────────────
                      Text(
                        'two_factor_verification_title'.tr(context),
                        style: TextStyle(
                          fontSize: 26.sp,
                          fontWeight: FontWeight.w900,
                          color: Ax.ink,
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
                                  color: Ax.ink,
                                ),
                              ),
                            ],
                          ),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w500,
                            color: Ax.muted,
                            height: 1.6,
                          ),
                        )
                      else
                        Text(
                          'otp_sending_now'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w500,
                            color: Ax.muted,
                            height: 1.6,
                          ),
                        ),
                      SizedBox(height: 4.5.h),

                      // ── Body ─────────────────────────────────────────────────────
                      if (_isLoading && !_otpSent)
                        const Center(
                          child: CircularProgressIndicator(
                            color: kBrandOrange,
                          ),
                        )
                      else ...[
                        // OTP input — 6 separate boxes over one hidden field.
                        // Logic unchanged: still reads/writes _otpCtrl (max 6
                        // digits); the boxes are just a visual overlay.
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _otpFocus.requestFocus(),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Real input — invisible & tiny, drives the boxes.
                              SizedBox(
                                width: 1,
                                height: 1,
                                child: Opacity(
                                  opacity: 0,
                                  child: TextField(
                                    controller: _otpCtrl,
                                    focusNode: _otpFocus,
                                    keyboardType: TextInputType.number,
                                    textDirection: TextDirection.ltr,
                                    autofocus: true,
                                    showCursor: false,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    maxLength: 6,
                                    decoration: const InputDecoration(
                                      counterText: '',
                                      border: InputBorder.none,
                                    ),
                                  ),
                                ),
                              ),
                              // Visible digit boxes.
                              //
                              // Left to right in both languages. A code is
                              // read and typed as one number; under the Arabic
                              // Directionality the first digit landed in the
                              // right-hand box, so "123456" showed as 654321
                              // reading the row the way the SMS shows it.
                              ValueListenableBuilder<TextEditingValue>(
                                valueListenable: _otpCtrl,
                                builder: (context, value, _) {
                                  final text = value.text;
                                  return Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Row(
                                      children: List.generate(6, (i) {
                                        final filled = i < text.length;
                                        final isActive = i == text.length;
                                        return Expanded(
                                          child: Padding(
                                            padding: EdgeInsets.only(
                                              right: i < 5 ? 2.2.w : 0,
                                            ),
                                            child: _OtpBox(
                                              digit: filled ? text[i] : null,
                                              active: isActive,
                                            ),
                                          ),
                                        );
                                      }),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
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
                              color: Ax.dangerBg,
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.error_outline_rounded,
                                  size: 16.sp,
                                  color: Ax.danger,
                                ),
                                SizedBox(width: 2.w),
                                Expanded(
                                  child: Text(
                                    _error!,
                                    style: TextStyle(
                                      fontSize: 13.sp,
                                      color: Ax.danger,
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
                                    Icon(
                                      Icons.schedule_rounded,
                                      size: 15.sp,
                                      color: Ax.muted,
                                    ),
                                    SizedBox(width: 1.5.w),
                                    Text(
                                      'otp_resend_in_seconds'.trP(
                                        context,
                                        {'seconds': _resendSeconds},
                                      ),
                                      style: TextStyle(
                                        fontSize: 13.5.sp,
                                        fontWeight: FontWeight.w600,
                                        color: Ax.muted,
                                      ),
                                    ),
                                  ],
                                )
                              : TextButton.icon(
                                  onPressed: _isLoading
                                      ? null
                                      : () => _sendOtp(isResend: true),
                                  icon: Icon(
                                    Icons.refresh_rounded,
                                    size: 17.sp,
                                    color: Ax.orangeText,
                                  ),
                                  label: Text(
                                    'otp_resend_code'.tr(context),
                                    style: TextStyle(
                                      fontSize: 14.sp,
                                      fontWeight: FontWeight.w800,
                                      color: Ax.orangeText,
                                    ),
                                  ),
                                ),
                        ),
                        SizedBox(height: 4.h),

                        // Confirm button
                        DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            boxShadow: _isLoading ? null : Ax.orangeShadow,
                          ),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _verifyOtp,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kBrandOrange,
                                disabledBackgroundColor: Ax.fill,
                                padding: EdgeInsets.symmetric(vertical: 2.3.h),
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
                                        color: Ax.ink,
                                        strokeWidth: 2.5,
                                      ),
                                    )
                                  : Text(
                                      'confirm_and_login'.tr(context),
                                      style: TextStyle(
                                        fontSize: 17.sp,
                                        fontWeight: FontWeight.w800,
                                        // Navy: white on this orange is 2.8:1.
                                        color: Ax.onOrange,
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
                                color: Ax.muted,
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
    );
  }
}

/// One digit of the code.
///
/// Empty boxes sit back on the grey fill; a typed digit gets a white box with
/// a navy edge; the box waiting for the next digit is outlined in orange with
/// a soft halo and a caret, so it is obvious where typing lands.
class _OtpBox extends StatelessWidget {
  const _OtpBox({required this.digit, required this.active});

  final String? digit;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final filled = digit != null;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      height: 8.h,
      decoration: BoxDecoration(
        color: filled || active ? Colors.white : Ax.fill,
        borderRadius: BorderRadius.circular(3.5.w),
        border: Border.all(
          color: active
              ? kBrandOrange
              : filled
                  ? Ax.ink.withValues(alpha: 0.7)
                  : Ax.line,
          width: active ? 2 : 1.4,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: kBrandOrange.withValues(alpha: 0.16),
                  spreadRadius: 3,
                ),
              ]
            : filled
                ? Ax.cardShadow
                : const [],
      ),
      alignment: Alignment.center,
      child: filled
          ? Transform.translate(
              // Tajawal keeps a deep Arabic descent (357/1000 em) under its
              // digits, so a centred line box leaves them ~0.18 em high.
              offset: Offset(0, 26.sp * 0.18),
              child: Text(
                digit!,
                style: TextStyle(
                  fontSize: 26.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.ink,
                  height: 1,
                ),
              ),
            )
          : active
              ? Container(
                  width: 2.5,
                  height: 3.h,
                  decoration: BoxDecoration(
                    color: kBrandOrange,
                    borderRadius: BorderRadius.circular(2),
                  ),
                )
              : null,
    );
  }
}
