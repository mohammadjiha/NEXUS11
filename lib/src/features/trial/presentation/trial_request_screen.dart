import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../core/design/app_glyph.dart';
import '../../../core/design/home_palette.dart';
import '../../../core/router/app_router.dart'
    show beginPhoneAuthFlow, endPhoneAuthFlow, isPhoneAuthFlowPending;
import '../../../core/utils/otp_rate_limiter.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/widgets/otp_code_boxes.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/presentation/screens/forgot_phone_screen.dart'
    show PendingPhoneVerification;
import '../../user/data/user_repository.dart';
import '../data/trial_service.dart';
import '../domain/trial_info.dart';

/// What was typed, kept across the reCAPTCHA browser hop — that hop can
/// dispose this screen's State, and the person should not type it all again.
class _TrialDraft {
  static String name = '';
  static String email = '';
  // Memory only, never written to disk; cleared once the request is sent.
  static String password = '';
  static String phone = '';
  static String city = '';
  static String goal = '';
  static String goalNote = '';

  static void clear() {
    name = email = password = phone = city = goal = goalNote = '';
  }
}

/// «طلب تجربة NEXUS»: a few details, the phone number proven by an SMS code,
/// and the request goes to the NEXUS team. Nothing opens until a super admin
/// approves it.
///
/// The router leaves /trial_request alone (same exception as /vendor_login):
/// the SMS sign-in makes the person "signed in" before their request exists,
/// and this screen decides where to go once it has sent it.
class TrialRequestScreen extends ConsumerStatefulWidget {
  const TrialRequestScreen({super.key});

  @override
  ConsumerState<TrialRequestScreen> createState() => _TrialRequestScreenState();
}

class _TrialRequestScreenState extends ConsumerState<TrialRequestScreen> {
  final _name = TextEditingController(text: _TrialDraft.name);
  final _email = TextEditingController(text: _TrialDraft.email);
  final _password = TextEditingController(text: _TrialDraft.password);
  bool _showPassword = false;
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
    for (final c in [_name, _email, _password, _phone, _city, _goalNote, _code]) {
      c.dispose();
    }
    _codeFocus.dispose();
    super.dispose();
  }

  void _saveDraft() {
    _TrialDraft.name = _name.text;
    _TrialDraft.email = _email.text;
    _TrialDraft.password = _password.text;
    _TrialDraft.phone = _phone.text;
    _TrialDraft.city = _city.text;
    _TrialDraft.goal = _goal;
    _TrialDraft.goalNote = _goalNote.text;
  }

  String _authError(FirebaseAuthException e) => switch (e.code) {
        'invalid-phone-number' => L.t("That number isn't valid", 'الرقم مش صحيح'),
        'too-many-requests' || 'quota-exceeded' => L.t('Too many attempts, try again in a bit', 'محاولات كثير، جرّب بعد شوي'),
        'invalid-verification-code' => L.t('Wrong code', 'الرمز غلط'),
        'email-already-in-use' || 'credential-already-in-use' => L.t('This email already has an account. Use another email, or sign in with it.', 'هالإيميل إله حساب. استعمل إيميل ثاني، أو سجّل دخولك فيه.'),
        'invalid-email' => L.t("That email isn't valid", 'الإيميل مش صحيح'),
        'weak-password' => L.t('Choose a stronger password (8 characters or more)', 'اختار كلمة سر أقوى (٨ أحرف أو أكثر)'),
        'session-expired' || 'code-expired' => L.t('The code expired, send a new one', 'الرمز انتهى، ابعت واحد جديد'),
        'network-request-failed' => L.t('No internet', 'ما في إنترنت'),
        _ => L.t('Something went wrong (${e.code}), try again', 'صار خطأ (${e.code})، جرّب كمان مرة'),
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
    if (_name.text.trim().length < 2) return L.t('Write your name', 'اكتب اسمك');
    if (!_emailPattern.hasMatch(_email.text.trim())) return L.t('Write a valid email', 'اكتب إيميل صحيح');
    if (_password.text.length < 8) return L.t('The password needs 8 characters or more', 'كلمة السر لازم تكون ٨ أحرف أو أكثر');
    if (normalizePhone(_phone.text).length < 10) return L.t('Write your phone number', 'اكتب رقم هاتفك');
    if (!kTrialGoals.containsKey(_goal)) return L.t('Pick your goal for the app', 'اختر هدفك من التطبيق');
    return null;
  }

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Puts the email and password the person chose on the account the SMS
  /// code just signed in to — the same uid, so after approval they sign in
  /// like everyone else: email, password, then the SMS check. A password
  /// linked by an earlier, unfinished attempt is replaced by this one.
  Future<void> _linkEmailPassword(User user) async {
    final email = _email.text.trim();
    final cred = EmailAuthProvider.credential(email: email, password: _password.text);
    final hasPassword = user.providerData.any((p) => p.providerId == 'password');
    if (hasPassword) await user.unlink('password');
    await user.linkWithCredential(cred);
    // The server reads the email off the ID token: refresh it now.
    await user.getIdToken(true);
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
      setState(() => _error = L.t('Try again in $mins minutes', 'جرّب بعد $mins دقيقة'));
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
      } catch (caught) {
        logIgnoredError(caught, 'trial.trial_request_screen');
        // Unreachable: the server checks again when the request is sent.
      }
      if (!mounted) return;
      if (status != 'ok') {
        setState(() {
          _busy = false;
          _error = switch (status) {
            'account' => L.t('This number already has a NEXUS account. Sign in instead of requesting a trial.', 'هالرقم عنده حساب بـ NEXUS. سجّل دخولك بدل طلب تجربة.'),
            'limit' => L.t("You've reached the limit of trial requests for this number. Contact NEXUS.", 'وصلت للحد الأقصى من طلبات التجربة لهذا الرقم. تواصل مع NEXUS.'),
            _ => L.t("That number isn't valid", 'الرقم مش صحيح'),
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
      setState(() => _error = L.t('Enter the code (6 digits)', 'اكتب الرمز (٦ أرقام)'));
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
    // The code signs this device in before the request exists — see
    // beginAuthFlow in app_router.
    beginPhoneAuthFlow();
    try {
      final res = await ref.read(authRepositoryProvider).signInWithCredential(cred);
      final user = res.user;
      if (user == null) throw Exception('no user');

      // The number turned out to be an existing account's: sign straight
      // back out — this screen is not a way into somebody's account.
      if (res.additionalUserInfo?.isNewUser != true) {
        if (await ref.read(userRepositoryProvider).userExists(user.uid)) {
          await _signOutOfFlow();
          PendingPhoneVerification.clear();
          if (!mounted) return;
          setState(() {
            _busy = false;
            _otpStep = false;
            _code.clear();
            _error = L.t('This number already has a NEXUS account. Sign in instead of requesting a trial.', 'هالرقم عنده حساب بـ NEXUS. سجّل دخولك بدل طلب تجربة.');
          });
          return;
        }
      }

      await _linkEmailPassword(user);

      await TrialService.submit(
        name: _name.text.trim(),
        city: _city.text.trim().isEmpty ? null : _city.text.trim(),
        goal: _goal,
        goalNote: _goalNote.text.trim().isEmpty ? null : _goalNote.text.trim(),
      );
      PendingPhoneVerification.clear();
      _TrialDraft.clear();
      // The request exists now: from here the router's own trial gate
      // (/trial_status) governs this account.
      endPhoneAuthFlow();
      if (!mounted) return;
      context.go('/trial_status');
    } on FirebaseAuthException catch (e) {
      // The email or password was refused: back to the form to fix it. The
      // code's session ends — the next try sends a fresh code.
      const formCodes = {'email-already-in-use', 'credential-already-in-use', 'invalid-email', 'weak-password'};
      final backToForm = formCodes.contains(e.code);
      if (backToForm) {
        await _signOutOfFlow();
        PendingPhoneVerification.clear();
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _authError(e);
        if (backToForm) {
          _otpStep = false;
          _code.clear();
        }
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message ?? L.t('Something went wrong, try again', 'صار خطأ، جرّب كمان مرة');
      });
    } catch (e) {
      debugPrint('[TrialRequest] failed: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = L.t('Something went wrong, try again', 'صار خطأ، جرّب كمان مرة');
      });
    }
  }

  Future<void> _back() async {
    if (_otpStep) {
      setState(() {
        _otpStep = false;
        _error = null;
      });
      PendingPhoneVerification.clear();
      return;
    }
    // A code already checked but a request that failed to send leaves this
    // device signed in with no account behind it. Out of this screen that is
    // nobody's session.
    if (!await _signOutOfFlow()) return;
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/onboarding');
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
    } catch (caught) {
      logIgnoredError(caught, 'trial.trial_request_screen');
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
      child: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: EdgeInsets.fromLTRB(6.w, 1.h, 6.w, 0),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _CircleBack(onTap: _back),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(6.w, 3.h, 6.w, 2.h),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _intro(),
                    SizedBox(height: 3.5.h),
                    ...(_otpStep ? _otpFields() : _formFields()),
                  ],
                ),
              ),
            ),
            // The action stays in reach above the keyboard, as on the
            // gym-code screen.
            Padding(
              padding: EdgeInsets.fromLTRB(6.w, 1.h, 6.w, 2.h),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _primaryButton(
                  _otpStep ? L.t('Verify and send the request', 'تحقق وأرسل الطلب') : L.t('Verify my number', 'تحقق من رقمي'),
                  _otpStep ? _verify : () => _send(),
                ),
                if (!_otpStep) ...[
                  SizedBox(height: 1.4.h),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    AppGlyph(PhosphorIconsDuotone.shieldCheck, size: 14.sp, color: Hp.muted),
                    SizedBox(width: 1.5.w),
                    Flexible(
                      child: Text(
                        L.t("We'll text you a code to confirm the number is yours. No health questions at this stage.", 'بنبعتلك رمز SMS للتأكد إن الرقم إلك. ما في أسئلة صحية بهالمرحلة.'),
                        style: TextStyle(fontSize: 12.sp, color: Hp.muted, height: 1.5),
                      ),
                    ),
                  ]),
                ] else
                  TextButton(
                    onPressed: _busy ? null : _back,
                    child: Text(L.t('Change number', 'تعديل الرقم'),
                        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w700, color: Hp.muted)),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    ),
    );
  }

  /// Step bar, step label, title and one line of why — the same opening as
  /// the gym-code and sign-in screens.
  Widget _intro() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            for (var i = 0; i < 2; i++) ...[
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 0.45.h,
                  decoration: BoxDecoration(
                    color: i <= (_otpStep ? 1 : 0) ? Hp.orange : Hp.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              if (i == 0) SizedBox(width: 1.5.w),
            ],
          ]),
          SizedBox(height: 1.6.h),
          Text(
            _otpStep ? L.t('Step 2 of 2 · Verify', 'خطوة 2 من 2 · التحقق') : L.t('Step 1 of 2 · Your details', 'خطوة 1 من 2 · معلوماتك'),
            style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                color: Hp.orangeText,
                letterSpacing: 0.3),
          ),
          SizedBox(height: 1.2.h),
          Text(
            _otpStep ? L.t('Enter the verification code', 'أدخل رمز التحقق') : L.t('NEXUS trial request', 'طلب تجربة NEXUS'),
            style: TextStyle(
                fontSize: 26.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
                height: 1.25,
                letterSpacing: -0.3),
          ),
          SizedBox(height: 1.h),
          if (_otpStep)
            // The number is its own bold run, isolated left to right, so
            // bidi keeps its "+" in front.
            Text.rich(
              TextSpan(
                text: L.t('We sent a 6-digit code to ', 'بعتنالك رمز من ٦ أرقام على '),
                children: [
                  TextSpan(
                    text: '\u2066${normalizePhone(_phone.text)}\u2069',
                    style: const TextStyle(fontWeight: FontWeight.w800, color: Hp.ink),
                  ),
                ],
              ),
              style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.6),
            )
          else
            Text(
              L.t('Fill in your details and verify your number. The NEXUS team reviews your request and gets back to you.', 'عبّي معلوماتك وتحقق من رقمك. فريق NEXUS بيراجع طلبك وبيرد عليك.'),
              style: TextStyle(fontSize: 14.sp, color: Hp.muted, height: 1.6),
            ),
        ],
      );

  List<Widget> _formFields() => [
        _label(L.t('Name', 'الاسم')),
        _field(_name, hint: L.t('Your full name', 'اسمك الكامل'), icon: PhosphorIconsDuotone.user),
        SizedBox(height: 2.2.h),
        _label(L.t('Email', 'الإيميل')),
        _field(_email,
            hint: 'name@example.com',
            icon: PhosphorIconsDuotone.envelopeSimple,
            keyboard: TextInputType.emailAddress,
            ltr: true,
            maxLength: 100),
        SizedBox(height: 2.2.h),
        _label(L.t('Password', 'كلمة السر')),
        _field(_password,
            hint: L.t('8 characters or more', '٨ أحرف أو أكثر'),
            icon: PhosphorIconsDuotone.lock,
            ltr: true,
            obscure: !_showPassword,
            suffix: IconButton(
              tooltip: _showPassword
                  ? L.t('Hide password', 'إخفاء كلمة السر')
                  : L.t('Show password', 'إظهار كلمة السر'),
              onPressed: () => setState(() => _showPassword = !_showPassword),
              icon: AppGlyph(
                _showPassword ? PhosphorIconsDuotone.eyeSlash : PhosphorIconsDuotone.eye,
                color: Hp.muted,
                size: 18.sp,
              ),
            )),
        Padding(
          padding: EdgeInsets.only(top: 0.8.h),
          child: Text(
            L.t('Once your trial is approved, you sign in with this email and password.', 'بعد ما تنقبل تجربتك، بتدخل بهالإيميل وكلمة السر.'),
            style: TextStyle(fontSize: 12.sp, color: Hp.muted, height: 1.5),
          ),
        ),
        SizedBox(height: 2.2.h),
        _label(L.t('Phone number', 'رقم الهاتف')),
        _field(_phone,
            hint: '07X XXX XXXX',
            icon: PhosphorIconsDuotone.phone,
            keyboard: TextInputType.phone,
            ltr: true),
        SizedBox(height: 2.2.h),
        _label(L.t('City', 'المدينة'), optional: true),
        _field(_city, hint: L.t('e.g. Amman', 'مثلاً عمّان'), icon: PhosphorIconsDuotone.mapPin),
        SizedBox(height: 3.h),
        _label(L.t("What's your goal for the app?", 'شو هدفك من التطبيق؟')),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 2.5.w) / 2;
          return Wrap(
            spacing: 2.5.w,
            runSpacing: 1.2.h,
            children: [
              for (final e in kTrialGoals.entries)
                SizedBox(
                  width: w,
                  child: _GoalTile(
                    label: e.value,
                    icon: _goalIcons[e.key] ?? PhosphorIconsDuotone.target,
                    selected: _goal == e.key,
                    onTap: () => setState(() {
                      _goal = e.key;
                      if (_error == 'اختر هدفك من التطبيق') _error = null;
                    }),
                  ),
                ),
            ],
          );
        }),
        if (_goal == 'other') ...[
          SizedBox(height: 1.4.h),
          _field(_goalNote, hint: L.t('Tell us briefly', 'احكيلنا باختصار'), icon: PhosphorIconsDuotone.notePencil),
        ],
        if (_error != null) ...[SizedBox(height: 2.h), _errorBanner()],
      ];

  static const _goalIcons = <String, DuoIcon>{
    'fitness': PhosphorIconsDuotone.personSimpleRun,
    'strength': PhosphorIconsDuotone.lightning,
    'muscle_gain': PhosphorIconsDuotone.barbell,
    'fat_loss': PhosphorIconsDuotone.fire,
    'other': PhosphorIconsDuotone.dotsThreeCircle,
  };

  List<Widget> _otpFields() => [
        OtpCodeBoxes(
          controller: _code,
          focusNode: _codeFocus,
          onCompleted: (_) {
            if (!_busy) _verify();
          },
        ),
        if (_error != null) ...[SizedBox(height: 2.h), _errorBanner()],
        SizedBox(height: 2.h),
        Center(
          child: _resendIn > 0
              ? Padding(
                  padding: EdgeInsets.symmetric(vertical: 1.2.h),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AppGlyph(PhosphorIconsDuotone.clock, size: 15.sp, color: Hp.muted),
                    SizedBox(width: 1.5.w),
                    Text(L.t('Resend in $_resendIn seconds', 'إعادة الإرسال بعد $_resendIn ثانية'),
                        style: TextStyle(
                            fontSize: 14.sp, fontWeight: FontWeight.w600, color: Hp.muted)),
                  ]),
                )
              : TextButton.icon(
                  onPressed: _busy ? null : () => _send(resend: true),
                  icon: AppGlyph(PhosphorIconsDuotone.arrowClockwise, size: 17.sp, color: Hp.orangeText),
                  label: Text(L.t('Send the code again', 'ابعت الرمز مرة ثانية'),
                      style: TextStyle(
                          fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.orangeText)),
                ),
        ),
      ];

  Widget _primaryButton(String text, VoidCallback onPressed) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          boxShadow: _busy ? null : Hp.orangeShadow,
        ),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _busy ? null : onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              disabledBackgroundColor: Hp.orange.withValues(alpha: 0.85),
              elevation: 0,
              padding: EdgeInsets.symmetric(vertical: 2.1.h),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
            ),
            child: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Hp.onOrange),
                  )
                : Text(text,
                    style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        // White on indigo is 6.3:1.
                        color: Hp.onOrange)),
          ),
        ),
      );

  Widget _errorBanner() => Container(
        padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
        decoration: BoxDecoration(
          color: Hp.dangerBg,
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(children: [
          AppGlyph(PhosphorIconsDuotone.warningCircle, size: 16.sp, color: Hp.danger),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(_error!,
                style: TextStyle(
                    color: Hp.danger,
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    height: 1.45)),
          ),
        ]),
      );

  Widget _label(String text, {bool optional = false}) => Padding(
        padding: EdgeInsets.only(bottom: 1.h),
        child: Row(children: [
          Text(text,
              style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.inkSoft,
                  letterSpacing: 0.3)),
          if (optional) ...[
            SizedBox(width: 1.5.w),
            Text(L.t('Optional', 'اختياري'),
                style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w600, color: Hp.muted)),
          ],
        ]),
      );

  InputDecoration _decoration(String hint, DuoIcon icon) {
    OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c, width: w),
        );
    return InputDecoration(
      counterText: '',
      hintText: hint,
      hintStyle: TextStyle(color: Hp.faint, fontSize: 14.sp, fontWeight: FontWeight.w500),
      prefixIcon: AppGlyph(icon, color: Hp.muted, size: 18.sp),
      filled: true,
      fillColor: Hp.fill,
      contentPadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.9.h),
      border: border(Hp.line, 1),
      enabledBorder: border(Hp.line, 1),
      focusedBorder: border(Hp.orange, 1.6),
    );
  }

  Widget _field(
    TextEditingController controller, {
    required String hint,
    required DuoIcon icon,
    TextInputType keyboard = TextInputType.text,
    bool ltr = false,
    bool obscure = false,
    int maxLength = 60,
    Widget? suffix,
  }) =>
      TextField(
        controller: controller,
        keyboardType: keyboard,
        obscureText: obscure,
        autocorrect: !obscure && keyboard != TextInputType.emailAddress,
        enableSuggestions: !obscure,
        textDirection: ltr ? TextDirection.ltr : null,
        textAlign: ltr ? TextAlign.right : TextAlign.start,
        maxLength: maxLength,
        cursorColor: Hp.orange,
        style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700, color: Hp.ink),
        decoration: _decoration(hint, icon).copyWith(suffixIcon: suffix),
      );
}

class _CircleBack extends StatelessWidget {
  const _CircleBack({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 12.w,
      height: 12.w,
      child: Material(
        color: Hp.fill,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: AppGlyph(
            PhosphorIconsDuotone.arrowLeft,
            matchTextDirection: true,
            size: 16.sp,
            color: Hp.ink,
          ),
        ),
      ),
    );
  }
}

/// A goal the person picks: an icon tile, quiet until chosen, then indigo
/// with a check so the choice reads at a glance.
class _GoalTile extends StatelessWidget {
  const _GoalTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final DuoIcon icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: selected ? Hp.orangeBg : Hp.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? Hp.orange : Hp.line,
            width: selected ? 1.6 : 1.2,
          ),
        ),
        child: Row(children: [
          AppGlyph(icon, size: 18.sp, color: selected ? Hp.orange : Hp.muted),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? Hp.orangeText : Hp.inkSoft)),
          ),
          if (selected)
            AppGlyph(PhosphorIconsDuotone.checkCircle, size: 15.sp, color: Hp.orange),
        ]),
      ),
    );
  }
}
