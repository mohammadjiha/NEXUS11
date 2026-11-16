part of '../login_screen.dart';

extension _LoginScreenStateClearFormError on _LoginScreenState {
  void _clearFormError() {
    if (_formError == null && !_emailMissing && !_passwordMissing) return;
    _rebuild(() {
      _formError = null;
      if (_emailController.text.trim().isNotEmpty) _emailMissing = false;
      if (_passwordController.text.isNotEmpty) _passwordMissing = false;
    });
  }

  void _showFormError(String message) {
    // Rejection is acknowledged, not amplified — a light tap, never heavy.
    HapticFeedback.lightImpact();
    _rebuild(() => _formError = message);
  }

  /// «Forgot password»: two ways back in. A code by SMS to the phone on the
  /// account (ForgotPhoneScreen), or a link to the account's email
  /// (ForgotEmailScreen). Either one sets the account's one password.
  Future<void> _showForgotPasswordDialog(BuildContext context) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(5.w, 0, 5.w, 2.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                L.t('Reset your password', 'استعادة كلمة المرور'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.ink,
                ),
              ),
              SizedBox(height: 0.6.h),
              Text(
                L.t('How do you want to get back in?', 'كيف بدك ترجع لحسابك؟'),
                style: TextStyle(fontSize: 13.sp, color: Hp.muted),
              ),
              SizedBox(height: 2.h),
              _forgotOption(
                ctx,
                value: 'phone',
                icon: PhosphorIconsDuotone.deviceMobile,
                title: L.t('Code to my phone (SMS)', 'رمز على رقم تلفوني (SMS)'),
                subtitle: L.t(
                  'Enter the code, then choose a new password here.',
                  'بتكتب الرمز وبتختار كلمة مرور جديدة هون.',
                ),
              ),
              SizedBox(height: 1.2.h),
              _forgotOption(
                ctx,
                value: 'email',
                icon: PhosphorIconsDuotone.envelopeSimple,
                title: L.t('Link to my email', 'رابط على إيميلي'),
                subtitle: L.t(
                  'Open the link in the email and choose a new password.',
                  'بتفتح الرابط اللي بيوصلك وبتختار كلمة مرور جديدة.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'email') {
      final email = _emailController.text.trim();
      context.go(
        email.isEmpty
            ? '/forgot_email'
            : '/forgot_email?email=${Uri.encodeComponent(email)}',
      );
      return;
    }
    // go (not push) so '/forgot_phone' becomes the canonical location. With
    // push, '/login' stays underneath and the router's refresh (fired when the
    // OTP step signs in via signInWithCredential) re-evaluates against '/login'
    // and yanks the user into the account BEFORE the new-password step shows.
    context.go('/forgot_phone');
  }

  Widget _forgotOption(
    BuildContext ctx, {
    required String value,
    required DuoIcon icon,
    required String title,
    required String subtitle,
  }) {
    return Material(
      color: Hp.fill,
      borderRadius: BorderRadius.circular(3.5.w),
      child: InkWell(
        borderRadius: BorderRadius.circular(3.5.w),
        onTap: () => Navigator.pop(ctx, value),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
          child: Row(
            children: [
              AppGlyph(icon, color: Hp.orange, size: 22),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.ink,
                      ),
                    ),
                    SizedBox(height: 0.3.h),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
              const AppGlyph(
                PhosphorIconsDuotone.caretRight,
                matchTextDirection: true,
                color: Hp.faint,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _submit(BuildContext context) {
    FocusScope.of(context).unfocus();
    final emailMissing = _emailController.text.trim().isEmpty;
    final passwordMissing = _passwordController.text.isEmpty;
    if (emailMissing || passwordMissing) {
      _rebuild(() {
        _emailMissing = emailMissing;
        _passwordMissing = passwordMissing;
      });
      _showFormError('auth_fill_fields'.tr(context));
      return;
    }
    _rebuild(() => _formError = null);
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
          _passwordController.text,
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
              fontSize: _LoginScreenState._tLabel.sp,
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
                    fontSize: _LoginScreenState._tField.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.ink,
                  ),
                  cursorColor: Hp.orange,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: Hp.faint,
                      fontSize: _LoginScreenState._tField.sp,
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
}
