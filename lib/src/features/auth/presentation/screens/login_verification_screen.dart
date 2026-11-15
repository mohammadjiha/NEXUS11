import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/router/app_router.dart'
    show completeLogin2FA, homeRouteForCurrentRole;
import '../../../user/data/user_repository.dart'
    show pendingGymCodeProvider, pendingGymIdProvider;
import '../../data/auth_repository.dart' show authRepositoryProvider;
import '../../services/account_notice.dart' show SignInMethod;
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
      ref.read(pendingGymIdProvider.notifier).set(null);
      ref.read(pendingGymCodeProvider.notifier).set(null);
      completeLogin2FA(method: SignInMethod.emailLink);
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
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    // Same look as VerifyPhone2FAScreen: white page, back circle, indigo
    // shield tile, heavy navy title, muted subtitle, pill buttons.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_signOut());
      },
      child: Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 3.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _BackCircle(onTap: _busy ? null : _signOut),
                  SizedBox(height: 4.h),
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
                    child: AppGlyph(
                      _sent
                          ? PhosphorIconsDuotone.envelopeSimpleOpen
                          : PhosphorIconsDuotone.shieldCheck,
                      size: 26.sp,
                      color: Hp.orangeText,
                    ),
                  ),
                  SizedBox(height: 2.5.h),
                  Text(
                    _sent
                        ? L.t('Check your email', 'شيّك بريدك')
                        : L.t('Confirm your sign-in', 'تأكيد تسجيل الدخول'),
                    style: TextStyle(
                      fontSize: 26.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                      height: 1.2,
                      letterSpacing: -0.3,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  if (_sent && hasEmail)
                    Text.rich(
                      TextSpan(
                        text: L.t(
                          'We sent a confirmation link to ',
                          'بعتنا رابط تأكيد على ',
                        ),
                        children: [
                          TextSpan(
                            text: '\u2066$email\u2069',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Hp.ink,
                            ),
                          ),
                          TextSpan(
                            text: L.t(
                              '. Open it on any device; you will continue here automatically.',
                              '. افتحه من أي جهاز، ورح تكمل هون تلقائياً.',
                            ),
                          ),
                        ],
                      ),
                      style: _subtitleStyle,
                    )
                  else
                    Text(
                      L.t(
                        'Choose how to verify it is you.',
                        'اختار كيف بدك تأكد إنه إنت.',
                      ),
                      style: _subtitleStyle,
                    ),
                  SizedBox(height: 4.h),
                  if (_error != null) _ErrorBox(_error!),
                  if (_sent) ..._waiting() else ..._choices(hasEmail),
                  SizedBox(height: 2.h),
                  if (!_sent)
                    Row(
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.lockKey,
                          size: 14.sp,
                          color: Hp.muted,
                        ),
                        SizedBox(width: 2.w),
                        Expanded(
                          child: Text(
                            L.t(
                              'If your password is temporary, you will choose a new one after verification.',
                              'إذا كلمة مرورك مؤقتة، رح تختار وحدة جديدة بعد التحقق.',
                            ),
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              color: Hp.muted,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  SizedBox(height: 3.h),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: _busy ? null : _signOut,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.symmetric(vertical: 1.6.h),
                      ),
                      child: Text(
                        'cancel_and_logout'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                          color: Hp.muted,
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

  TextStyle get _subtitleStyle => TextStyle(
    fontSize: 14.sp,
    fontWeight: FontWeight.w500,
    color: Hp.muted,
    height: 1.6,
  );

  List<Widget> _choices(bool hasEmail) => [
    _OptionCard(
      icon: PhosphorIconsDuotone.envelopeSimple,
      title: L.t('Email', 'البريد الإلكتروني'),
      subtitle: L.t('We send a confirmation link', 'منبعتلك رابط تأكيد'),
      busy: _busy && _email != null,
      onTap: _busy || !hasEmail
          ? null
          : (_email == null ? _prepare : _sendEmail),
    ),
    SizedBox(height: 1.5.h),
    _OptionCard(
      icon: PhosphorIconsDuotone.chatCircleText,
      title: L.t('Phone (SMS)', 'الهاتف (SMS)'),
      subtitle: L.t('We text you a 6-digit code', 'منبعتلك كود من 6 أرقام'),
      onTap: _busy ? null : _usePhone,
    ),
  ];

  List<Widget> _waiting() => [
    Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 18.sp,
            height: 18.sp,
            child: const CircularProgressIndicator(
              color: Hp.orange,
              strokeWidth: 2.5,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(
              L.t('Waiting for you to open the link…', 'بنستنى تفتح الرابط…'),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: Hp.ink,
              ),
            ),
          ),
        ],
      ),
    ),
    SizedBox(height: 2.h),
    Center(
      child: _cooldown > 0
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.clock,
                  size: 15.sp,
                  color: Hp.muted,
                ),
                SizedBox(width: 1.5.w),
                Text(
                  L.t(
                    'Resend in $_cooldown s',
                    'إعادة الإرسال بعد $_cooldown ثانية',
                  ),
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                  ),
                ),
              ],
            )
          : TextButton.icon(
              onPressed: _busy ? null : _sendEmail,
              icon: AppGlyph(
                PhosphorIconsDuotone.arrowClockwise,
                size: 17.sp,
                color: Hp.orangeText,
              ),
              label: Text(
                L.t('Resend the link', 'إعادة إرسال الرابط'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.orangeText,
                ),
              ),
            ),
    ),
    SizedBox(height: 2.h),
    _OptionCard(
      icon: PhosphorIconsDuotone.chatCircleText,
      title: L.t('Use SMS instead', 'استخدم الهاتف (SMS) بدلاً'),
      subtitle: L.t('We text you a 6-digit code', 'منبعتلك كود من 6 أرقام'),
      onTap: _busy ? null : _usePhone,
    ),
  ];
}

class _BackCircle extends StatelessWidget {
  const _BackCircle({required this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 11.w,
      height: 11.w,
      decoration: const BoxDecoration(color: Hp.fill, shape: BoxShape.circle),
      child: AppGlyph(
        PhosphorIconsDuotone.arrowLeft,
        matchTextDirection: true,
        size: 15.sp,
        color: Hp.ink,
      ),
    ),
  );
}

/// One way to verify: icon tile, title, one line, chevron.
class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.busy = false,
  });

  final DuoIcon icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null && !busy ? 0.55 : 1,
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(4.w),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4.w),
        child: Ink(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4.w),
            border: Border.all(color: Hp.line),
            boxShadow: Hp.cardShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 12.w,
                height: 12.w,
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                alignment: Alignment.center,
                child: AppGlyph(icon, size: 20.sp, color: Hp.orangeText),
              ),
              SizedBox(width: 3.5.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
              if (busy)
                SizedBox(
                  width: 16.sp,
                  height: 16.sp,
                  child: const CircularProgressIndicator(
                    color: Hp.orange,
                    strokeWidth: 2.2,
                  ),
                )
              else
                AppGlyph(
                  PhosphorIconsDuotone.caretRight,
                  matchTextDirection: true,
                  size: 16.sp,
                  color: Hp.faint,
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: EdgeInsets.only(bottom: 2.h),
    padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.2.h),
    decoration: BoxDecoration(
      color: Hp.dangerBg,
      borderRadius: BorderRadius.circular(3.w),
    ),
    child: Row(
      children: [
        AppGlyph(
          PhosphorIconsDuotone.warningCircle,
          size: 16.sp,
          color: Hp.danger,
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              fontSize: 13.sp,
              color: Hp.danger,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}
