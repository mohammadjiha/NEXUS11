// «Forgot password» by email: the second way back in, next to the SMS code
// of ForgotPhoneScreen.
//
// The app only asks for the link here. The link opens Firebase's own page,
// where the new password is set on the account's Firebase Auth credential:
// the one password every sign-in checks. The copies the app keeps next to it
// (a staff-set password, the temporary-password flag) catch up on the next
// sign-in — see AuthRepository.syncPasswordState.

import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../data/auth_repository.dart';

class ForgotEmailScreen extends ConsumerStatefulWidget {
  const ForgotEmailScreen({super.key, this.initialEmail});

  /// What was typed on the login form, so it need not be typed twice.
  final String? initialEmail;

  @override
  ConsumerState<ForgotEmailScreen> createState() => _ForgotEmailScreenState();
}

class _ForgotEmailScreenState extends ConsumerState<ForgotEmailScreen> {
  static final _emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  late final _emailController = TextEditingController(
    text: widget.initialEmail?.trim() ?? '',
  );

  bool _loading = false;
  bool _sent = false;
  bool _usePhone = false;
  String? _error;

  Timer? _resendTimer;
  int _resendSeconds = 0;

  @override
  void dispose() {
    _emailController.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  String get _email => _emailController.text.trim();

  void _startResendCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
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

  Future<void> _send() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    if (!_emailRe.hasMatch(_email)) {
      setState(() {
        _error = L.t('Enter a valid email.', 'اكتب إيميل صحيح.');
        _usePhone = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _usePhone = false;
    });
    try {
      final result = await ref
          .read(authRepositoryProvider)
          .requestPasswordResetEmail(_email);
      if (!mounted) return;
      switch (result) {
        case PasswordResetEmailResult.sent:
          setState(() => _sent = true);
          _startResendCountdown();
        case PasswordResetEmailResult.usePhone:
          setState(() {
            _usePhone = true;
            _error = L.t(
              'This account has no email of its own. Reset your password with a code to your phone instead.',
              'هالحساب ما إله إيميل خاص فيه. غيّر كلمة المرور برمز على رقم تلفونك.',
            );
          });
        case PasswordResetEmailResult.tooMany:
          setState(
            () => _error = L.t(
              'You asked a moment ago. Wait a minute, then try again.',
              'طلبت قبل شوي. استنى دقيقة وجرّب مرة ثانية.',
            ),
          );
      }
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.code == 'invalid-argument'
            ? L.t('Enter a valid email.', 'اكتب إيميل صحيح.')
            : 'generic_error_retry'.tr(context),
      );
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_email_screen');
      if (!mounted) return;
      setState(() => _error = 'generic_error_retry'.tr(context));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _backToLogin() {
    final email = _email;
    context.go(
      email.isEmpty ? '/login' : '/login?email=${Uri.encodeComponent(email)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToLogin();
      },
      child: Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            surfaceTintColor: Colors.transparent,
            leadingWidth: 16.w,
            leading: IconButton(
              tooltip: L.t('Back', 'رجوع'),
              icon: Container(
                width: 11.w,
                height: 11.w,
                decoration: const BoxDecoration(
                  color: Hp.fill,
                  shape: BoxShape.circle,
                ),
                child: AppGlyph(
                  PhosphorIconsDuotone.arrowLeft,
                  matchTextDirection: true,
                  size: 15.sp,
                  color: Hp.ink,
                ),
              ),
              onPressed: _backToLogin,
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _sent ? _buildSent() : _buildForm(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 24.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
            height: 1.25,
            letterSpacing: -0.3,
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w500,
            height: 1.6,
            color: Hp.muted,
          ),
        ),
      ],
    );
  }

  Widget _buildForm() {
    final radius = BorderRadius.all(Radius.circular(3.5.w));
    const side = BorderSide(color: Hp.line);
    return Column(
      key: const ValueKey('form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          L.t('Reset by email', 'تغيير كلمة المرور بالإيميل'),
          L.t(
            "Type your account's email. We'll send a link to choose a new password.",
            'اكتب إيميل حسابك، وبنبعتلك رابط تختار فيه كلمة مرور جديدة.',
          ),
        ),
        SizedBox(height: 4.h),
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.email],
          textDirection: TextDirection.ltr,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _send(),
          cursorColor: Hp.orange,
          style: TextStyle(
            fontSize: 15.sp,
            fontWeight: FontWeight.w600,
            color: Hp.ink,
          ),
          decoration: InputDecoration(
            labelText: L.t('Email', 'الإيميل'),
            hintText: 'name@example.com',
            prefixIcon: const AppGlyph(PhosphorIconsDuotone.envelopeSimple),
            floatingLabelStyle: const TextStyle(
              color: Hp.orangeText,
              fontWeight: FontWeight.w700,
            ),
            labelStyle: const TextStyle(color: Hp.muted),
            hintStyle: const TextStyle(color: Hp.faint),
            prefixIconColor: Hp.muted,
            filled: true,
            fillColor: Hp.fill,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 4.w,
              vertical: 2.h,
            ),
            border: OutlineInputBorder(borderRadius: radius, borderSide: side),
            enabledBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: side,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: const BorderSide(color: Hp.orange, width: 1.5),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: EdgeInsets.only(top: 1.5.h),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(
                  color: Hp.danger,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        if (_usePhone)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => context.go('/forgot_phone'),
              child: Text(
                L.t('Use a code to my phone', 'استخدم رمز على تلفوني'),
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.orangeText,
                ),
              ),
            ),
          ),
        SizedBox(height: 4.h),
        _primaryButton(
          label: L.t('Send the link', 'ابعت الرابط'),
          onPressed: _send,
        ),
      ],
    );
  }

  Widget _buildSent() {
    return Column(
      key: const ValueKey('sent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(
          L.t('Check your email', 'شيّك على إيميلك'),
          L.t(
            'If $_email belongs to an account, a link to choose a new password is on its way. Look in spam too. Open it, pick a password of at least 8 characters, then come back and sign in with it.',
            'إذا $_email تابع لحساب، رح يوصلك رابط تختار فيه كلمة مرور جديدة. شوف كمان بالـ Spam. افتحه، اختار كلمة مرور 8 أحرف أو أكثر، وارجع سجّل دخول فيها.',
          ),
        ),
        SizedBox(height: 3.h),
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(3.5.w),
          ),
          child: Text(
            L.t(
              'The new password works everywhere you sign in to NEXUS, and the old one stops working.',
              'كلمة المرور الجديدة بتشتغل بكل مكان بتسجّل فيه دخول على NEXUS، والقديمة بتوقف.',
            ),
            style: TextStyle(
              fontSize: 13.sp,
              height: 1.6,
              fontWeight: FontWeight.w600,
              color: Hp.inkSoft,
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: EdgeInsets.only(top: 1.5.h),
            child: Text(
              _error!,
              style: TextStyle(
                color: Hp.danger,
                fontSize: 13.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        SizedBox(height: 4.h),
        _primaryButton(
          label: L.t('Back to sign in', 'رجوع لتسجيل الدخول'),
          onPressed: _backToLogin,
        ),
        SizedBox(height: 1.5.h),
        Center(
          child: _resendSeconds > 0
              ? Text(
                  L.t(
                    'Resend in $_resendSeconds s',
                    'إعادة الإرسال بعد $_resendSeconds ثانية',
                  ),
                  style: TextStyle(fontSize: 13.sp, color: Hp.muted),
                )
              : TextButton(
                  onPressed: _loading ? null : _send,
                  child: Text(
                    L.t('Resend the link', 'ابعت الرابط مرة ثانية'),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.orangeText,
                    ),
                  ),
                ),
        ),
        TextButton(
          onPressed: () => setState(() {
            _sent = false;
            _error = null;
          }),
          child: Text(
            L.t('Use another email', 'استخدم إيميل ثاني'),
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _primaryButton({
    required String label,
    required VoidCallback onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Hp.orange,
          foregroundColor: Hp.onOrange,
          disabledBackgroundColor: Hp.fill,
          elevation: 0,
          padding: EdgeInsets.symmetric(vertical: 2.2.h),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        child: _loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Hp.onOrange,
                ),
              )
            : Text(
                label,
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w800),
              ),
      ),
    );
  }
}
