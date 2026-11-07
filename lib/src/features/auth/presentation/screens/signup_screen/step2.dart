part of '../signup_screen.dart';

extension _SignupScreenStateStep2 on _SignupScreenState {
  Widget _buildStep2(String selectedRole, BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.only(start: 6.w, end: 6.w, bottom: 15.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            step: 'auth_step_2'.tr(context),
            title: 'auth_choose_role'.tr(context),
            subtitle: 'auth_choose_role_desc'.tr(context),
          ),
          _buildRoleCard(
            id: 'player',
            title: 'auth_role_player'.tr(context),
            subtitle: 'auth_role_player_desc'.tr(context),
            icon: PhosphorIconsDuotone.user,
            iconColor: const Color(0xFFFA4D5E),
            iconBg: const Color(0xFFE8F5FF),
            selectedRole: selectedRole,
          ),
          _buildRoleCard(
            id: 'coach',
            title: 'auth_role_coach'.tr(context),
            subtitle: 'auth_role_coach_desc'.tr(context),
            icon: PhosphorIconsDuotone.soccerBall,
            iconColor: Hp.danger,
            iconBg: const Color(0xFFFFF0F0),
            selectedRole: selectedRole,
          ),
          _buildRoleCard(
            id: 'owner',
            title: 'auth_role_owner'.tr(context),
            subtitle: 'auth_role_owner_desc'.tr(context),
            icon: PhosphorIconsDuotone.buildings,
            iconColor: Hp.good,
            iconBg: const Color(0xFFF0FFF4),
            selectedRole: selectedRole,
          ),
          _buildRoleCard(
            id: 'independent',
            title: 'auth_role_independent'.tr(context),
            subtitle: 'auth_role_independent_desc'.tr(context),
            icon: PhosphorIconsDuotone.sparkle,
            iconColor: const Color(0xFF7B5CF0),
            iconBg: const Color(0xFFF0EEFF),
            selectedRole: selectedRole,
          ),
        ],
      ),
    );
  }

  Widget _buildStep3(SignupState state, BuildContext context) {
    final email = state.email ?? _emailController.text.trim();
    final resendSecondsLeft = _resendSecondsLeft(state);
    final canResend = resendSecondsLeft == 0 && !state.isLoading;
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.only(start: 6.w, end: 6.w, bottom: 15.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            step: 'auth_step_3'.tr(context),
            title: 'auth_verify_email'.tr(context),
            subtitle:
                '${'auth_verify_email_desc'.tr(context)} ${email.isEmpty ? "" : email}',
          ),
          Center(
            child: Container(
              margin: EdgeInsets.only(top: 1.h, bottom: 3.h),
              padding: EdgeInsets.all(5.w),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(5.w),
                border: Border.all(color: Hp.line),
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.envelopeOpen,
                size: 36.sp,
                color: Hp.ink,
              ),
            ),
          ),
          Center(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: state.emailVerified
                    ? null
                    : () => _openEmailInbox(email),
                borderRadius: BorderRadius.circular(4.w),
                child: Ink(
                  padding: EdgeInsets.symmetric(
                    horizontal: 5.w,
                    vertical: 1.8.h,
                  ),
                  decoration: BoxDecoration(
                    color: state.emailVerified
                        ? const Color(0xFFE8FFF0)
                        : const Color(0xFFF0F7FF),
                    borderRadius: BorderRadius.circular(4.w),
                    border: Border.all(
                      color: state.emailVerified
                          ? Hp.good
                          : const Color(0xFFFA4D5E),
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(
                        state.emailVerified
                            ? PhosphorIconsDuotone.checkCircle
                            : PhosphorIconsDuotone.link,
                        color: state.emailVerified
                            ? Hp.good
                            : const Color(0xFFFA4D5E),
                        size: 20.sp,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        state.emailVerified
                            ? 'auth_email_verified'.tr(context)
                            : 'auth_open_email_continue'.tr(context),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: state.emailVerified
                              ? const Color(0xFF1A7A30)
                              : const Color(0xFFFA4D5E),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 4.h),
          Center(
            child: RichText(
              text: TextSpan(
                text: 'auth_didnt_receive_email'.tr(context),
                style: TextStyle(fontSize: 14.sp, color: Hp.muted),
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: GestureDetector(
                      onTap: canResend
                          ? () => ref
                                .read(signupControllerProvider.notifier)
                                .resendVerificationEmail()
                          : null,
                      child: Text(
                        'auth_resend_email'.tr(context),
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: canResend
                              ? const Color(0xFFFA4D5E)
                              : Hp.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  TextSpan(
                    text: resendSecondsLeft > 0
                        ? ' · 0:${resendSecondsLeft.toString().padLeft(2, '0')}'
                        : '',
                  ),
                ],
              ),
            ),
          ),
          if (state.emailVerificationSent)
            Center(
              child: Text(
                'auth_verification_link_sent'.tr(context),
                style: TextStyle(fontSize: 12.sp, color: Hp.muted),
              ),
            ),
          SizedBox(height: 4.h),
          Container(
            padding: EdgeInsets.all(5.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(4.w),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppGlyph(PhosphorIconsDuotone.info, color: const Color(0xFFFA4D5E), size: 20.sp),
                SizedBox(width: 4.w),
                Expanded(
                  child: Text(
                    'auth_firebase_secure_link'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: Hp.muted,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep4(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.only(start: 6.w, end: 6.w, bottom: 15.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStepHeader(
            step: 'auth_step_4'.tr(context),
            title: 'auth_join_gym'.tr(context),
            subtitle: 'auth_join_gym_desc'.tr(context),
          ),
          Text(
            'auth_gym_code_label'.tr(context),
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: Hp.inkSoft,
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 1.h),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: Hp.good, width: 1.5),
            ),
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 0.8.h),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _gymIdController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(border: InputBorder.none),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w600,
                      color: Hp.ink,
                      letterSpacing: 2,
                    ),
                  ),
                ),
                Text(
                  'auth_found'.tr(context),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.good,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'auth_iron_peak'.tr(context),
            style: TextStyle(fontSize: 13.sp, color: Hp.good),
          ),
          SizedBox(height: 3.h),
          Container(
            padding: EdgeInsets.all(5.w),
            decoration: BoxDecoration(
              color: const Color(0xFFE8FFF0),
              borderRadius: BorderRadius.circular(4.w),
              border: Border.all(color: const Color(0xFFA8E6BE)),
            ),
            child: Row(
              children: [
                Container(
                  width: 14.w,
                  height: 14.w,
                  decoration: BoxDecoration(
                    color: Hp.ink,
                    borderRadius: BorderRadius.circular(4.w),
                  ),
                  child: AppGlyph(
                    PhosphorIconsDuotone.barbell,
                    color: Colors.white,
                    size: 24.sp,
                  ),
                ),
                SizedBox(width: 4.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'auth_iron_peak_title'.tr(context),
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1A7A30),
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        'auth_verified_gym'.tr(context),
                        style: TextStyle(
                          fontSize: 13.sp,
                          color: const Color(0xFF34A853),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // "Scan QR" entry point removed for now — no onTap handler and no
          // QR-scanning package in pubspec.yaml, so it did nothing when
          // tapped. Hidden rather than wired to a stub, per product
          // decision, until real QR scanning is built. (See the matching
          // removal in onboarding_gym_screen.dart.)
        ],
      ),
    );
  }

  Widget _buildStep5(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsetsDirectional.only(start: 6.w, end: 6.w, bottom: 15.h),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(height: 7.h),
          AppGlyph(PhosphorIconsDuotone.confetti, size: 40.sp, color: AppGlyphs.brand),
          SizedBox(height: 2.h),
          Container(
            width: 26.w,
            height: 26.w,
            decoration: BoxDecoration(
              color: Hp.ink,
              borderRadius: BorderRadius.circular(8.w),
            ),
            child: AppGlyph(PhosphorIconsDuotone.check, color: Colors.white, size: 40.sp),
          ),
          SizedBox(height: 3.h),
          Text(
            'auth_welcome_nexus'.tr(context),
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
              letterSpacing: -0.5,
            ),
          ),
          SizedBox(height: 1.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.w),
            child: Text(
              'auth_account_ready'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.sp,
                color: Hp.muted,
                height: 1.5,
              ),
            ),
          ),
          SizedBox(height: 5.h),
          Wrap(
            spacing: 3.w,
            runSpacing: 2.h,
            alignment: WrapAlignment.center,
            children: [
              _buildBadge('auth_account_created'.tr(context)),
              _buildBadge('auth_role_set'.tr(context)),
              _buildBadge('auth_email_verified_badge'.tr(context)),
              _buildBadge('auth_gym_connected'.tr(context), isGreen: true),
            ],
          ),
          SizedBox(height: 8.h),
          ElevatedButton(
            onPressed: () => context.go('/dashboard'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFFA4D5E),
              minimumSize: Size(double.infinity, 7.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4.w),
              ),
            ),
            child: Text(
              'auth_go_dashboard'.tr(context),
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBadge(String text, {bool isGreen = false}) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: isGreen ? const Color(0xFFE8FFF0) : Hp.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.sp,
          fontWeight: FontWeight.w600,
          color: isGreen ? const Color(0xFF1A7A30) : Hp.ink,
        ),
      ),
    );
  }
}
