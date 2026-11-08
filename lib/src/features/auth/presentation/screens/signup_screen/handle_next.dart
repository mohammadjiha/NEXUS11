part of '../signup_screen.dart';

extension _SignupScreenStateHandleNext on _SignupScreenState {
  void _handleNext(SignupState state, BuildContext context) {
    if (state.currentStep == 1) {
      if (!_formKey1.currentState!.validate() || !_termsAccepted) {
        if (!_termsAccepted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('auth_accept_terms'.tr(context))),
          );
        }
        return;
      }
      ref
          .read(signupControllerProvider.notifier)
          .createAccount(
            email: _emailController.text.trim(),
            password: _passwordController.text.trim(),
            firstName: _firstNameController.text.trim(),
            lastName: _lastNameController.text.trim(),
            phone: '+${_phoneController.text.trim()}',
          );
    } else if (state.currentStep == 2) {
      ref.read(signupControllerProvider.notifier).saveRole();
    } else if (state.currentStep == 3) {
      ref.read(signupControllerProvider.notifier).verifyEmail();
    } else if (state.currentStep == 4) {
      ref.read(signupControllerProvider.notifier).saveGym();
    } else if (state.currentStep < 5) {
      ref.read(signupControllerProvider.notifier).nextStep();
    }
  }

  void _handlePrev(SignupState state) {
    if (state.currentStep > 1) {
      ref.read(signupControllerProvider.notifier).prevStep();
    } else {
      _leaveWizard();
    }
  }

  /// Leaves the wizard without leaving a half-made account signed in.
  ///
  /// Step 1 creates the Firebase account and signs it in, long before the
  /// email is verified or a gym is chosen. Walking back to step 1 and out used
  /// to pop with that account still signed in, and the router — seeing a
  /// signed-in user on /login — sent it to the home screen of an account that
  /// never finished signing up. Signing out first means leaving the wizard
  /// always lands on the login screen, signed out, with no home screen shown
  /// on the way. Finishing the wizard is the only way in.
  Future<void> _leaveWizard() async {
    if (_leaving) return;
    _leaving = true;
    if (ref.read(authRepositoryProvider).currentUser != null) {
      try {
        await ref.read(authRepositoryProvider).endSession();
      } catch (caught) {
        logIgnoredError(caught, 'auth.handle_next');
        // Still signed in: stay on the wizard rather than leave a half-made
        // account behind on a screen that would send it home.
        _leaving = false;
        return;
      }
    }
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  Widget _buildStepIndicator(int currentStep) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(4, (index) {
        final isActive = index == (currentStep - 1);
        final isDone = index < (currentStep - 1);
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: EdgeInsets.symmetric(horizontal: 1.w),
          height: 0.8.h,
          width: isActive ? 6.w : 2.w,
          decoration: BoxDecoration(
            color: isActive
                ? Hp.ink
                : (isDone ? Hp.good : Hp.line),
            borderRadius: BorderRadius.circular(1.w),
          ),
        );
      }),
    );
  }

  Widget _buildInputField({
    required String label,
    required String hint,
    required TextEditingController controller,
    bool isPassword = false,
    bool isFocusedBlue = false,
    bool isOk = false,
    bool showBlueDot = true,
    DuoIcon? prefixIcon,
    Color? prefixIconColor,
    String? prefixText,
    bool obscureText = false,
    VoidCallback? onToggleVisibility,
    Widget? suffixWidget,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (showBlueDot) ...[
              Container(
                width: 2.5.w,
                height: 2.5.w,
                decoration: const BoxDecoration(
                  color: Color(0xFFFA4D5E),
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: 1.5.w),
            ] else ...[
              SizedBox(width: 1.5.w),
            ],
            Text(
              label.toUpperCase(),
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
                color: Hp.inkSoft,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
        SizedBox(height: 1.h),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4.w),
            border: Border.all(
              color: isOk
                  ? Hp.good
                  : (isFocusedBlue
                        ? const Color(0xFFFA4D5E)
                        : Hp.line),
              width: isOk || isFocusedBlue ? 1.5 : 1,
            ),
          ),
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.2.h),
          child: Row(
            children: [
              if (prefixIcon != null) ...[
                AppGlyph(
                  prefixIcon,
                  color: prefixIconColor ?? Hp.muted,
                  size: 18.sp,
                ),
                SizedBox(width: 3.w),
              ],
              Expanded(
                child: TextFormField(
                  controller: controller,
                  obscureText: obscureText,
                  style: TextStyle(
                    fontSize: 17.sp,
                    fontWeight: FontWeight.w500,
                    color: Hp.ink,
                  ),
                  cursorColor: Hp.ink,
                  keyboardType: prefixText == '+' ? TextInputType.phone : null,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: Hp.faint,
                      fontSize: 17.sp,
                    ),
                    prefixText: prefixText,
                    prefixStyle: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w500,
                      color: Hp.ink,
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
                    contentPadding: EdgeInsets.symmetric(vertical: 1.5.h),
                  ),
                  validator: (val) {
                    if (val == null || val.isEmpty) return 'auth_required'.tr(context);
                    if (label.toLowerCase().contains('email') &&
                        !val.contains('@')) {
                      return 'auth_required'.tr(context);
                    }
                    if (isPassword && val.length < 8) return 'auth_required'.tr(context);
                    return null;
                  },
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?suffixWidget,
                  if (suffixWidget == null && isOk && !isPassword)
                    AppGlyph(PhosphorIconsDuotone.check, color: Hp.good, size: 18.sp),
                  if (isPassword && onToggleVisibility != null) ...[
                    if (suffixWidget != null) SizedBox(width: 3.w),
                    GestureDetector(
                      onTap: onToggleVisibility,
                      child: AppGlyph(
                        obscureText
                            ? PhosphorIconsDuotone.eyeSlash
                            : PhosphorIconsDuotone.eye,
                        color: Hp.faint,
                        size: 20.sp,
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStepHeader({
    required String step,
    required String title,
    required String subtitle,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: 2.h),
        Text(
          step,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFFA4D5E),
            letterSpacing: 0.5,
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          title,
          style: TextStyle(
            fontSize: 26.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
            letterSpacing: -0.5,
            height: 1.2,
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 15.sp,
            color: Hp.muted,
            height: 1.5,
          ),
        ),
        SizedBox(height: 4.h),
      ],
    );
  }

  int _resendSecondsLeft(SignupState state) {
    final availableAt = state.resendAvailableAt;
    if (availableAt == null || !_now.isBefore(availableAt)) return 0;
    return availableAt.difference(_now).inSeconds + 1;
  }

  Future<void> _openEmailInbox(String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    final inboxUrl = normalizedEmail.endsWith('@gmail.com')
        ? Uri.parse('https://mail.google.com/mail/u/0/#inbox')
        : Uri(scheme: 'mailto', path: normalizedEmail);

    final opened = await launchUrl(
      inboxUrl,
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('auth_no_email_app'.tr(context))),
      );
    }
  }

  Widget _buildLoadingDumbbell() {
    return SpinningDumbbell(size: 18.sp, boxSize: 6.w);
  }

  Widget _buildRoleCard({
    required String id,
    required String title,
    required String subtitle,
    required DuoIcon icon,
    required Color iconColor,
    required Color iconBg,
    required String selectedRole,
  }) {
    final isSelected = selectedRole == id;
    return GestureDetector(
      onTap: () => ref.read(signupControllerProvider.notifier).setRole(id),
      child: Container(
        margin: EdgeInsets.only(bottom: 2.h),
        padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.5.h),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF0F7FF) : Colors.white,
          borderRadius: BorderRadius.circular(4.w),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFFA4D5E)
                : Hp.line,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 14.w,
              height: 14.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: AppGlyph(icon, color: iconColor, size: 24.sp),
            ),
            SizedBox(width: 4.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.5.h),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 13.sp, color: Hp.muted),
                  ),
                ],
              ),
            ),
            Container(
              width: 7.w,
              height: 7.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? const Color(0xFFFA4D5E) : Hp.faint,
                  width: 1.5,
                ),
                color: isSelected ? const Color(0xFFFA4D5E) : Colors.transparent,
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 2.5.w,
                        height: 2.5.w,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1(bool isObscured, BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.only(start: 6.w, end: 6.w, bottom: 15.h),
      child: Form(
        key: _formKey1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStepHeader(
              step: 'auth_step_1'.tr(context),
              title: 'auth_create_account'.tr(context),
              subtitle: 'auth_create_account_desc'.tr(context),
            ),

            Row(
              children: [
                Expanded(
                  child: _buildInputField(
                    label: 'auth_first_name'.tr(context),
                    hint: 'auth_first_name_hint'.tr(context),
                    controller: _firstNameController,
                    isOk: _isFirstNameOk,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: _buildInputField(
                    label: 'auth_last_name'.tr(context),
                    hint: 'auth_last_name_hint'.tr(context),
                    controller: _lastNameController,
                    isOk: _isLastNameOk,
                  ),
                ),
              ],
            ),
            SizedBox(height: 2.h),
            _buildInputField(
              label: 'auth_email'.tr(context),
              hint: 'auth_email_hint'.tr(context),
              controller: _emailController,
              isFocusedBlue: _isEmailOk,
              prefixIcon: PhosphorIconsDuotone.envelope,
              prefixIconColor: _isEmailOk
                  ? const Color(0xFFFA4D5E)
                  : Hp.muted,
            ),
            SizedBox(height: 2.h),
            _buildInputField(
              label: 'auth_phone'.tr(context),
              hint: '962 79 123 4567',
              controller: _phoneController,
              isFocusedBlue: _isPhoneOk,
              prefixIcon: PhosphorIconsDuotone.deviceMobile,
              prefixIconColor: _isPhoneOk
                  ? const Color(0xFFFA4D5E)
                  : Hp.muted,
              prefixText: '+',
              suffixWidget: Text(
                _countrySuffix,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFFFA4D5E),
                ),
              ),
            ),
            SizedBox(height: 2.h),
            _buildInputField(
              label: 'auth_password'.tr(context),
              hint: '••••••••••',
              controller: _passwordController,
              isPassword: true,
              isOk: _isPasswordOk,
              obscureText: isObscured,
              onToggleVisibility: () =>
                  ref.read(signupPasswordVisibilityProvider.notifier).toggle(),
              prefixIcon: PhosphorIconsDuotone.lock,
              prefixIconColor: _isPasswordOk
                  ? Hp.good
                  : Hp.muted,
            ),

            // Password Strength Indicator
            if (_passwordController.text.isNotEmpty) ...[
              SizedBox(height: 1.h),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 0.5.h,
                      decoration: BoxDecoration(
                        color: Hp.good,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  SizedBox(width: 1.w),
                  Expanded(
                    child: Container(
                      height: 0.5.h,
                      decoration: BoxDecoration(
                        color: _passwordController.text.length >= 4
                            ? Hp.good
                            : Hp.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  SizedBox(width: 1.w),
                  Expanded(
                    child: Container(
                      height: 0.5.h,
                      decoration: BoxDecoration(
                        color: _passwordController.text.length >= 6
                            ? Hp.good
                            : Hp.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  SizedBox(width: 1.w),
                  Expanded(
                    child: Container(
                      height: 0.5.h,
                      decoration: BoxDecoration(
                        color: _passwordController.text.length >= 8
                            ? Hp.good
                            : Hp.line,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 0.8.h),
              Text(
                _passwordController.text.length >= 8
                    ? 'auth_strong_password'.tr(context)
                    : 'auth_weak_password'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: _passwordController.text.length >= 8
                      ? Hp.good
                      : Hp.danger,
                ),
              ),
            ],

            SizedBox(height: 2.h),
            _buildInputField(
              label: 'auth_confirm_password'.tr(context),
              hint: '••••••••••',
              controller: _confirmPasswordController,
              isPassword: true,
              isOk: _isConfirmPasswordOk,
              obscureText: isObscured,
              onToggleVisibility: () =>
                  ref.read(signupPasswordVisibilityProvider.notifier).toggle(),
              prefixIcon: PhosphorIconsDuotone.lock,
              prefixIconColor: _isConfirmPasswordOk
                  ? Hp.good
                  : Hp.muted,
              suffixWidget: _isConfirmPasswordOk
                  ? Text(
                      'auth_match'.tr(context),
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.good,
                      ),
                    )
                  : null,
            ),
            SizedBox(height: 3.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => _rebuild(() => _termsAccepted = !_termsAccepted),
                  child: Container(
                    width: 6.w,
                    height: 6.w,
                    margin: EdgeInsetsDirectional.only(top: 0.5.h, end: 3.w),
                    decoration: BoxDecoration(
                      color: _termsAccepted ? Hp.ink : Colors.white,
                      border: Border.all(
                        color: _termsAccepted
                            ? Hp.ink
                            : Hp.faint,
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(1.5.w),
                    ),
                    child: _termsAccepted
                        ? AppGlyph(PhosphorIconsDuotone.check, color: Colors.white, size: 14.sp)
                        : null,
                  ),
                ),
                Expanded(
                  child: Text(
                    'auth_agree_terms'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
