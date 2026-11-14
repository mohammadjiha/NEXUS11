import 'dart:async';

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
///  * by email — a fresh confirmation link for THIS sign-in, opened on this
///    phone. An email that was verified before does not count.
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
    extends ConsumerState<LoginVerificationScreen> {
  EmailLoginService? _email;
  bool _busy = true;
  bool _phone = false;
  bool _sent = false;
  String? _error;
  Timer? _timer;
  int _cooldown = 0;

  @override
  void initState() {
    super.initState();
    emailLoginLink.addListener(_onLink);
    unawaited(_prepare());
  }

  @override
  void dispose() {
    emailLoginLink.removeListener(_onLink);
    _timer?.cancel();
    super.dispose();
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
        await service.clear();
        if (mounted) setState(() => _phone = true);
        return;
      }
      final pending = await service.pending();
      if (!mounted) return;
      setState(() {
        _email = service;
        _sent = pending != null;
        _busy = false;
      });
      if (pending != null) _startCooldown(pending.createdAt);
      _onLink();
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
        await service.clear();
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
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _message(e.code));
    } catch (e, st) {
      reportSilentError(e, st, 'auth.loginVerification.send');
      if (mounted) setState(() => _error = _message('unavailable'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onLink() {
    final link = emailLoginLink.value;
    if (!mounted ||
        _busy ||
        _phone ||
        !_sent ||
        _email == null ||
        link == null) {
      return;
    }
    unawaited(_verify(link));
  }

  Future<void> _verify(Uri link) async {
    final service = _email!;
    setState(() {
      _busy = true;
      _error = null;
    });
    emailLoginLink.value = null;
    try {
      if (await _requiresNativeMfa()) {
        await service.clear();
        if (mounted) setState(() => _phone = true);
        return;
      }
      await service.verify(link);
      if (!mounted || _phone) return;
      completeLogin2FA();
      // The router sends a temporary password to /change_password first.
      context.go(homeRouteForCurrentRole());
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _message(e.code));
    } catch (e, st) {
      reportSilentError(e, st, 'auth.loginVerification.verify');
      if (mounted) setState(() => _error = _message('unavailable'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _usePhone() async {
    if (_busy) return;
    setState(() => _busy = true);
    await _email?.clear();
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
      await _email?.clear();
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
    'invalid-action-code' || 'expired-action-code' || 'user-mismatch' => L.t(
      'Open the latest link on the phone you requested it from, or request a new one.',
      'افتح آخر رابط على نفس الهاتف اللي طلبته منه، أو اطلب رابطاً جديداً.',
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
                            'Open the latest confirmation link from your email on this phone. You will continue here automatically.',
                            'افتح آخر رابط تأكيد من بريدك على هذا الهاتف. رح تكمل هون تلقائياً.',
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
