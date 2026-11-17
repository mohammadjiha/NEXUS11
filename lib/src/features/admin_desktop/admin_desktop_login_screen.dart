import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/providers/locale_provider.dart';
import '../../core/design/home_palette.dart';

/// Email + password sign-in for the desktop admin program.
///
/// Deliberately simpler than the phone app's LoginScreen: no Google/Apple
/// buttons and no SMS step, because Firebase on Windows supports neither.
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
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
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
    } on FirebaseAuthMultiFactorException {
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
                          icon: Icon(
                            _obscure ? Icons.visibility : Icons.visibility_off,
                          ),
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
}
