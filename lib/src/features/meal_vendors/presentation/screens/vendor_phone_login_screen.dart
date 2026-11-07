import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/router/app_router.dart'
    show beginPhoneAuthFlow, endPhoneAuthFlow, isPhoneAuthFlowPending;
import '../../../../core/utils/otp_rate_limiter.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../auth/presentation/screens/forgot_phone_screen.dart'
    show PendingPhoneVerification;

/// Kitchen sign-in: phone number → SMS code. No password.
///
/// The number must be the one the Super Admin registered in createMealVendor
/// (that call creates the Auth user with phoneNumber and writes a vendor
/// users/{uid} doc). Phone sign-in would otherwise quietly CREATE a new Auth
/// account for any number — so right after the code is accepted we check the
/// user doc, and an unknown number is deleted and signed out on the spot.
///
/// The router leaves /vendor_login alone (same exception as /forgot_phone):
/// this screen decides where to go once it has checked the role.
class VendorPhoneLoginScreen extends ConsumerStatefulWidget {
  const VendorPhoneLoginScreen({super.key});

  @override
  ConsumerState<VendorPhoneLoginScreen> createState() => _VendorPhoneLoginScreenState();
}

class _VendorPhoneLoginScreenState extends ConsumerState<VendorPhoneLoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  bool _otpStep = false;
  bool _busy = false;
  String? _error;
  String? _verificationId;
  int? _resendToken;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    // Came back from a reCAPTCHA hop that disposed the old State.
    if (PendingPhoneVerification.hasCode) {
      _verificationId = PendingPhoneVerification.verificationId;
      _resendToken = PendingPhoneVerification.resendToken;
      _phone.text = PendingPhoneVerification.phone;
      _otpStep = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  String _authError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-phone-number':
        return L.t('That number is not valid', 'الرقم مش صحيح');
      case 'too-many-requests':
      case 'quota-exceeded':
        return L.t('Too many attempts — try again later', 'محاولات كثير، جرّب بعد شوي');
      case 'invalid-verification-code':
        return L.t('Wrong code', 'الرمز غلط');
      case 'session-expired':
      case 'code-expired':
        return L.t('The code expired — send a new one', 'الرمز انتهى، ابعت واحد جديد');
      case 'network-request-failed':
        return L.t('No connection', 'ما في إنترنت');
      case 'invalid-app-credential':
      case 'app-not-authorized':
      case 'missing-client-identifier':
      case 'missing-recaptcha-token':
      case 'captcha-check-failed':
      case 'web-context-cancelled':
        return L.t(
          'The app could not be verified to send the SMS on this device (${e.code}).',
          'التطبيق ما قدر يتحقق من الجهاز عشان يبعت الرسالة (${e.code}).',
        );
      case 'operation-not-allowed':
        return L.t('Phone sign-in is turned off in Firebase (${e.code}).',
            'الدخول بالهاتف مش مفعّل بـ Firebase (${e.code}).');
      default:
        // The code is shown so a failure can be traced instead of guessed.
        return L.t('Something went wrong (${e.code}) — try again',
            'صار خطأ (${e.code})، جرّب كمان مرة');
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _resendIn = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted || _resendIn <= 1) {
        t.cancel();
        if (mounted) setState(() => _resendIn = 0);
        return;
      }
      setState(() => _resendIn--);
    });
  }

  Future<void> _send({bool resend = false}) async {
    final phone = normalizePhone(_phone.text);
    if (phone.length < 10) {
      setState(() => _error = L.t('Enter your kitchen number', 'اكتب رقم المطبخ'));
      return;
    }
    if (!OtpRateLimiter.canSend(phone)) {
      final mins = (OtpRateLimiter.secondsUntilReset(phone) / 60).ceil().clamp(1, 999);
      setState(() => _error = L.t('Try again in $mins min', 'جرّب بعد $mins دقيقة'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    // Ask first, sign in second. A number that belongs to a player or coach
    // must never be signed in here — even for a moment, the router would
    // take that account to its own home before we could sign it out.
    if (!resend) {
      String status = 'vendor';
      try {
        final r = await FirebaseFunctions.instanceFor(region: 'us-central1')
            .httpsCallable('checkVendorLoginPhone')
            .call({'phone': phone});
        status = '${(r.data as Map?)?['status'] ?? 'vendor'}';
      } catch (_) {
        // Server unreachable / not deployed yet: fall back to the check
        // after sign-in below rather than blocking every kitchen.
      }
      if (!mounted) return;
      if (status != 'vendor') {
        setState(() {
          _busy = false;
          _error = switch (status) {
            'other' => L.t(
                'This number belongs to a player or coach account, not a kitchen. Use the kitchen\'s own number, or sign in with email.',
                'هالرقم مربوط بحساب لاعب أو مدرب، مش مطبخ. استعمل رقم المطبخ نفسه، أو ادخل بالإيميل.',
              ),
            'invalid' => L.t('That number is not valid', 'الرقم مش صحيح'),
            _ => L.t(
                'This number is not registered as a kitchen. Ask NEXUS to link it, or sign in with email.',
                'هالرقم مش مسجّل كمطبخ. اطلب من NEXUS يربطه، أو ادخل بالإيميل.',
              ),
          };
        });
        return;
      }
    }

    PendingPhoneVerification.expectHop();
    await ref.read(authRepositoryProvider).verifyPhoneNumber(
      phoneNumber: phone,
      forceResendingToken: resend ? _resendToken : null,
      timeout: const Duration(seconds: 60),
      verificationCompleted: _signIn,
      verificationFailed: (e) {
        debugPrint('[VendorLogin] verificationFailed: ${e.code} ${e.message}');
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = _authError(e);
        });
      },
      codeSent: (id, token) {
        OtpRateLimiter.recordSend(phone);
        // Before the mounted check — see PendingPhoneVerification.
        PendingPhoneVerification.verificationId = id;
        PendingPhoneVerification.resendToken = token;
        PendingPhoneVerification.phone = phone;
        if (!mounted) return;
        setState(() {
          _verificationId = id;
          _resendToken = token;
          _busy = false;
          _otpStep = true;
        });
        _startCountdown();
      },
      codeAutoRetrievalTimeout: (id) {
        PendingPhoneVerification.verificationId = id;
        _verificationId = id;
      },
    );
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    final vid = _verificationId;
    if (vid == null || code.length < 6) {
      setState(() => _error = L.t('Enter the 6-digit code', 'اكتب الرمز (٦ أرقام)'));
      return;
    }
    await _signIn(PhoneAuthProvider.credential(verificationId: vid, smsCode: code));
  }

  Future<void> _signIn(PhoneAuthCredential cred) async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // The code signs this device in before it is known to be a kitchen's —
    // see beginAuthFlow in app_router.
    beginPhoneAuthFlow();
    try {
      final res = await ref.read(authRepositoryProvider).signInWithCredential(cred);
      final user = res.user;
      if (user == null) throw Exception('no user');

      var isVendor = false;
      if (res.additionalUserInfo?.isNewUser != true) {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        final role = '${doc.data()?['role'] ?? ''}'.toLowerCase();
        isVendor = doc.exists && (role == 'vendor' || role == 'meal_vendor');
      }

      if (!isVendor) {
        // A number nobody registered: phone sign-in just created an empty
        // Auth account for it. Remove it so nothing is left behind.
        if (res.additionalUserInfo?.isNewUser ?? false) {
          try {
            await user.delete();
          } catch (e, st) {
            reportSilentError(e, st, 'vendor.login.deleteNewUser');
          }
        }
        await _signOutOfFlow();
        PendingPhoneVerification.clear();
        if (!mounted) return;
        setState(() {
          _busy = false;
          _otpStep = false;
          _code.clear();
          _error = L.t(
            'This number is not registered as a kitchen. Ask NEXUS for access.',
            'هالرقم مش مسجّل كمطبخ. تواصل مع NEXUS عشان يفعّلولك.',
          );
        });
        return;
      }

      PendingPhoneVerification.clear();
      // A confirmed kitchen: a real sign-in from here on.
      endPhoneAuthFlow();
      if (!mounted) return;
      context.go('/vendor');
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _authError(e);
      });
    } catch (e) {
      debugPrint('[VendorLogin] sign-in failed: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = L.t('Something went wrong, try again', 'صار خطأ، جرّب كمان مرة');
      });
    }
  }

  Future<void> _back() async {
    if (_busy) return;
    if (_otpStep) {
      setState(() {
        _otpStep = false;
        _error = null;
      });
      PendingPhoneVerification.clear();
      return;
    }
    if (!await _signOutOfFlow()) return;
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/onboarding_gym');
    }
  }

  /// Ends the code's sign-in if the flow did not get to finish it. Popping a
  /// route does not run the router's redirect, so leaving with the session
  /// alive used to be picked up as a real sign-in by the next refresh.
  Future<bool> _signOutOfFlow() async {
    // Only a session THIS screen's code started. A requester who was already
    // signed in (sent here from /trial_status) keeps theirs.
    if (!isPhoneAuthFlowPending) return true;
    try {
      if (ref.read(authRepositoryProvider).currentUser != null) {
        await ref.read(authRepositoryProvider).endSession();
      }
    } catch (_) {
      return false;
    }
    endPhoneAuthFlow();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // The system back button takes the same path as the arrow.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _back();
      },
      child: Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        // ── Pinned navy header ──────────────────────────────────────────────
        Container(
          width: double.infinity,
          color: Ax.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 3.h),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  onPressed: _back,
                  icon: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20.sp),
                ),
                SizedBox(height: 1.h),
                Container(
                  padding: EdgeInsets.all(3.w),
                  decoration: BoxDecoration(
                    color: Ax.orange,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.storefront_rounded, color: Colors.white, size: 22.sp),
                ),
                SizedBox(height: 1.6.h),
                Text(L.t('Kitchen sign-in', 'دخول المطبخ'),
                    style: TextStyle(
                        color: Colors.white, fontSize: 22.sp, fontWeight: FontWeight.w900)),
                SizedBox(height: 0.6.h),
                Text(
                  _otpStep
                      ? L.t('We sent a code to ${_phone.text}',
                          'بعتنالك رمز على \u2066${normalizePhone(_phone.text)}\u2069')
                      : L.t('Use the number NEXUS registered for your kitchen',
                          'استعمل الرقم يلي سجّلته NEXUS لمطبخك'),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 14.sp),
                ),
              ]),
            ),
          ),
        ),

        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 4.h),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: EdgeInsets.all(4.w),
                decoration: Ax.card,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(
                    _otpStep ? L.t('SMS code', 'رمز التحقق') : L.t('Phone number', 'رقم الهاتف'),
                    style: TextStyle(
                        fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft),
                  ),
                  SizedBox(height: 1.h),
                  if (!_otpStep)
                    _field(
                      controller: _phone,
                      hint: '07X XXX XXXX',
                      icon: Icons.phone_rounded,
                      keyboard: TextInputType.phone,
                      onSubmit: () => _send(),
                    )
                  else
                    _field(
                      controller: _code,
                      hint: '••••••',
                      icon: Icons.lock_rounded,
                      keyboard: TextInputType.number,
                      maxLength: 6,
                      center: true,
                      onSubmit: _verify,
                    ),
                  if (_error != null) ...[
                    SizedBox(height: 1.2.h),
                    Container(
                      padding: EdgeInsets.all(3.w),
                      decoration: BoxDecoration(
                        color: Ax.dangerBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_error!,
                          style: TextStyle(
                              color: Ax.danger, fontSize: 13.5.sp, fontWeight: FontWeight.w700)),
                    ),
                  ],
                  SizedBox(height: 2.h),
                  SizedBox(
                    height: 6.5.h,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Ax.orange,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _busy ? null : (_otpStep ? _verify : () => _send()),
                      child: _busy
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                            )
                          : Text(
                              _otpStep ? L.t('Sign in', 'دخول') : L.t('Send code', 'ابعت الرمز'),
                              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
                            ),
                    ),
                  ),
                  if (_otpStep) ...[
                    SizedBox(height: 1.h),
                    TextButton(
                      onPressed: _busy || _resendIn > 0 ? null : () => _send(resend: true),
                      child: Text(
                        _resendIn > 0
                            ? L.t('Resend in ${_resendIn}s', 'إعادة الإرسال بعد $_resendIn ث')
                            : L.t('Resend code', 'ابعت الرمز مرة ثانية'),
                        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ]),
              ),
              SizedBox(height: 2.5.h),
              Center(
                child: TextButton(
                  onPressed: () => context.push('/login'),
                  child: Text(
                    L.t('Have an email account? Sign in with email',
                        'عندك حساب بالإيميل؟ ادخل بالإيميل'),
                    style: TextStyle(
                        fontSize: 13.5.sp, color: Ax.muted, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required TextInputType keyboard,
    required VoidCallback onSubmit,
    int? maxLength,
    bool center = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      textDirection: TextDirection.ltr,
      textAlign: center ? TextAlign.center : TextAlign.start,
      maxLength: maxLength,
      inputFormatters: keyboard == TextInputType.number
          ? [FilteringTextInputFormatter.digitsOnly]
          : null,
      onSubmitted: (_) => onSubmit(),
      style: TextStyle(
        fontSize: center ? 20.sp : 16.sp,
        fontWeight: FontWeight.w800,
        color: Ax.ink,
        letterSpacing: center ? 8 : 0,
      ),
      decoration: InputDecoration(
        counterText: '',
        hintText: hint,
        hintStyle: TextStyle(color: Ax.faint, fontSize: 15.sp),
        prefixIcon: Icon(icon, color: Ax.muted, size: 18.sp),
        filled: true,
        fillColor: Ax.fill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
