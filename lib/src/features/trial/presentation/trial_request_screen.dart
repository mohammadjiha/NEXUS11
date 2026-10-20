import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/design/nexus_athletic.dart';
import '../../../core/utils/otp_rate_limiter.dart';
import '../../../core/utils/phone_utils.dart';
import '../../auth/presentation/screens/forgot_phone_screen.dart'
    show PendingPhoneVerification;
import '../data/trial_service.dart';
import '../domain/trial_info.dart';

/// What was typed, kept across the reCAPTCHA browser hop — that hop can
/// dispose this screen's State, and the person should not type it all again.
class _TrialDraft {
  static String name = '';
  static String phone = '';
  static String city = '';
  static String goal = '';
  static String goalNote = '';

  static void clear() {
    name = phone = city = goal = goalNote = '';
  }
}

/// «طلب تجربة NEXUS»: a few details, the phone number proven by an SMS code,
/// and the request goes to the NEXUS team. Nothing opens until a super admin
/// approves it.
///
/// The router leaves /trial_request alone (same exception as /vendor_login):
/// the SMS sign-in makes the person "signed in" before their request exists,
/// and this screen decides where to go once it has sent it.
class TrialRequestScreen extends StatefulWidget {
  const TrialRequestScreen({super.key});

  @override
  State<TrialRequestScreen> createState() => _TrialRequestScreenState();
}

class _TrialRequestScreenState extends State<TrialRequestScreen> {
  final _name = TextEditingController(text: _TrialDraft.name);
  final _phone = TextEditingController(text: _TrialDraft.phone);
  final _city = TextEditingController(text: _TrialDraft.city);
  final _goalNote = TextEditingController(text: _TrialDraft.goalNote);
  final _code = TextEditingController();
  String _goal = _TrialDraft.goal;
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
    if (PendingPhoneVerification.hasCode && _TrialDraft.name.isNotEmpty) {
      _verificationId = PendingPhoneVerification.verificationId;
      _resendToken = PendingPhoneVerification.resendToken;
      _otpStep = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_name, _phone, _city, _goalNote, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  void _saveDraft() {
    _TrialDraft.name = _name.text;
    _TrialDraft.phone = _phone.text;
    _TrialDraft.city = _city.text;
    _TrialDraft.goal = _goal;
    _TrialDraft.goalNote = _goalNote.text;
  }

  String _authError(FirebaseAuthException e) => switch (e.code) {
        'invalid-phone-number' => 'الرقم مش صحيح',
        'too-many-requests' || 'quota-exceeded' => 'محاولات كثير، جرّب بعد شوي',
        'invalid-verification-code' => 'الرمز غلط',
        'session-expired' || 'code-expired' => 'الرمز انتهى، ابعت واحد جديد',
        'network-request-failed' => 'ما في إنترنت',
        _ => 'صار خطأ (${e.code})، جرّب كمان مرة',
      };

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

  String? _validateForm() {
    if (_name.text.trim().length < 2) return 'اكتب اسمك';
    if (normalizePhone(_phone.text).length < 10) return 'اكتب رقم هاتفك';
    if (!kTrialGoals.containsKey(_goal)) return 'اختر هدفك من التطبيق';
    return null;
  }

  Future<void> _send({bool resend = false}) async {
    final invalid = _validateForm();
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    final phone = normalizePhone(_phone.text);
    if (!OtpRateLimiter.canSend(phone)) {
      final mins = (OtpRateLimiter.secondsUntilReset(phone) / 60).ceil().clamp(1, 999);
      setState(() => _error = 'جرّب بعد $mins دقيقة');
      return;
    }
    _saveDraft();
    setState(() {
      _busy = true;
      _error = null;
    });

    // Ask first, sign in second: a member's number must never be signed in
    // here, or their own home would open under this screen.
    if (!resend) {
      String status = 'ok';
      try {
        status = await TrialService.checkPhone(phone);
      } catch (_) {
        // Unreachable: the server checks again when the request is sent.
      }
      if (!mounted) return;
      if (status != 'ok') {
        setState(() {
          _busy = false;
          _error = switch (status) {
            'account' => 'هالرقم عنده حساب بـ NEXUS. سجّل دخولك بدل طلب تجربة.',
            'limit' => 'وصلت للحد الأقصى من طلبات التجربة لهذا الرقم. تواصل مع NEXUS.',
            _ => 'الرقم مش صحيح',
          };
        });
        return;
      }
    }

    PendingPhoneVerification.expectHop();
    await FirebaseAuth.instance.verifyPhoneNumber(
      phoneNumber: phone,
      forceResendingToken: resend ? _resendToken : null,
      timeout: const Duration(seconds: 60),
      verificationCompleted: _signInAndSubmit,
      verificationFailed: (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = _authError(e);
        });
      },
      codeSent: (id, token) {
        OtpRateLimiter.recordSend(phone);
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
      setState(() => _error = 'اكتب الرمز (٦ أرقام)');
      return;
    }
    await _signInAndSubmit(
        PhoneAuthProvider.credential(verificationId: vid, smsCode: code));
  }

  Future<void> _signInAndSubmit(PhoneAuthCredential cred) async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await FirebaseAuth.instance.signInWithCredential(cred);
      final user = res.user;
      if (user == null) throw Exception('no user');

      // The number turned out to be an existing account's: sign straight
      // back out — this screen is not a way into somebody's account.
      if (res.additionalUserInfo?.isNewUser != true) {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        if (doc.exists) {
          await FirebaseAuth.instance.signOut();
          PendingPhoneVerification.clear();
          if (!mounted) return;
          setState(() {
            _busy = false;
            _otpStep = false;
            _code.clear();
            _error = 'هالرقم عنده حساب بـ NEXUS. سجّل دخولك بدل طلب تجربة.';
          });
          return;
        }
      }

      await TrialService.submit(
        name: _name.text.trim(),
        city: _city.text.trim().isEmpty ? null : _city.text.trim(),
        goal: _goal,
        goalNote: _goalNote.text.trim().isEmpty ? null : _goalNote.text.trim(),
      );
      PendingPhoneVerification.clear();
      _TrialDraft.clear();
      if (!mounted) return;
      context.go('/trial_status');
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _authError(e);
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message ?? 'صار خطأ، جرّب كمان مرة';
      });
    } catch (e) {
      debugPrint('[TrialRequest] failed: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'صار خطأ، جرّب كمان مرة';
      });
    }
  }

  void _back() {
    if (_otpStep) {
      setState(() {
        _otpStep = false;
        _error = null;
      });
      PendingPhoneVerification.clear();
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/onboarding');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Ax.ground,
        body: Column(children: [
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
                  Text('طلب تجربة NEXUS',
                      style: TextStyle(
                          color: Colors.white, fontSize: 22.sp, fontWeight: FontWeight.w900)),
                  SizedBox(height: 0.6.h),
                  Text(
                    _otpStep
                        ? 'بعتنالك رمز على \u2066${normalizePhone(_phone.text)}\u2069'
                        : 'عبّي معلوماتك وتحقق من رقمك. فريق NEXUS بيراجع طلبك وبيرد عليك.',
                    style: TextStyle(color: Ax.onHeroMuted, fontSize: 14.sp, height: 1.5),
                  ),
                ]),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 4.h),
              child: Container(
                padding: EdgeInsets.all(4.w),
                decoration: Ax.card,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_otpStep) ..._formFields() else ..._otpFields(),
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
                                color: Ax.danger,
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w700)),
                      ),
                    ],
                    SizedBox(height: 2.h),
                    SizedBox(
                      height: 6.5.h,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Ax.orange,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: _busy ? null : (_otpStep ? _verify : () => _send()),
                        child: _busy
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2.5, color: Colors.white),
                              )
                            : Text(
                                _otpStep ? 'تحقق وأرسل الطلب' : 'تحقق من رقمي',
                                style: TextStyle(
                                    fontSize: 16.sp, fontWeight: FontWeight.w900),
                              ),
                      ),
                    ),
                    if (_otpStep) ...[
                      SizedBox(height: 1.h),
                      TextButton(
                        onPressed:
                            _busy || _resendIn > 0 ? null : () => _send(resend: true),
                        child: Text(
                          _resendIn > 0
                              ? 'إعادة الإرسال بعد $_resendIn ث'
                              : 'ابعت الرمز مرة ثانية',
                          style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  List<Widget> _formFields() => [
        _label('الاسم'),
        _field(_name, hint: 'اسمك', icon: Icons.person_rounded),
        SizedBox(height: 1.6.h),
        _label('رقم الهاتف'),
        _field(_phone,
            hint: '07X XXX XXXX',
            icon: Icons.phone_rounded,
            keyboard: TextInputType.phone,
            ltr: true),
        SizedBox(height: 1.6.h),
        _label('المدينة (اختياري)'),
        _field(_city, hint: 'مثلاً عمّان', icon: Icons.location_city_rounded),
        SizedBox(height: 1.6.h),
        _label('هدفك من التطبيق'),
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            for (final e in kTrialGoals.entries)
              ChoiceChip(
                label: Text(e.value, style: TextStyle(fontSize: 13.5.sp)),
                selected: _goal == e.key,
                selectedColor: Ax.orangeBg,
                onSelected: (_) => setState(() => _goal = e.key),
              ),
          ],
        ),
        if (_goal == 'other') ...[
          SizedBox(height: 1.2.h),
          _field(_goalNote, hint: 'احكيلنا باختصار', icon: Icons.edit_note_rounded),
        ],
      ];

  List<Widget> _otpFields() => [
        _label('رمز التحقق'),
        TextField(
          controller: _code,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onSubmitted: (_) => _verify(),
          style: TextStyle(
              fontSize: 20.sp, fontWeight: FontWeight.w800, color: Ax.ink, letterSpacing: 8),
          decoration: _decoration('••••••', Icons.lock_rounded),
        ),
      ];

  Widget _label(String text) => Padding(
        padding: EdgeInsets.only(bottom: 0.8.h),
        child: Text(text,
            style: TextStyle(
                fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft)),
      );

  InputDecoration _decoration(String hint, IconData icon) => InputDecoration(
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
      );

  Widget _field(
    TextEditingController controller, {
    required String hint,
    required IconData icon,
    TextInputType keyboard = TextInputType.text,
    bool ltr = false,
  }) =>
      TextField(
        controller: controller,
        keyboardType: keyboard,
        textDirection: ltr ? TextDirection.ltr : null,
        maxLength: 60,
        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700, color: Ax.ink),
        decoration: _decoration(hint, icon),
      );
}
