import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart' show NxMotion;
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/router/app_router.dart'
    show prepareLogin2FA;
import '../../../../core/utils/firebase_auth_error_mapper.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart'
    show AccountLockedException, WrongCredentialsException;
import '../controllers/auth_controller.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final String? initialEmail;

  const LoginScreen({super.key, this.initialEmail});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  // ── Type scale ─────────────────────────────────────────────────────────────
  // Written out here rather than scattered through the widgets, because the
  // sizes only mean anything relative to each other.
  //
  //   _tTitle  28 / _sTitle 14.5   "Welcome back" and the line under it
  //   _tField    15.5              what you type, and its placeholder
  //   _tLabel    13.5              the label above a field
  //   _tMeta     13.5              "Remember me", "Forgot password?", sign-up
  //   _tButton   17                Sign In
  //
  // Every tier keeps its subtitle near 0.8x its title. Before, the headline
  // was 24 over a 13 subtitle — a ratio of 0.54 — while the field labels sat
  // at 11, smaller than anything else on a screen with only six elements on
  // it. There was room to be bigger everywhere. The label and meta lines
  // then went from 12.5/13 to 13.5: at 12.5 in w800 inkSoft, upper-cased,
  // the labels read as fine print rather than as the name of the field.
  static const _tTitle = 28.0;
  static const _sTitle = 14.5;
  static const _tField = 15.5;
  static const _tLabel = 13.5;
  static const _tMeta = 13.5;
  static const _tButton = 17.0;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _isEmailOk = false;
  bool _isPasswordOk = false;
  bool _rememberMe = false;

  // The one message the form is showing, if any — inline under the fields
  // rather than in a snackbar, so it is still there when the user looks back
  // at what they typed. Cleared as soon as they start correcting.
  String? _formError;
  bool _emailMissing = false;
  bool _passwordMissing = false;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(() {
      final isOk =
          _emailController.text.contains('@') &&
          _emailController.text.contains('.');
      if (_isEmailOk != isOk) setState(() => _isEmailOk = isOk);
      _clearFormError();
    });
    _passwordController.addListener(() {
      final isOk = _passwordController.text.length >= 8;
      if (_isPasswordOk != isOk) setState(() => _isPasswordOk = isOk);
      _clearFormError();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final prefs = ref.read(sharedPreferencesProvider);
      final rememberMe = prefs.getBool('remember_me') ?? false;
      if (widget.initialEmail != null &&
          widget.initialEmail!.trim().isNotEmpty) {
        _emailController.text = widget.initialEmail!.trim();
        return;
      }
      if (rememberMe) {
        final savedEmail = prefs.getString('saved_email');
        // Passwords are never persisted — only the email is restored
        setState(() {
          _rememberMe = true;
          if (savedEmail != null) _emailController.text = savedEmail;
        });
      }
    });
  }

  void _clearFormError() {
    if (_formError == null && !_emailMissing && !_passwordMissing) return;
    setState(() {
      _formError = null;
      if (_emailController.text.trim().isNotEmpty) _emailMissing = false;
      if (_passwordController.text.isNotEmpty) _passwordMissing = false;
    });
  }

  void _showFormError(String message) {
    // Rejection is acknowledged, not amplified — a light tap, never heavy.
    HapticFeedback.lightImpact();
    setState(() => _formError = message);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _showForgotPasswordDialog(BuildContext context) async {
    // go (not push) so '/forgot_phone' becomes the canonical location. With
    // push, '/login' stays underneath and the router's refresh (fired when the
    // OTP step signs in via signInWithCredential) re-evaluates against '/login'
    // and yanks the user into the account BEFORE the new-password step shows.
    context.go('/forgot_phone');
  }

  void _submit(BuildContext context) {
    FocusScope.of(context).unfocus();
    final emailMissing = _emailController.text.trim().isEmpty;
    final passwordMissing = _passwordController.text.isEmpty;
    if (emailMissing || passwordMissing) {
      setState(() {
        _emailMissing = emailMissing;
        _passwordMissing = passwordMissing;
      });
      _showFormError('auth_fill_fields'.tr(context));
      return;
    }
    setState(() => _formError = null);
    HapticFeedback.lightImpact();

    final prefs = ref.read(sharedPreferencesProvider);
    if (_rememberMe) {
      prefs.setBool('remember_me', true);
      prefs.setString('saved_email', _emailController.text.trim());
      // Never store the password — Firebase handles session persistence automatically
    } else {
      prefs.setBool('remember_me', false);
      prefs.remove('saved_email');
      prefs.remove('saved_password'); // Remove any previously stored password
    }

    final pendingGymId = ref.read(pendingGymIdProvider);
    // Arm the 2FA trigger — if the user has a phone in Firestore, the router
    // will redirect to /phone_2fa immediately after auth state changes.
    prepareLogin2FA();
    ref
        .read(authControllerProvider.notifier)
        .signIn(
          _emailController.text.trim(),
          _passwordController.text.trim(),
          requiredGymId: pendingGymId,
        );
  }

  Widget _buildInputField({
    required String label,
    required String hint,
    required TextEditingController controller,
    bool isPassword = false,
    bool isFocusedBlue = false,
    bool isOk = false,
    bool hasError = false,
    bool enabled = true,
    DuoIcon? prefixIcon,
    Color? prefixIconColor,
    bool obscureText = false,
    VoidCallback? onToggleVisibility,
    TextInputType? keyboardType,
  }) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 1.w),
          // Full ink and no upper-casing: Arabic has no capitals, and in
          // English the caps only made a short label harder to read.
          child: Text(
            label,
            style: TextStyle(
              fontSize: _tLabel.sp,
              fontWeight: FontWeight.w700,
              color: Hp.ink,
            ),
          ),
        ),
        SizedBox(height: 0.9.h),
        AnimatedContainer(
          duration: _motion(NxMotion.fast),
          curve: NxMotion.standard,
          decoration: BoxDecoration(
            color: isOk || hasError ? Hp.surface : Hp.fill,
            borderRadius: BorderRadius.circular(3.5.w),
            border: Border.all(
              // Valid and focused are both Hp.orange — the field only
              // ever lights up in one colour, and it is the brand's. A field
              // left empty on submit takes the danger colour instead.
              color: hasError
                  ? Hp.danger
                  : isOk || isFocusedBlue
                  ? Hp.orange
                  : Hp.line,
              width: hasError || isOk || isFocusedBlue ? 1.5 : 1,
            ),
          ),
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.3.h),
          child: Row(
            children: [
              if (prefixIcon != null) ...[
                AppGlyph(
                  prefixIcon,
                  color: prefixIconColor ?? Hp.muted,
                  size: 18,
                ),
                SizedBox(width: 2.5.w),
              ],
              Expanded(
                child: TextFormField(
                  controller: controller,
                  // Read-only while signing in, so what is being checked is
                  // what stays on screen.
                  readOnly: !enabled,
                  obscureText: obscureText,
                  keyboardType: keyboardType,
                  autocorrect: false,
                  enableSuggestions: !isPassword,
                  // An email or a password is Latin text: typed left to
                  // right so "@", "." and the cursor stay where they belong,
                  // but kept against the label's edge in the Arabic layout.
                  textDirection: TextDirection.ltr,
                  textAlign: isAr ? TextAlign.right : TextAlign.left,
                  style: TextStyle(
                    fontSize: _tField.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.ink,
                  ),
                  cursorColor: Hp.orange,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: Hp.faint,
                      fontSize: _tField.sp,
                      fontWeight: FontWeight.w500,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    errorStyle: const TextStyle(
                      height: 0,
                      color: Colors.transparent,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.transparent,
                    contentPadding: EdgeInsets.symmetric(vertical: 1.3.h),
                  ),
                ),
              ),
              if (isOk && !isPassword)
                const AppGlyph(
                  PhosphorIconsDuotone.checkCircle,
                  color: Hp.orangeText,
                  size: 20,
                ),
              if (isPassword)
                // An IconButton rather than a bare GestureDetector: a 44pt
                // target and a name a screen reader can say.
                IconButton(
                  onPressed: onToggleVisibility,
                  tooltip: obscureText
                      ? 'auth_show_password'.tr(context)
                      : 'auth_hide_password'.tr(context),
                  constraints: const BoxConstraints(
                    minWidth: 44,
                    minHeight: 44,
                  ),
                  padding: EdgeInsets.zero,
                  icon: AppGlyph(
                    obscureText
                        ? PhosphorIconsDuotone.eyeSlash
                        : PhosphorIconsDuotone.eye,
                    color: Hp.muted,
                    size: 20,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _showGymMismatchDialog(String code) {
    final noCode = code == 'gym-code-needed';
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.w)),
        icon: AppGlyph(PhosphorIconsDuotone.buildings, color: Hp.orange, size: 28.sp),
        title: Text(
          noCode
              ? L.t('Enter your gym code first', 'اكتب كود ناديك أول')
              : L.t('This email is not registered in this gym',
                  'هالإيميل مش مسجّل بهالنادي'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
        content: Text(
          noCode
              ? L.t(
                  'This account belongs to a gym. Go back, enter your gym\'s code, then sign in. Ask your coach or the gym owner for the code.',
                  'هالحساب تابع لنادي. ارجع واكتب كود ناديك، وبعدين سجّل دخول. الكود بتاخده من المدرب تبعك أو من صاحب النادي.',
                )
              : L.t(
                  'The email you entered does not belong to the gym whose code you typed. Check the gym code with your coach or the gym owner.',
                  'الإيميل اللي حطيته مش مخصّص للنادي اللي كتبت كوده. تأكد من كود النادي من المدرب تبعك أو من صاحب النادي.',
                ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.sp, height: 1.55, color: Hp.inkSoft),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('OK', 'تمام'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.muted)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              // Back to the gym-code screen this form was opened from.
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/onboarding_gym');
              }
            },
            child: Text(L.t('Change gym code', 'غيّر كود النادي'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.orangeText)),
          ),
        ],
      ),
    );
  }

  /// Every animation here collapses to nothing when the system asks for
  /// reduced motion; the end state is the same either way.
  Duration _motion(Duration d) =>
      MediaQuery.of(context).disableAnimations ? Duration.zero : d;

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authControllerProvider);
    final isLoading = authState.isLoading;
    final isObscured = ref.watch(loginPasswordVisibilityProvider);

    ref.listen<AsyncValue<void>>(authControllerProvider, (prev, state) async {
      if (!state.isLoading &&
          !state.hasError &&
          state.hasValue &&
          prev != null &&
          prev.isLoading) {
        ref.read(pendingGymIdProvider.notifier).set(null);
        ref.read(pendingGymCodeProvider.notifier).set(null);

        // No navigation from here — the router decides where a fresh sign-in
        // goes, and it is the only one that can.
        //
        // This used to read the role and context.go() home itself. But it ran
        // the moment Firebase said "signed in", which is BEFORE the user
        // document arrives — and the document is what arms the phone OTP, the
        // temporary-password change, the consent screen and the account
        // checks. So the home screen was built for a frame and then yanked to
        // /phone_2fa (or wherever) when the document landed: the inside of
        // the account flashed in front of someone who had not finished
        // signing in. The `isLogin2FAPending` guard here could not help — it
        // was still false at that point for the same reason.
        //
        // The router's rule for a signed-in user on /login waits for the
        // document, runs every gate first, and only then sends them home.
      }
      if (state.hasError && !state.isLoading) {
        if (!context.mounted) return;

        final error = state.error!;
        // Device lock / wrong gym / gym inactive come after Firebase said
        // yes, usually once the router has already left this screen — the
        // controller shows those app-wide (AuthController.isPostAuthRejection).
        if (AuthController.isPostAuthRejection(error)) return;
        // The account is not this club's (or no club code was given). Said
        // in a dialog that cannot be missed, and said BEFORE any phone code:
        // the router keeps this screen up until the sign-in has finished its
        // gym check, and the gym check signs the account back out, so the
        // OTP screen — and the SMS it sends — is never reached.
        if (error is FirebaseAuthException &&
            (error.code == 'wrong-gym' ||
                error.code == 'email-not-in-gym' ||
                error.code == 'gym-code-needed')) {
          unawaited(_showGymMismatchDialog(error.code));
          return;
        }
        final String message;
        if (error is AccountLockedException) {
          final minutes = (error.remaining.inSeconds / 60).ceil().clamp(1, 999);
          message = 'account_locked_message'.trP(context, {'minutes': minutes});
        } else if (error is WrongCredentialsException) {
          message = error.attemptsRemaining > 0
              ? 'wrong_creds_attempts_left'
                  .trP(context, {'n': error.attemptsRemaining})
              : FirebaseAuthErrorMapper.toMessage(context, error);
        } else if (error is FirebaseAuthException &&
            error.code == 'email-not-verified') {
          message = L.t(
            'Please verify your email first — check your inbox.',
            'أكّد بريدك الإلكتروني أول — شوف رسائلك.',
          );
        } else {
          final key = FirebaseAuthErrorMapper.toKey(error);
          // An unknown failure says what it was, so it can be traced
          // instead of guessed.
          message = key == 'auth_unexpected_error'
              ? '${key.tr(context)} (${error is FirebaseException ? error.code : error.runtimeType})'
              : key.tr(context);
        }

        // Inline, under the fields it is about — not a snackbar that is
        // gone before the user has re-read what they typed.
        _showFormError(message);
      }
    });

    return Scaffold(
      backgroundColor: Colors.white,
      // true so the scroll view shrinks when the keyboard opens and Flutter can
      // auto-scroll the focused field (e.g. password) up above the keyboard.
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: SingleChildScrollView(
          // Add the keyboard inset to the bottom padding so the last field/
          // button clears the keyboard when focused.
          padding: EdgeInsets.only(
            left: 4.w,
            right: 4.w,
            top: 2.5.h,
            bottom: 2.5.h + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── زر الرجوع ──
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Semantics(
                    button: true,
                    label: MaterialLocalizations.of(context).backButtonTooltip,
                    child: GestureDetector(
                    onTap: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/onboarding');
                      }
                    },
                    child: Container(
                      width: 12.w,
                      height: 12.w,
                      decoration: const BoxDecoration(
                        color: Hp.fill,
                        shape: BoxShape.circle,
                      ),
                      // arrow_back carries matchTextDirection — Flutter mirrors
                      // it for Arabic. Do not swap it manually as well.
                      child: AppGlyph(
                        PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                        size: 16.sp,
                        color: Hp.ink,
                      ),
                    ),
                  ),
                  ),
                ),
                SizedBox(height: 3.h),

                // ── لوغو ──
                Center(
                  // The colour mark on its own, no tile behind it.
                  child: Image.asset(
                    'assets/images/nexus_logo.png',
                    width: 22.w,
                    height: 22.w,
                    cacheWidth: decodePx(context, 22.w),
                    errorBuilder: (c, e, s) => AppGlyph(
                      PhosphorIconsDuotone.barbell,
                      color: Hp.orange,
                      size: 12.w,
                    ),
                  ),
                ),
                SizedBox(height: 3.h),

                // ── العنوان ──
                Text(
                  'auth_welcome_back'.tr(context),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: _tTitle.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: 1.h),
                Text(
                  'auth_sign_in_desc'.tr(context),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: _sTitle.sp,
                    fontWeight: FontWeight.w500,
                    color: Hp.muted,
                    height: 1.5,
                  ),
                ),
                SizedBox(height: 4.h),
                // ── حقل البريد الإلكتروني ──
                _buildInputField(
                  label: 'auth_email'.tr(context),
                  hint: 'auth_email_hint'.tr(context),
                  controller: _emailController,
                  isFocusedBlue: _isEmailOk,
                  isOk: _isEmailOk,
                  hasError: _emailMissing,
                  enabled: !isLoading,
                  prefixIcon: PhosphorIconsDuotone.envelope,
                  keyboardType: TextInputType.emailAddress,
                  // Orange once valid, matching the border and the check mark
                  // beside it — one signal, one colour.
                  prefixIconColor: _isEmailOk ? Hp.orangeText : Hp.muted,
                ),

                SizedBox(height: 2.h),

                // ── حقل كلمة المرور ──
                _buildInputField(
                  label: 'auth_password'.tr(context),
                  hint: 'auth_password_hint'.tr(context),
                  controller: _passwordController,
                  isPassword: true,
                  isOk: _isPasswordOk,
                  hasError: _passwordMissing,
                  enabled: !isLoading,
                  obscureText: isObscured,
                  onToggleVisibility: () => ref
                      .read(loginPasswordVisibilityProvider.notifier)
                      .toggle(),
                  prefixIcon: PhosphorIconsDuotone.lock,
                  prefixIconColor: _isPasswordOk ? Hp.orangeText : Hp.muted,
                ),

                SizedBox(height: 1.h),

                // ── تذكرني & نسيت كلمة المرور ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          height: 24,
                          width: 24,
                          child: Checkbox(
                            value: _rememberMe,
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _rememberMe = val);
                              }
                            },
                            activeColor: Hp.orange,
                            checkColor: Hp.onOrange,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                            side: const BorderSide(
                              color: Hp.faint,
                              width: 1.5,
                            ),
                          ),
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          'auth_remember_me'.tr(context),
                          style: TextStyle(
                            fontSize: _tMeta.sp,
                            fontWeight: FontWeight.w600,
                            color: Hp.inkSoft,
                          ),
                        ),
                      ],
                    ),
                    // Navy, not the burnt orange it was: that orange sits next
                    // to the danger red and read as an error message. And a
                    // 44pt target instead of the bare text's 16pt.
                    TextButton(
                      onPressed: isLoading
                          ? null
                          : () => _showForgotPasswordDialog(context),
                      style: TextButton.styleFrom(
                        foregroundColor: Hp.ink,
                        padding: EdgeInsets.symmetric(horizontal: 2.w),
                        minimumSize: const Size(44, 44),
                      ),
                      child: Text(
                        'auth_forgot_password'.tr(context),
                        style: TextStyle(
                          fontSize: _tMeta.sp,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                          decorationColor: Hp.faint,
                        ),
                      ),
                    ),
                  ],
                ),

                // ── رسالة الخطأ ──
                // One place for every failure the form can report. Announced
                // as a live region so a screen reader hears it too.
                AnimatedSize(
                  duration: _motion(NxMotion.base),
                  curve: NxMotion.enter,
                  alignment: AlignmentDirectional.topCenter,
                  child: _formError == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: EdgeInsets.only(top: 1.2.h),
                          child: Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 3.5.w,
                                vertical: 1.2.h,
                              ),
                              decoration: BoxDecoration(
                                color: Hp.dangerBg,
                                borderRadius: BorderRadius.circular(3.w),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const AppGlyph(
                                    PhosphorIconsDuotone.warningCircle,
                                    color: Hp.danger,
                                    size: 20,
                                  ),
                                  SizedBox(width: 2.5.w),
                                  Expanded(
                                    child: Text(
                                      _formError!,
                                      style: TextStyle(
                                        fontSize: _tMeta.sp,
                                        fontWeight: FontWeight.w600,
                                        color: Hp.danger,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),

                SizedBox(height: 3.h),

                // ── زر تسجيل الدخول ──
                // White on the indigo (6.3:1). The button scales down a touch the
                // moment a finger lands, so the tap is felt before the
                // network answers, and says what it is doing while it waits.
                Listener(
                  onPointerDown: (_) {
                    if (!isLoading) setState(() => _pressed = true);
                  },
                  onPointerUp: (_) => setState(() => _pressed = false),
                  onPointerCancel: (_) => setState(() => _pressed = false),
                  child: AnimatedScale(
                    scale: _pressed ? 0.97 : 1,
                    duration: _motion(NxMotion.fast),
                    curve: NxMotion.standard,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(99),
                        boxShadow: isLoading ? null : Hp.orangeShadow,
                      ),
                      child: FilledButton(
                        onPressed: isLoading ? null : () => _submit(context),
                        style: FilledButton.styleFrom(
                          backgroundColor: Hp.orange,
                          foregroundColor: Hp.onOrange,
                          // Still indigo while busy — a grey button would
                          // read as "not allowed", not "working on it".
                          disabledBackgroundColor: Hp.orange.withValues(
                            alpha: 0.85,
                          ),
                          disabledForegroundColor: Hp.onOrange,
                          minimumSize: Size(double.infinity, 6.5.h),
                          shape: const StadiumBorder(),
                          elevation: 0,
                        ),
                        child: AnimatedSwitcher(
                          duration: _motion(NxMotion.fast),
                          child: isLoading
                              ? Row(
                                  key: const ValueKey('loading'),
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        color: Hp.onOrange,
                                        strokeWidth: 2.5,
                                      ),
                                    ),
                                    SizedBox(width: 3.w),
                                    Text(
                                      'auth_signing_in'.tr(context),
                                      style: TextStyle(
                                        fontSize: _tButton.sp,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                )
                              : Text(
                                  'auth_sign_in'.tr(context),
                                  key: const ValueKey('idle'),
                                  style: TextStyle(
                                    fontSize: _tButton.sp,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),

                SizedBox(height: 2.5.h),

                // ── ما عندك حساب؟ ──
                // Players do not sign themselves up — their club's coach or
                // admin creates the account. The way in for someone with no
                // club is the NEXUS trial request, the same as onboarding.
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'auth_no_account'.tr(context),
                      style: TextStyle(
                        fontSize: _tMeta.sp,
                        fontWeight: FontWeight.w500,
                        color: Hp.muted,
                      ),
                    ),
                    TextButton(
                      onPressed: isLoading
                          ? null
                          : () => context.push('/trial_request'),
                      style: TextButton.styleFrom(
                        foregroundColor: Hp.orangeText,
                        padding: EdgeInsets.symmetric(horizontal: 1.5.w),
                        minimumSize: const Size(44, 44),
                      ),
                      child: Text(
                        'auth_request_trial'.tr(context),
                        style: TextStyle(
                          fontSize: _tMeta.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),

                SizedBox(height: 2.h),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
