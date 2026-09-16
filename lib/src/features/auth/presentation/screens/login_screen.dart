import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../../../core/router/app_router.dart'
    show prepareLogin2FA, isLogin2FAPending;
import '../../../../core/utils/firebase_auth_error_mapper.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/utils/role_utils.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart'
    show AccountLockedException, DeviceLockedException, WrongCredentialsException;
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
  //   _tLabel    12.5              the label above a field
  //   _tMeta     13                "Remember me", "Forgot password?"
  //   _tButton   17                Sign In
  //
  // Every tier keeps its subtitle near 0.8x its title. Before, the headline
  // was 24 over a 13 subtitle — a ratio of 0.54 — while the field labels sat
  // at 11, smaller than anything else on a screen with only six elements on
  // it. There was room to be bigger everywhere.
  static const _tTitle = 28.0;
  static const _sTitle = 14.5;
  static const _tField = 15.5;
  static const _tLabel = 12.5;
  static const _tMeta = 13.0;
  static const _tButton = 17.0;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _isEmailOk = false;
  bool _isPasswordOk = false;
  bool _rememberMe = false;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(() {
      final isOk =
          _emailController.text.contains('@') &&
          _emailController.text.contains('.');
      if (_isEmailOk != isOk) setState(() => _isEmailOk = isOk);
    });
    _passwordController.addListener(() {
      final isOk = _passwordController.text.length >= 8;
      if (_isPasswordOk != isOk) setState(() => _isPasswordOk = isOk);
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
    if (_emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('auth_fill_fields'.tr(context)),
          backgroundColor: const Color(0xFFE53935),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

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
    IconData? prefixIcon,
    Color? prefixIconColor,
    bool obscureText = false,
    VoidCallback? onToggleVisibility,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 1.w),
          child: Text(
            label.toUpperCase(),
            style: TextStyle(
              fontSize: _tLabel.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF3A3A3C),
              letterSpacing: 0.4,
            ),
          ),
        ),
        SizedBox(height: 0.9.h),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF5F5F7),
            borderRadius: BorderRadius.circular(3.5.w),
            border: Border.all(
              // Valid and focused are both kBrandOrange now — the field only
              // ever lights up in one colour, and it is the brand's.
              color: isOk || isFocusedBlue
                  ? kBrandOrange
                  : const Color(0xFFE5E5EA),
              width: isOk || isFocusedBlue ? 1.5 : 1,
            ),
          ),
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.3.h),
          child: Row(
            children: [
              if (prefixIcon != null) ...[
                Icon(
                  prefixIcon,
                  color: prefixIconColor ?? const Color(0xFF8E8E93),
                  size: 18,
                ),
                SizedBox(width: 2.5.w),
              ],
              Expanded(
                child: TextFormField(
                  controller: controller,
                  obscureText: obscureText,
                  style: TextStyle(
                    fontSize: _tField.sp,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF0D0D0F),
                  ),
                  cursorColor: kBrandOrange,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: const Color(0xFFB0B0B5),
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
                const Icon(Icons.check, color: kBrandOrange, size: 18),
              if (isPassword)
                GestureDetector(
                  onTap: onToggleVisibility,
                  child: Icon(
                    obscureText
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: const Color(0xFF8E8E93),
                    size: 20,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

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

        // If 2FA is pending the router already redirected to /phone_2fa.
        // Skip manual navigation here — let VerifyPhone2FAScreen handle it.
        if (isLogin2FAPending) return;

        final user = FirebaseAuth.instance.currentUser;
        if (user != null) {
          final userRepo = ref.read(userRepositoryProvider);
          final userModel = await userRepo.getUser(user.uid);
          final role = userModel?.role?.toLowerCase() ?? 'player';

          if (!context.mounted) return;
          if (AppRole.isSuperAdmin(role)) {
            context.go('/super_admin');
          } else if (role == AppRole.admin || role == AppRole.owner || role == AppRole.gymAdmin) {
            context.go('/admin');
          } else if (AppRole.isPrivileged(role)) {
            context.go('/coach_dashboard');
          } else {
            context.go('/dashboard');
          }
        } else {
          if (!context.mounted) return;
          context.go('/dashboard');
        }
      }
      if (state.hasError && !state.isLoading) {
        if (!context.mounted) return;

        final error = state.error!;
        final String message;
        if (error is AccountLockedException) {
          final minutes = (error.remaining.inSeconds / 60).ceil().clamp(1, 999);
          message = 'account_locked_message'.trP(context, {'minutes': minutes});
        } else if (error is WrongCredentialsException) {
          message = error.attemptsRemaining > 0
              ? 'wrong_creds_attempts_left'
                  .trP(context, {'n': error.attemptsRemaining})
              : FirebaseAuthErrorMapper.toMessage(context, error);
        } else if (error is DeviceLockedException) {
          message = 'device_locked_message'.tr(context);
        } else {
          message = FirebaseAuthErrorMapper.toMessage(context, error);
        }

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: const Color(0xFFE53935),
            behavior: SnackBarBehavior.floating,
          ),
        );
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
          padding: EdgeInsets.fromLTRB(
            4.w,
            2.5.h,
            4.w,
            2.5.h + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── زر الرجوع ──
                Align(
                  alignment: AlignmentDirectional.centerStart,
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
                        color: Color(0xFFF5F5F7),
                        shape: BoxShape.circle,
                      ),
                      // arrow_back carries matchTextDirection — Flutter mirrors
                      // it for Arabic. Do not swap it manually as well.
                      child: Icon(
                        Icons.arrow_back_rounded,
                        size: 16.sp,
                        color: const Color(0xFF1C1C1E),
                      ),
                    ),
                  ),
                ),
                SizedBox(height: 3.h),

                // ── لوغو ──
                Center(
                  child: Container(
                    width: 20.w,
                    height: 20.w,
                    decoration: BoxDecoration(
                      color: kBrandOrange,
                      borderRadius: BorderRadius.circular(6.w),
                    ),
                    padding: EdgeInsets.all(4.w),
                    child: Image.asset(
                      'assets/images/nexus_logo_white.png',
                      // 20.w box less 4.w padding on each side.
                      cacheWidth: decodePx(context, 12.w),
                      errorBuilder: (c, e, s) => Icon(
                        Icons.fitness_center_rounded,
                        color: Colors.white,
                        size: 9.w,
                      ),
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
                    color: const Color(0xFF0D0D0F),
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
                    color: const Color(0xFF6E6E73),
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
                  prefixIcon: Icons.email_outlined,
                  // Orange once valid, matching the border and the check mark
                  // beside it — one signal, one colour.
                  prefixIconColor: _isEmailOk
                      ? kBrandOrange
                      : const Color(0xFF8E8E93),
                ),

                SizedBox(height: 2.h),

                // ── حقل كلمة المرور ──
                _buildInputField(
                  label: 'auth_password'.tr(context),
                  hint: 'auth_password_hint'.tr(context),
                  controller: _passwordController,
                  isPassword: true,
                  isOk: _isPasswordOk,
                  obscureText: isObscured,
                  onToggleVisibility: () => ref
                      .read(loginPasswordVisibilityProvider.notifier)
                      .toggle(),
                  prefixIcon: Icons.lock_outline,
                  prefixIconColor: _isPasswordOk
                      ? kBrandOrange
                      : const Color(0xFF8E8E93),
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
                            activeColor: kBrandOrange,
                            checkColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4),
                            ),
                            side: const BorderSide(
                              color: Color(0xFFC7C7CC),
                              width: 1.5,
                            ),
                          ),
                        ),
                        SizedBox(width: 2.w),
                        Text(
                          'auth_remember_me'.tr(context),
                          style: TextStyle(
                            fontSize: _tMeta.sp,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF3A3A3C),
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: () => _showForgotPasswordDialog(context),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'auth_forgot_password'.tr(context),
                        style: TextStyle(
                          fontSize: _tMeta.sp,
                          fontWeight: FontWeight.w700,
                          color: kBrandOrange,
                        ),
                      ),
                    ),
                  ],
                ),

                SizedBox(height: 3.h),

                // ── زر تسجيل الدخول ──
                GestureDetector(
                  onTap: isLoading ? null : () => _submit(context),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(vertical: 2.1.h),
                    decoration: BoxDecoration(
                      color: kBrandOrange,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Center(
                      child: isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(
                              'auth_sign_in'.tr(context),
                              style: TextStyle(
                                fontSize: _tButton.sp,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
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
