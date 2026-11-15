import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/router/app_router.dart'
    show completeLogin2FA, homeRouteForCurrentRole;
import '../../data/auth_repository.dart' show authRepositoryProvider;
import '../../services/email_login_service.dart';
import 'verify_phone_2fa_screen.dart';

/// The second step of an email + password sign-in (route /phone_2fa).
///
/// The user picks how to confirm it is them:
///  * by email — Firebase's standard verification email, sent fresh for THIS
///    sign-in. Its link opens Firebase's own page, on any device; this screen
///    checks the account every few seconds and continues by itself. An email
///    verified before does not count (see EmailLoginService).
///  * by phone — the existing SMS code screen, unchanged.
///
/// Accounts on native Firebase MFA skip the choice and keep their phone
/// path: an email link must never weaken a second factor Firebase enforces.
///
/// Both choices end at the same gate. The router alone then decides whether
/// a temporary password (one set by a coach, admin or super admin) must be
/// replaced before the user's home screen opens.
class LoginVerificationScreen extends ConsumerStatefulWidget {
  const LoginVerificationScreen({super.key});

  @override
  ConsumerState<LoginVerificationScreen> createState() =>
      _LoginVerificationScreenState();
}

class _LoginVerificationScreenState
    extends ConsumerState<LoginVerificationScreen>
    with WidgetsBindingObserver {
  EmailLoginService? _email;
  bool _busy = true;
  bool _phone = false;
  bool _sent = false;
  String? _error;
  Timer? _timer;
  Timer? _poll;
  bool _checking = false;
  int _cooldown = 0;

  /// How often the account is checked while the email is waiting.
  static const _pollEvery = Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_prepare());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the mail app or the browser: look right away.
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<bool> _requiresNativeMfa() async {
    final repo = ref.read(authRepositoryProvider);
    final user = repo.currentUser;
    if (user == null) throw FirebaseAuthException(code: 'user-token-expired');
    final factors = await user.multiFactor.getEnrolledFactors();
    return factors.isNotEmpty || await repo.nativeMfaRequired(user.uid);
  }

  Future<void> _prepare() async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      final service = EmailLoginService(
        FirebaseAuth.instance,
        await SharedPreferences.getInstance(),
      );
      if (await _requiresNativeMfa()) {
        if (mounted) setState(() => _phone = true);
        return;
      }
      final sentAt = await service.sentAt();
      if (!mounted) return;
      setState(() {
        _email = service;
        _sent = sentAt != null;
        _busy = false;
      });
      if (sentAt != null) {
        _startCooldown(sentAt.millisecondsSinceEpoch);
        _startPolling();
      }
    } catch (e, st) {
      reportSilentError(e, st, 'auth.loginVerification.prepare');
      if (mounted) {
        setState(() {
          _busy = false;
          _error = L.t(
            'Could not load verification options. Retry.',
            'تعذّر تحميل خيارات التحقق. أعد المحاولة.',
          );
        });
      }
    }
  }

  void _startCooldown(int sentAt) {
    _timer?.cancel();
    void tick() {
      if (!mounted) return;
      final elapsed = (DateTime.now().millisecondsSinceEpoch - sentAt) ~/ 1000;
      final total = EmailLoginService.resendCooldown.inSeconds;
      setState(() => _cooldown = (total - elapsed).clamp(0, total));
      if (_cooldown == 0) _timer?.cancel();
    }

    tick();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  Future<void> _sendEmail() async {
    final service = _email;
    if (_busy || service == null || _cooldown > 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (await _requiresNativeMfa()) {
        if (mounted) setState(() => _phone = true);
        return;
      }
      final repo = ref.read(authRepositoryProvider);
      final user = repo.currentUser;
      if (user == null) {
        throw FirebaseAuthException(code: 'user-token-expired');
      }
      // Same one-device gate the SMS path runs before sending a code.
      if (!await repo.isCurrentDeviceAllowed(user.uid)) {
        throw FirebaseAuthException(code: 'device-locked');
      }
      await service.send();
      if (!mounted) return;
      setState(() => _sent = true);
      _startCooldown(DateTime.now().millisecondsSinceEpoch);
      _startPolling();
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _message(e.code));
    } on FirebaseFunctionsException catch (e, st) {
      reportSilentError(e, st, 'auth.loginVerification.begin');
      if (mounted) setState(() => _error = _message(e.code));
    } catch (e, st) {
      reportSilentError(e, st, 'auth.loginVerification.send');
      if (mounted) setState(() => _error = _message('unavailable'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(_pollEvery, (_) => unawaited(_check()));
  }

  /// Done once the link in the email was opened, on this phone or any other.
  Future<void> _check() async {
    final service = _email;
    if (!mounted || _checking || _phone || !_sent || service == null) return;
    _checking = true;
    try {
      if (!await service.check()) return;
      _poll?.cancel();
      if (!mounted || _phone) return;
      completeLogin2FA();
      // The router sends a temporary password to /change_password first.
      context.go(homeRouteForCurrentRole());
    } on FirebaseAuthException catch (e) {
      _poll?.cancel();
      if (mounted) {
        setState(() {
          _sent = false;
          _error = _message(e.code);
        });
      }
    } catch (e, st) {
      // A network hiccup: keep waiting, the next tick tries again.
      reportSilentError(e, st, 'auth.loginVerification.check');
    } finally {
      _checking = false;
    }
  }

  Future<void> _usePhone() async {
    if (_busy) return;
    setState(() => _busy = true);
    _poll?.cancel();
    await _email?.cancel();
    if (mounted) {
      setState(() {
        _phone = true;
        _busy = false;
      });
    }
  }

  bool _signingOut = false;

  Future<void> _signOut() async {
    if (_signingOut) return;
    _signingOut = true;
    setState(() => _busy = true);
    try {
      _poll?.cancel();
      await _email?.cancel();
      // Sign out FIRST, clear the 2FA flag SECOND — see
      // VerifyPhone2FAScreen._abortAndGoLogin for why the order matters.
      await ref.read(authRepositoryProvider).endSession();
      completeLogin2FA();
      if (mounted) context.go('/login');
    } catch (e, st) {
      reportSilentError(e, st, 'auth.loginVerification.signOut');
      _signingOut = false;
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _message('unavailable');
        });
      }
    }
  }

  String _message(String code) => switch (code) {
    'too-many-requests' => L.t(
      'Wait a little before requesting another link.',
      'انتظر قليلاً قبل طلب رابط جديد.',
    ),
    'invalid-action-code' || 'expired-action-code' => L.t(
      'That link has expired. Request a new one.',
      'انتهت صلاحية الرابط. اطلب رابطاً جديداً.',
    ),
    'not-found' || 'unavailable' || 'internal' => L.t(
      'Email verification is not available right now. Use your phone.',
      'التحقق بالبريد مش متاح هلأ. استخدم الهاتف.',
    ),
    'device-locked' => L.t(
      'This account is open on another phone. Move it to this phone first.',
      'هالحساب مفتوح على جهاز ثاني. انقله لهاد الجهاز أولاً.',
    ),
    'user-token-expired' => L.t(
      'Sign in again to continue.',
      'سجّل دخولك من جديد للمتابعة.',
    ),
    'missing-user-email' => L.t(
      'This account has no email. Verify by phone instead.',
      'هالحساب ما إله بريد. تحقق عن طريق الهاتف.',
    ),
    _ => L.t(
      'Could not complete email verification. Retry or use your phone.',
      'تعذّر إكمال التحقق بالبريد. أعد المحاولة أو استخدم الهاتف.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    if (_phone) return const VerifyPhone2FAScreen();
    final email = ref.read(authRepositoryProvider).currentUser?.email;
    final hasEmail = email != null && email.isNotEmpty;
    final theme = Theme.of(context);

    final String emailLabel;
    if (_email == null) {
      emailLabel = L.t('Retry', 'إعادة المحاولة');
    } else if (_cooldown > 0) {
      emailLabel = L.t(
        'Resend in $_cooldown seconds',
        'إعادة الإرسال بعد $_cooldown ثانية',
      );
    } else if (_sent) {
      emailLabel = L.t('Resend confirmation link', 'إعادة إرسال رابط التأكيد');
    } else {
      emailLabel = L.t('Verify by email', 'التحقق عن طريق البريد الإلكتروني');
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_signOut());
      },
      child: Directionality(
        textDirection: L.isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 40),
                  const Icon(
                    Icons.verified_user_outlined,
                    size: 56,
                    color: Hp.ink,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    L.t('Confirm your sign-in', 'تأكيد تسجيل الدخول'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: Hp.ink,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _sent
                        ? L.t(
                            'Open the latest link we emailed you, on any phone or computer. You will continue here automatically.',
                            'افتح آخر رابط بعتناه على بريدك، من أي جهاز. رح تكمل هون تلقائياً.',
                          )
                        : L.t(
                            'Choose how to verify your account.',
                            'اختر طريقة التحقق من حسابك.',
                          ),
                    textAlign: TextAlign.center,
                  ),
                  if (_sent && hasEmail)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        email,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  const SizedBox(height: 28),
                  if (_busy)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: _busy || !hasEmail || _cooldown > 0
                        ? null
                        : (_email == null ? _prepare : _sendEmail),
                    icon: const Icon(Icons.email_outlined),
                    label: Text(emailLabel),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _usePhone,
                    icon: const Icon(Icons.sms_outlined),
                    label: Text(
                      L.t(
                        'Verify by phone (SMS)',
                        'التحقق عن طريق الهاتف (SMS)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    L.t(
                      'If your password is temporary, you will choose a new one after verification.',
                      'إذا كانت كلمة مرورك مؤقتة، رح تختار كلمة مرور جديدة بعد التحقق.',
                    ),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 24),
                  TextButton(
                    onPressed: _busy ? null : _signOut,
                    child: Text(
                      L.t('Cancel and sign out', 'إلغاء وتسجيل الخروج'),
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
