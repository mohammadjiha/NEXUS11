import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/providers/locale_provider.dart';
import '../../core/design/home_palette.dart';

/// Email + password sign-in for the desktop admin program.
///
/// Deliberately simpler than the phone app's LoginScreen: no Google/Apple
/// buttons. Accounts with SMS two-step verification get a code step on the
/// web page (Firebase web sends the code behind an invisible reCAPTCHA); the
/// Windows program cannot receive the code, so it sends them to the phone.
/// Who may continue past this screen is decided by the gate in
/// admin_desktop_app.dart (club owner/admin roles only).
class AdminDesktopLoginScreen extends ConsumerStatefulWidget {
  const AdminDesktopLoginScreen({super.key});

  @override
  ConsumerState<AdminDesktopLoginScreen> createState() =>
      _AdminDesktopLoginScreenState();
}

class _AdminDesktopLoginScreenState
    extends ConsumerState<AdminDesktopLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _codeFocus = FocusNode();
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  /// Set while the account waits for its SMS code (web only). Firebase keeps
  /// the password step inside it; nobody is signed in until it resolves.
  MultiFactorResolver? _resolver;
  String? _verificationId;
  int _resendSeconds = 0;
  Timer? _resendTimer;

  PhoneMultiFactorInfo? get _phoneHint =>
      _resolver?.hints.whereType<PhoneMultiFactorInfo>().firstOrNull;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _email.dispose();
    _password.dispose();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(
        () => _error = L.t(
          'Enter your email and password.',
          'اكتب الإيميل وكلمة السر.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      // The router moves on by itself once Firebase reports the sign-in.
    } on FirebaseAuthMultiFactorException catch (e) {
      if (kIsWeb) {
        _startSmsStep(e.resolver);
        return;
      }
      _fail(
        L.t(
          'This account needs an SMS code to sign in, which the desktop '
              'program cannot receive. Sign in from the phone app instead.',
          'هذا الحساب بده كود SMS للدخول، وبرنامج الكمبيوتر ما بقدر يستقبله. '
              'ادخل من تطبيق الموبايل.',
        ),
      );
    } on FirebaseAuthException catch (e) {
      _fail(_message(e));
    } catch (e) {
      _fail('${L.t('Sign-in failed', 'فشل الدخول')}: $e');
    }
  }

  void _startSmsStep(MultiFactorResolver resolver) {
    if (!mounted) return;
    setState(() {
      _resolver = resolver;
      _verificationId = null;
      _code.clear();
    });
    _sendCode();
  }

  Future<void> _sendCode() async {
    final hint = _phoneHint;
    final resolver = _resolver;
    if (resolver == null) return;
    if (hint == null) {
      _fail(
        L.t(
          'This account has no phone for the SMS code. Sign in from the '
              'phone app.',
          'هذا الحساب ما عليه رقم لكود الـ SMS. ادخل من تطبيق الموبايل.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        multiFactorSession: resolver.session,
        multiFactorInfo: hint,
        verificationCompleted: (_) {},
        verificationFailed: (e) => _fail(_smsMessage(e.code)),
        codeSent: (id, _) {
          if (!mounted) return;
          setState(() {
            _verificationId = id;
            _busy = false;
            _code.clear();
          });
          _startResendCountdown();
          _codeFocus.requestFocus();
        },
        codeAutoRetrievalTimeout: (_) {},
      );
    } on FirebaseAuthException catch (e) {
      _fail(_smsMessage(e.code));
    } catch (e) {
      _fail('${L.t('Could not send the code', 'ما قدرنا نبعت الكود')}: $e');
    }
  }

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 30);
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

  Future<void> _verifyCode() async {
    final resolver = _resolver;
    final id = _verificationId;
    final code = _code.text.trim();
    if (_busy || resolver == null || id == null) return;
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(
        () => _error = L.t(
          'Enter the 6-digit code from the SMS.',
          'اكتب الكود اللي وصلك بالـ SMS (6 أرقام).',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await resolver.resolveSignIn(
        PhoneMultiFactorGenerator.getAssertion(
          PhoneAuthProvider.credential(verificationId: id, smsCode: code),
        ),
      );
      // Signed in; the router moves on by itself.
    } on FirebaseAuthException catch (e) {
      _fail(_smsMessage(e.code));
    } catch (e) {
      _fail('${L.t('Sign-in failed', 'فشل الدخول')}: $e');
    }
  }

  void _backToPassword() {
    _resendTimer?.cancel();
    setState(() {
      _resolver = null;
      _verificationId = null;
      _busy = false;
      _error = null;
      _code.clear();
    });
  }

  String _smsMessage(String code) => switch (code) {
    'invalid-verification-code' => L.t(
      'The code is wrong. Check the SMS and try again.',
      'الكود غلط. تأكد من الرسالة وجرّب مرة ثانية.',
    ),
    'code-expired' || 'session-expired' => L.t(
      'The code expired. Send a new one.',
      'الكود انتهت صلاحيته. ابعت كود جديد.',
    ),
    'too-many-requests' || 'quota-exceeded' => L.t(
      'Too many attempts. Wait a few minutes and try again.',
      'محاولات كثير. استنى كم دقيقة وجرّب مرة ثانية.',
    ),
    'captcha-check-failed' ||
    'missing-recaptcha-token' ||
    'invalid-app-credential' ||
    'unauthorized-domain' => L.t(
      'The page could not be verified for SMS ($code). Reload the page and '
          'try again.',
      'ما قدرنا نتحقق من الصفحة لإرسال الـ SMS ($code). حدّث الصفحة وجرّب '
          'مرة ثانية.',
    ),
    'network-request-failed' => L.t(
      'No internet connection.',
      'ما في اتصال بالإنترنت.',
    ),
    _ => '${L.t('Verification failed', 'فشل التحقق')} ($code)',
  };

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  String _message(FirebaseAuthException e) {
    switch (e.code) {
      case 'wrong-password':
      case 'user-not-found':
      case 'invalid-credential':
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'invalid-email':
        return L.t('Wrong email or password.', 'الإيميل أو كلمة السر غلط.');
      case 'too-many-requests':
        return L.t(
          'Too many attempts. Wait a few minutes and try again.',
          'محاولات كثير. استنى كم دقيقة وجرّب مرة ثانية.',
        );
      case 'network-request-failed':
        return L.t('No internet connection.', 'ما في اتصال بالإنترنت.');
      case 'user-disabled':
        return L.t('This account is disabled.', 'هذا الحساب موقوف.');
      default:
        return '${L.t('Sign-in failed', 'فشل الدخول')} (${e.code})';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    return Scaffold(
      backgroundColor: Hp.ink,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
              decoration: BoxDecoration(
                color: Hp.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: AutofillGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Image.asset(
                      'assets/images/nexus_logo_circle.png',
                      height: 72,
                      errorBuilder: (_, _, _) => const SizedBox(height: 72),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      L.t('NEXUS Club Admin', 'إدارة النادي — NEXUS'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      L.t(
                        'Sign in with the club owner or admin account.',
                        'ادخل بحساب مالك النادي أو الإدارة.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 14, color: Hp.muted),
                    ),
                    const SizedBox(height: 24),
                    if (_resolver != null)
                      ..._smsStep()
                    else
                      ..._passwordStep(),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => ref
                                .read(localeProvider.notifier)
                                .setLocale(Locale(isAr ? 'en' : 'ar')),
                      child: Text(isAr ? 'English' : 'العربية'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _passwordStep() => [
    TextField(
      controller: _email,
      enabled: !_busy,
      keyboardType: TextInputType.emailAddress,
      textDirection: TextDirection.ltr,
      autofillHints: const [AutofillHints.email],
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: L.t('Email', 'الإيميل'),
        border: const OutlineInputBorder(),
      ),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _password,
      enabled: !_busy,
      obscureText: _obscure,
      textDirection: TextDirection.ltr,
      autofillHints: const [AutofillHints.password],
      onSubmitted: (_) => _signIn(),
      decoration: InputDecoration(
        labelText: L.t('Password', 'كلمة السر'),
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
          onPressed: () => setState(() => _obscure = !_obscure),
        ),
      ),
    ),
    if (_error != null) ...[
      const SizedBox(height: 14),
      Text(
        _error!,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Hp.danger, fontSize: 14),
      ),
    ],
    const SizedBox(height: 20),
    SizedBox(
      height: 48,
      child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: Hp.ink),
        onPressed: _busy ? null : _signIn,
        child: _busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Text(
                L.t('Sign in', 'دخول'),
                style: const TextStyle(fontSize: 16),
              ),
      ),
    ),
  ];

  List<Widget> _smsStep() {
    final phone = _phoneHint?.phoneNumber;
    final codeSent = _verificationId != null;
    return [
      Text(
        codeSent
            ? L.t(
                'We sent a 6-digit code to ${phone ?? 'your phone'}.',
                'بعتنالك كود من 6 أرقام على ${phone ?? 'رقم جوالك'}.',
              )
            : L.t(
                'Sending an SMS code to ${phone ?? 'your phone'}…',
                'عم نبعت كود SMS على ${phone ?? 'رقم جوالك'}…',
              ),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 15, color: Hp.ink),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _code,
        focusNode: _codeFocus,
        enabled: !_busy && codeSent,
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLength: 6,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onSubmitted: (_) => _verifyCode(),
        style: const TextStyle(fontSize: 22, letterSpacing: 8),
        decoration: InputDecoration(
          labelText: L.t('SMS code', 'كود الـ SMS'),
          counterText: '',
          border: const OutlineInputBorder(),
        ),
      ),
      if (_error != null) ...[
        const SizedBox(height: 14),
        Text(
          _error!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Hp.danger, fontSize: 14),
        ),
      ],
      const SizedBox(height: 20),
      SizedBox(
        height: 48,
        child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Hp.ink),
          onPressed: _busy || !codeSent ? null : _verifyCode,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              : Text(
                  L.t('Verify and sign in', 'تأكيد ودخول'),
                  style: const TextStyle(fontSize: 16),
                ),
        ),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: _busy ? null : _backToPassword,
            child: Text(L.t('Back', 'رجوع')),
          ),
          TextButton(
            onPressed: _busy || _resendSeconds > 0 ? null : _sendCode,
            child: Text(
              _resendSeconds > 0
                  ? L.t(
                      'Resend in ${_resendSeconds}s',
                      'إعادة الإرسال بعد $_resendSeconds ث',
                    )
                  : L.t('Resend code', 'ابعت الكود مرة ثانية'),
            ),
          ),
        ],
      ),
    ];
  }
}
