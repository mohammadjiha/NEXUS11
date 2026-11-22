import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/utils/report_error.dart';
import '../../../core/widgets/otp_code_boxes.dart';
import '../data/auth_repository.dart' show authRepositoryProvider;

/// Firebase keeps the first-factor session inside the resolver. No signed-in
/// application session is issued until resolveSignIn accepts the SMS proof.
Future<UserCredential> resolveMfaChallenge(
  BuildContext context,
  MultiFactorResolver resolver, {
  required Future<bool> signInFinished,
}) {
  final proof = Completer<UserCredential>();
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/mfa_challenge'),
    builder: (_) =>
        _MfaChallengeScreen(resolver: resolver, onVerified: proof.complete),
  );
  navigator.push(route).then((_) {
    if (!proof.isCompleted) {
      proof.completeError(FirebaseAuthException(code: 'user-cancelled'));
    }
  });
  signInFinished.then((success) {
    // Successful navigation removes this pageless route together with the
    // login page. Keep it covering login while profile checks are pending.
    if (!success && route.isActive) navigator.removeRoute(route);
  });
  return proof.future;
}

class _MfaChallengeScreen extends ConsumerStatefulWidget {
  const _MfaChallengeScreen({required this.resolver, required this.onVerified});

  final MultiFactorResolver resolver;
  final ValueChanged<UserCredential> onVerified;

  @override
  ConsumerState<_MfaChallengeScreen> createState() => _MfaChallengeScreenState();
}

class _MfaChallengeScreenState extends ConsumerState<_MfaChallengeScreen> {
  final _code = TextEditingController();
  final _focusNode = FocusNode();

  String? _verificationId;
  String? _error;
  int? _resendToken;
  int _resendSeconds = 0;
  bool _busy = false;
  bool _resolving = false;
  bool _finished = false;
  Timer? _sendTimeout;
  Timer? _resendTimer;

  PhoneMultiFactorInfo? get _phoneInfo =>
      widget.resolver.hints.whereType<PhoneMultiFactorInfo>().firstOrNull;

  @override
  void initState() {
    super.initState();
    _code.addListener(_refreshCodeState);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _send();
    });
  }

  @override
  void dispose() {
    _sendTimeout?.cancel();
    _resendTimer?.cancel();
    _code
      ..removeListener(_refreshCodeState)
      ..dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _refreshCodeState() {
    if (mounted) setState(() {});
  }

  Future<void> _send({bool isResend = false}) async {
    final phone = _phoneInfo;
    if (phone == null) {
      setState(
        () => _error = L.t(
          'Contact support to recover your second factor.',
          'تواصل مع الدعم لاسترجاع وسيلة التحقق.',
        ),
      );
      return;
    }

    _sendTimeout?.cancel();
    _resendTimer?.cancel();
    setState(() {
      _busy = true;
      _error = null;
      if (isResend) {
        _verificationId = null;
        _code.clear();
      }
    });

    // reCAPTCHA may need a browser round-trip on a locally installed debug
    // APK, so do not report a network failure while that page is still open.
    _sendTimeout = Timer(const Duration(seconds: 90), () {
      if (mounted && !_finished && _verificationId == null) {
        _failed('network-request-failed');
      }
    });

    try {
      await ref.read(authRepositoryProvider).verifyPhoneNumber(
        multiFactorSession: widget.resolver.session,
        multiFactorInfo: phone,
        forceResendingToken: isResend ? _resendToken : null,
        timeout: const Duration(seconds: 60),
        // Do not silently resolve a login through Android auto-verification.
        verificationCompleted: (_) {},
        verificationFailed: (e) => _failed(e.code),
        codeSent: (id, token) {
          _sendTimeout?.cancel();
          if (!mounted || _finished) return;
          setState(() {
            _verificationId = id;
            _resendToken = token;
            _busy = false;
          });
          _startResendCountdown();
          _focusNode.requestFocus();
        },
        codeAutoRetrievalTimeout: (id) {
          _sendTimeout?.cancel();
          if (!mounted || _finished) return;
          setState(() {
            _verificationId ??= id;
            _busy = false;
          });
        },
      );
    } on FirebaseAuthException catch (e) {
      _failed(e.code);
    } catch (e, st) {
      reportSilentError(e, st, 'auth.mfa.send');
      _failed('network-request-failed');
    }
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _resendSeconds--;
        if (_resendSeconds <= 0) timer.cancel();
      });
    });
  }

  void _failed(String code) {
    _sendTimeout?.cancel();
    if (!mounted || _finished) return;
    setState(() {
      _busy = false;
      _error = _errorMessage(code);
    });
  }

  String _errorMessage(String code) => switch (code) {
    'invalid-verification-code' => L.t(
      'The verification code is incorrect.',
      'رمز التحقق غير صحيح.',
    ),
    'session-expired' => L.t(
      'The code expired. Request a new code.',
      'انتهت صلاحية الرمز. اطلب رمزاً جديداً.',
    ),
    'too-many-requests' => L.t(
      'Too many attempts. Try again later.',
      'محاولات كثيرة. حاول لاحقاً.',
    ),
    'missing-client-identifier' ||
    'missing-recaptcha-token' ||
    'captcha-check-failed' ||
    'app-not-authorized' => L.t(
      'App verification did not finish. Try again.',
      'لم يكتمل التحقق من التطبيق. حاول مرة أخرى.',
    ),
    _ => L.t(
      'Verification failed. Try again ($code).',
      'تعذّر التحقق. حاول مرة ثانية ($code).',
    ),
  };

  void _verifyCode() {
    final id = _verificationId;
    final code = _code.text.trim();
    if (_busy || id == null || !RegExp(r'^\d{6}$').hasMatch(code)) return;
    _resolve(PhoneAuthProvider.credential(verificationId: id, smsCode: code));
  }

  Future<void> _resolve(PhoneAuthCredential credential) async {
    if (_resolving || _finished || !mounted) return;
    _resolving = true;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.resolver.resolveSignIn(
        PhoneMultiFactorGenerator.getAssertion(credential),
      );
      _finished = true;
      _sendTimeout?.cancel();
      _resendTimer?.cancel();
      _focusNode.unfocus();
      widget.onVerified(result);
    } on FirebaseAuthException catch (e) {
      _failed(e.code);
    } catch (e, st) {
      reportSilentError(e, st, 'auth.mfa.resolve');
      _failed('network-request-failed');
    } finally {
      _resolving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final phone = _phoneInfo?.phoneNumber;
    final hasCodeRequest = _verificationId != null;
    final canVerify =
        !_busy && hasCodeRequest && RegExp(r'^\d{6}$').hasMatch(_code.text);

    return PopScope(
      canPop: !_resolving && !_finished,
      child: Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 3.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton.filledTonal(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back),
                    color: Hp.ink,
                    style: IconButton.styleFrom(backgroundColor: Hp.fill),
                  ),
                  SizedBox(height: 5.h),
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
                    child: Icon(
                      Icons.verified_user_outlined,
                      size: 30.sp,
                      color: Hp.orangeText,
                    ),
                  ),
                  SizedBox(height: 3.h),
                  Text(
                    L.t('Two-step verification', 'التحقق بخطوتين'),
                    style: TextStyle(
                      fontSize: 27.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  Text(
                    hasCodeRequest
                        ? L.t(
                            'Enter the 6-digit code sent to ${phone ?? 'your phone'}.',
                            'أدخل رمز التحقق من 6 أرقام المرسل إلى ${phone ?? 'رقمك المسجّل'}.',
                          )
                        : L.t(
                            'Complete app verification to receive your code.',
                            'أكمل التحقق من التطبيق لاستلام الرمز.',
                          ),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w500,
                      color: Hp.muted,
                      height: 1.6,
                    ),
                  ),
                  SizedBox(height: 5.h),
                  if (_busy && !hasCodeRequest)
                    Center(
                      child: Column(
                        children: [
                          const CircularProgressIndicator(color: Hp.orange),
                          SizedBox(height: 2.h),
                          Text(
                            L.t(
                              'Sending verification code...',
                              'جاري إرسال رمز التحقق...',
                            ),
                            style: TextStyle(color: Hp.muted, fontSize: 14.sp),
                          ),
                        ],
                      ),
                    )
                  else if (hasCodeRequest) ...[
                    OtpCodeBoxes(
                      controller: _code,
                      focusNode: _focusNode,
                      onCompleted: (_) => _verifyCode(),
                    ),
                    SizedBox(height: 2.h),
                  ],
                  if (_error != null) ...[
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.5.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.dangerBg,
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Hp.danger,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.sp,
                        ),
                      ),
                    ),
                    SizedBox(height: 2.h),
                  ],
                  if (hasCodeRequest)
                    Center(
                      child: _resendSeconds > 0
                          ? Text(
                              L.t(
                                'Resend in $_resendSeconds seconds',
                                'إعادة الإرسال خلال $_resendSeconds ثانية',
                              ),
                              style: TextStyle(
                                color: Hp.muted,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.sp,
                              ),
                            )
                          : TextButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _send(isResend: true),
                              icon: const Icon(Icons.refresh),
                              label: Text(
                                L.t('Resend code', 'إعادة إرسال الرمز'),
                              ),
                            ),
                    )
                  else if (!_busy)
                    Center(
                      child: TextButton.icon(
                        onPressed: _send,
                        icon: const Icon(Icons.refresh),
                        label: Text(L.t('Try again', 'حاول مرة أخرى')),
                      ),
                    ),
                  SizedBox(height: 4.h),
                  if (hasCodeRequest)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: canVerify ? _verifyCode : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Hp.orange,
                          disabledBackgroundColor: Hp.fill,
                          foregroundColor: Hp.onOrange,
                          padding: EdgeInsets.symmetric(vertical: 2.2.h),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(99),
                          ),
                          elevation: 0,
                        ),
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Hp.onOrange,
                                ),
                              )
                            : Text(
                                L.t(
                                  'Verify and sign in',
                                  'تأكيد وتسجيل الدخول',
                                ),
                                style: TextStyle(
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                    ),
                  SizedBox(height: 1.5.h),
                  Center(
                    child: TextButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: Text(
                        L.t('Cancel', 'إلغاء'),
                        style: TextStyle(
                          color: Hp.muted,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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
}
