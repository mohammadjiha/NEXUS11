import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../core/design/app_glyph.dart';
import '../../../core/design/nexus_athletic.dart';
import '../../../core/utils/otp_rate_limiter.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/widgets/otp_code_boxes.dart';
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
  final _codeFocus = FocusNode();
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
    _codeFocus.dispose();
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
          _header(),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(5.w, 2.5.h, 5.w, 4.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: EdgeInsets.fromLTRB(4.5.w, 2.6.h, 4.5.w, 2.6.h),
                    decoration: Ax.card,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _otpStep ? _otpFields() : _formFields(),
                    ),
                  ),
                  if (!_otpStep) ...[
                    SizedBox(height: 2.h),
                    Row(children: [
                      AppGlyph(PhosphorIconsDuotone.lock, size: 14.sp, color: Ax.muted),
                      SizedBox(width: 1.5.w),
                      Expanded(
                        child: Text(
                          'بنبعتلك رمز SMS للتأكد إن الرقم إلك. ما في أسئلة صحية بهالمرحلة.',
                          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.5),
                        ),
                      ),
                    ]),
                  ],
                ],
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _header() => Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          color: Ax.hero,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 3.h),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // arrow_back carries matchTextDirection — Flutter mirrors it
              // for Arabic. Do not swap it manually.
              GestureDetector(
                onTap: _back,
                child: Container(
                  width: 11.w,
                  height: 11.w,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true, color: Colors.white, size: 15.sp),
                ),
              ),
              SizedBox(height: 2.2.h),
              Text('طلب تجربة NEXUS',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w900,
                      height: 1.2)),
              SizedBox(height: 0.8.h),
              Text(
                _otpStep
                    ? 'خطوة أخيرة: أكّد رقمك ويوصل طلبك لفريق NEXUS.'
                    : 'عبّي معلوماتك وتحقق من رقمك. فريق NEXUS بيراجع طلبك وبيرد عليك.',
                style: TextStyle(color: Ax.onHeroMuted, fontSize: 14.sp, height: 1.55),
              ),
              SizedBox(height: 2.2.h),
              Row(children: [
                _StepDot(number: 1, label: 'معلوماتك', active: !_otpStep, done: _otpStep),
                Expanded(
                  child: Container(
                    height: 2,
                    margin: EdgeInsets.symmetric(horizontal: 2.5.w),
                    color: _otpStep ? Ax.orange : Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                _StepDot(number: 2, label: 'التحقق', active: _otpStep, done: false),
              ]),
            ]),
          ),
        ),
      );

  List<Widget> _formFields() => [
        _label('الاسم'),
        _field(_name, hint: 'اسمك الكامل', icon: PhosphorIconsDuotone.user),
        SizedBox(height: 2.h),
        _label('رقم الهاتف'),
        _field(_phone,
            hint: '07X XXX XXXX',
            icon: PhosphorIconsDuotone.phone,
            keyboard: TextInputType.phone,
            ltr: true),
        SizedBox(height: 2.h),
        _label('المدينة', optional: true),
        _field(_city, hint: 'مثلاً عمّان', icon: PhosphorIconsDuotone.mapPin),
        SizedBox(height: 2.4.h),
        _label('هدفك من التطبيق'),
        Wrap(
          spacing: 2.w,
          runSpacing: 1.1.h,
          children: [
            for (final e in kTrialGoals.entries)
              _GoalChip(
                label: e.value,
                selected: _goal == e.key,
                onTap: () => setState(() {
                  _goal = e.key;
                  if (_error == 'اختر هدفك من التطبيق') _error = null;
                }),
              ),
          ],
        ),
        if (_goal == 'other') ...[
          SizedBox(height: 1.4.h),
          _field(_goalNote, hint: 'احكيلنا باختصار', icon: PhosphorIconsDuotone.notePencil),
        ],
        if (_error != null) ...[SizedBox(height: 2.h), _errorBanner()],
        SizedBox(height: 2.6.h),
        _primaryButton('تحقق من رقمي', () => _send()),
      ];

  List<Widget> _otpFields() => [
        Center(
          child: Container(
            width: 16.w,
            height: 16.w,
            decoration: BoxDecoration(
              color: Ax.orangeBg,
              borderRadius: BorderRadius.circular(4.5.w),
              border: Border.all(color: Ax.orange.withValues(alpha: 0.18)),
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.chatCircleText, size: 22.sp, color: Ax.orangeText),
          ),
        ),
        SizedBox(height: 1.8.h),
        Text('أدخل رمز التحقق',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
        SizedBox(height: 0.8.h),
        // The number is its own bold run, isolated left to right, so bidi
        // keeps its "+" in front.
        Text.rich(
          TextSpan(
            text: 'بعتنالك رمز من ٦ أرقام على ',
            children: [
              TextSpan(
                text: '\u2066${normalizePhone(_phone.text)}\u2069',
                style: const TextStyle(fontWeight: FontWeight.w800, color: Ax.ink),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.sp, color: Ax.muted, height: 1.6),
        ),
        SizedBox(height: 3.h),
        OtpCodeBoxes(
          controller: _code,
          focusNode: _codeFocus,
          onCompleted: (_) {
            if (!_busy) _verify();
          },
        ),
        if (_error != null) ...[SizedBox(height: 2.h), _errorBanner()],
        SizedBox(height: 1.6.h),
        Center(
          child: _resendIn > 0
              ? Padding(
                  padding: EdgeInsets.symmetric(vertical: 1.2.h),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AppGlyph(PhosphorIconsDuotone.clock, size: 15.sp, color: Ax.muted),
                    SizedBox(width: 1.5.w),
                    Text('إعادة الإرسال بعد $_resendIn ثانية',
                        style: TextStyle(
                            fontSize: 14.sp, fontWeight: FontWeight.w600, color: Ax.muted)),
                  ]),
                )
              : TextButton.icon(
                  onPressed: _busy ? null : () => _send(resend: true),
                  icon: AppGlyph(PhosphorIconsDuotone.arrowClockwise, size: 17.sp, color: Ax.orangeText),
                  label: Text('ابعت الرمز مرة ثانية',
                      style: TextStyle(
                          fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.orangeText)),
                ),
        ),
        SizedBox(height: 1.6.h),
        _primaryButton('تحقق وأرسل الطلب', _verify),
        SizedBox(height: 0.6.h),
        TextButton(
          onPressed: _busy ? null : _back,
          child: Text('تعديل الرقم',
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Ax.muted)),
        ),
      ];

  Widget _primaryButton(String text, VoidCallback onPressed) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          boxShadow: _busy ? null : Ax.orangeShadow,
        ),
        child: ElevatedButton(
          onPressed: _busy ? null : onPressed,
          style: ElevatedButton.styleFrom(
            backgroundColor: Ax.orange,
            disabledBackgroundColor: Ax.fill,
            elevation: 0,
            padding: EdgeInsets.symmetric(vertical: 2.1.h),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
          ),
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Ax.ink),
                )
              : Text(text,
                  style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      // Navy: white on this orange is 2.8:1.
                      color: Ax.onOrange)),
        ),
      );

  Widget _errorBanner() => Container(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
        decoration: BoxDecoration(
          color: Ax.dangerBg,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(children: [
          AppGlyph(PhosphorIconsDuotone.warningCircle, size: 16.sp, color: Ax.danger),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(_error!,
                style: TextStyle(
                    color: Ax.danger,
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    height: 1.45)),
          ),
        ]),
      );

  Widget _label(String text, {bool optional = false}) => Padding(
        padding: EdgeInsets.only(bottom: 0.9.h),
        child: Row(children: [
          Text(text,
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft)),
          if (optional) ...[
            SizedBox(width: 1.5.w),
            Text('اختياري',
                style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w600, color: Ax.faint)),
          ],
        ]),
      );

  InputDecoration _decoration(String hint, DuoIcon icon) {
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      counterText: '',
      hintText: hint,
      hintStyle: TextStyle(color: Ax.faint, fontSize: 14.sp, fontWeight: FontWeight.w500),
      prefixIcon: AppGlyph(icon, color: Ax.muted, size: 18.sp),
      filled: true,
      fillColor: Ax.fill,
      contentPadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.9.h),
      border: border(Colors.transparent, 1),
      enabledBorder: border(Colors.transparent, 1),
      focusedBorder: border(Ax.orange, 1.6),
    );
  }

  Widget _field(
    TextEditingController controller, {
    required String hint,
    required DuoIcon icon,
    TextInputType keyboard = TextInputType.text,
    bool ltr = false,
  }) =>
      TextField(
        controller: controller,
        keyboardType: keyboard,
        textDirection: ltr ? TextDirection.ltr : null,
        textAlign: ltr ? TextAlign.right : TextAlign.start,
        maxLength: 60,
        cursorColor: Ax.orange,
        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700, color: Ax.ink),
        decoration: _decoration(hint, icon),
      );
}

/// One of the two steps in the header: filled orange while it is the current
/// step, a check once it is done, a faint ring otherwise.
class _StepDot extends StatelessWidget {
  const _StepDot({
    required this.number,
    required this.label,
    required this.active,
    required this.done,
  });

  final int number;
  final String label;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final on = active || done;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 7.w,
        height: 7.w,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? Ax.orange : Colors.transparent,
          border: Border.all(
            color: on ? Ax.orange : Colors.white.withValues(alpha: 0.3),
            width: 1.5,
          ),
        ),
        child: done
            ? AppGlyph(PhosphorIconsDuotone.check, size: 13.sp, color: Ax.onOrange)
            : Text('$number',
                style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w900,
                    color: on ? Ax.onOrange : Ax.onHeroMuted)),
      ),
      SizedBox(width: 2.w),
      Text(label,
          style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w800,
              color: active ? Colors.white : Ax.onHeroMuted)),
    ]);
  }
}

/// A goal the person picks: a quiet pill until chosen, then orange with a
/// check, so the choice reads at a glance.
class _GoalChip extends StatelessWidget {
  const _GoalChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.1.h),
        decoration: BoxDecoration(
          color: selected ? Ax.orangeBg : Ax.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: selected ? Ax.orange : Ax.line,
            width: selected ? 1.6 : 1.2,
          ),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (selected) ...[
            AppGlyph(PhosphorIconsDuotone.check, size: 14.sp, color: Ax.orangeText),
            SizedBox(width: 1.2.w),
          ],
          Text(label,
              style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? Ax.orangeText : Ax.inkSoft)),
        ]),
      ),
    );
  }
}
