// lib/src/features/auth/presentation/screens/change_password_screen.dart
//
// Shown automatically when a player logs in with a coach-assigned temporary
// password (UserModel.temporaryPasswordSet == true).
//
// The GoRouter redirect in app_router.dart blocks all other routes until the
// player completes this screen.
//
// Flow
// ────
// 1. Player signs in with the temporary password the coach shared.
// 2. Sign-in verification (email link or phone code) completes before
//    GoRouter sends them here.
// 3. Player sets a new password (min 8 chars).
// 4. On success:
//      a. FirebaseAuth.updatePassword() updates the credential.
//      b. Firestore users/{uid}.temporaryPasswordSet = false is cleared.
//      c. GoRouter applies remaining consent/account gates before the dashboard.

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/router/app_router.dart'
    show
        completeRequiredPasswordChange,
        homeRouteForCurrentRole,
        isLogin2FAPending;
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart';
import '../../domain/required_password_change.dart';
import '../../services/account_notice.dart';

class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();

  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _loading = false;
  final _progress = RequiredPasswordChange();
  String? _errorMessage;

  /// Set on the first tap of save: from then on unmet rules and the fields
  /// that break them turn red, instead of shouting before anything is typed.
  bool _submitted = false;

  bool get _longEnough => _newPassCtrl.text.trim().length >= 8;
  bool get _matches =>
      _confirmPassCtrl.text.isNotEmpty &&
      _confirmPassCtrl.text == _newPassCtrl.text;

  @override
  void initState() {
    super.initState();
    // Rebuild on every keystroke so the rule checklist ticks live.
    _newPassCtrl.addListener(_onChanged);
    _confirmPassCtrl.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    if (isLogin2FAPending) {
      context.go('/phone_2fa');
      return;
    }
    FocusScope.of(context).unfocus();
    // Once the new credential is saved the fields are cleared and locked;
    // a retry only finishes the profile write, so nothing to validate.
    if (!_progress.credentialSaved && (!_longEnough || !_matches)) {
      setState(() => _submitted = true);
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final user = ref.read(authRepositoryProvider).currentUser;
      if (user == null) {
        setState(() => _errorMessage = 'session_expired'.tr(context));
        return;
      }

      final repository = ref.read(userRepositoryProvider);
      await _progress.save(
        updateCredential: () => user.updatePassword(_newPassCtrl.text),
        clearTemporaryFlag: () => repository.clearTemporaryPassword(user.uid),
      );

      completeRequiredPasswordChange();
      sendAccountNotice(AccountNotice.passwordChanged);

      if (!mounted) return;
      if (isLogin2FAPending) {
        context.go('/phone_2fa');
      } else {
        context.go(homeRouteForCurrentRole());
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = _progress.credentialSaved
            ? _partialSaveMessage
            : e.code == 'requires-recent-login'
            ? 'auth_relogin_required'.tr(context)
            : e.message ?? 'auth_unknown_error'.tr(context);
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _errorMessage = _progress.credentialSaved
            ? _partialSaveMessage
            : L.t(
                'Could not save your password. Please retry.',
                'تعذّر حفظ كلمة المرور. أعد المحاولة.',
              ),
      );
    } finally {
      if (mounted) {
        if (_progress.credentialSaved) {
          _newPassCtrl.clear();
          _confirmPassCtrl.clear();
        }
        setState(() => _loading = false);
      }
    }
  }

  String get _partialSaveMessage => L.t(
    'Your new password was saved, but setup could not finish. Tap Retry to finish setup. If you sign out, use your new password.',
    'تم تغيير كلمة المرور، لكن تعذّر إكمال إعداد الحساب. اضغط إعادة المحاولة لإكمال الحفظ. إذا سجّلت خروجك، استخدم كلمة المرور الجديدة.',
  );

  @override
  Widget build(BuildContext context) {
    final newBad = _submitted && !_longEnough;
    final confirmBad = _submitted && !_matches;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // White status-bar icons over the navy header.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Hp.ground,
        resizeToAvoidBottomInset: true,
        body: SingleChildScrollView(
          padding: EdgeInsets.only(
            bottom: 3.h + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(
                onSignOut: () async {
                  await ref.read(authRepositoryProvider).endSession();
                },
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 5.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 3.h),
                    // ── The two fields, in one card ─────────────────────────
                    Container(
                      padding: EdgeInsets.all(4.5.w),
                      decoration: Hp.card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _PasswordField(
                            label: 'new_password'.tr(context),
                            hint: 'password_min_8'.tr(context),
                            controller: _newPassCtrl,
                            obscure: _obscureNew,
                            ok: _longEnough,
                            error: newBad,
                            enabled: !_loading && !_progress.credentialSaved,
                            onToggle: () =>
                                setState(() => _obscureNew = !_obscureNew),
                          ),
                          SizedBox(height: 2.h),
                          _PasswordField(
                            label: 'confirm_password'.tr(context),
                            hint: 'confirm_password'.tr(context),
                            controller: _confirmPassCtrl,
                            obscure: _obscureConfirm,
                            ok: _matches && _longEnough,
                            error: confirmBad,
                            enabled: !_loading && !_progress.credentialSaved,
                            onToggle: () => setState(
                              () => _obscureConfirm = !_obscureConfirm,
                            ),
                          ),
                          if (!_progress.credentialSaved) ...[
                            SizedBox(height: 2.2.h),
                            // ── Live rules ────────────────────────────────────
                            _Rule(
                              text: 'password_min_8'.tr(context),
                              met: _longEnough,
                              failed: newBad,
                            ),
                            SizedBox(height: 1.h),
                            _Rule(
                              text: 'passwords_match'.tr(context),
                              met: _matches,
                              failed: confirmBad,
                            ),
                          ],
                        ],
                      ),
                    ),

                    // ── Error from Firebase ─────────────────────────────────
                    if (_errorMessage != null) ...[
                      SizedBox(height: 2.h),
                      Container(
                        padding: EdgeInsets.all(3.5.w),
                        decoration: BoxDecoration(
                          color: Hp.dangerBg,
                          borderRadius: BorderRadius.circular(3.5.w),
                        ),
                        child: Row(
                          children: [
                            AppGlyph(
                              PhosphorIconsDuotone.warningCircle,
                              color: Hp.danger,
                              size: 16.sp,
                            ),
                            SizedBox(width: 2.5.w),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  color: Hp.danger,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    SizedBox(height: 3.5.h),

                    // ── Save ────────────────────────────────────────────────
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4.w),
                        boxShadow: _loading ? null : Hp.orangeShadow,
                      ),
                      child: SizedBox(
                        height: 7.h,
                        child: ElevatedButton(
                          onPressed: _loading ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Hp.orange,
                            foregroundColor: Hp.onOrange,
                            disabledBackgroundColor: Hp.orange.withValues(
                              alpha: 0.6,
                            ),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(4.w),
                            ),
                          ),
                          child: _loading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2.4,
                                  ),
                                )
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    AppGlyph(
                                      PhosphorIconsDuotone.shieldCheck,
                                      size: 19.sp,
                                      color: Hp.onOrange,
                                    ),
                                    SizedBox(width: 2.w),
                                    Text(
                                      _progress.credentialSaved
                                          ? L.t(
                                              'Retry completing setup',
                                              'إعادة محاولة إكمال الحفظ',
                                            )
                                          : 'save_password'.tr(context),
                                      style: TextStyle(
                                        fontSize: 17.sp,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Navy header: sign-out on the trailing edge (no back — this screen is
/// mandatory), the app logo with a lock badge, the title and why it is
/// asked.
class _Header extends StatelessWidget {
  const _Header({required this.onSignOut});

  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(
        5.w,
        MediaQuery.paddingOf(context).top + 1.h,
        5.w,
        3.5.h,
      ),
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(8.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: onSignOut,
              style: TextButton.styleFrom(
                foregroundColor: Hp.onHeroMuted,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                padding: EdgeInsets.symmetric(horizontal: 3.5.w),
                minimumSize: const Size(44, 40),
                shape: const StadiumBorder(),
              ),
              icon: AppGlyph(
                PhosphorIconsDuotone.signOut,
                size: 16.sp,
                color: Hp.onHeroMuted,
                matchTextDirection: true,
              ),
              label: Text(
                'logout'.tr(context),
                style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          // The app's own mark (the white variant used on navy), with a
          // lock badge saying what this step is about.
          SizedBox(
            width: 26.w,
            height: 26.w,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Image.asset(
                  'assets/images/nexus_logo_circle_white.png',
                  width: 26.w,
                  height: 26.w,
                  errorBuilder: (c, e, s) => AppGlyph(
                    PhosphorIconsDuotone.barbell,
                    size: 14.w,
                    color: Colors.white,
                  ),
                ),
                PositionedDirectional(
                  end: -1.w,
                  bottom: -1.w,
                  child: Container(
                    width: 11.w,
                    height: 11.w,
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      shape: BoxShape.circle,
                      border: Border.all(color: Hp.hero, width: 3),
                    ),
                    child: Center(
                      child: AppGlyph(
                        PhosphorIconsDuotone.lockKey,
                        size: 5.5.w,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 2.2.h),
          Text(
            'change_password'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 25.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.3,
            ),
          ),
          SizedBox(height: 1.h),
          Text(
            'temp_password_notice'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5.sp,
              fontWeight: FontWeight.w500,
              color: Hp.onHeroMuted,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// A password field in the login screen's style: filled, rounded, lights up
/// indigo once valid and red once a save attempt finds it wrong.
class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.label,
    required this.hint,
    required this.controller,
    required this.obscure,
    required this.ok,
    required this.error,
    required this.enabled,
    required this.onToggle,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final bool obscure;
  final bool ok;
  final bool error;
  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final accent = error ? Hp.danger : (ok ? Hp.orange : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.only(start: 1.w),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w700,
              color: Hp.ink,
            ),
          ),
        ),
        SizedBox(height: 0.9.h),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            color: accent != null ? Hp.surface : Hp.fill,
            borderRadius: BorderRadius.circular(3.5.w),
            border: Border.all(
              color: accent ?? Hp.line,
              width: accent != null ? 1.5 : 1,
            ),
          ),
          padding: EdgeInsetsDirectional.only(start: 4.w, end: 1.w),
          child: Row(
            children: [
              AppGlyph(
                PhosphorIconsDuotone.lock,
                color: accent ?? Hp.muted,
                size: 18,
              ),
              SizedBox(width: 2.5.w),
              Expanded(
                child: TextField(
                  controller: controller,
                  enabled: enabled,
                  obscureText: obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  // A password is Latin text: typed left to right, but kept
                  // against the label's edge in the Arabic layout.
                  textDirection: TextDirection.ltr,
                  textAlign: isAr ? TextAlign.right : TextAlign.left,
                  style: TextStyle(
                    fontSize: 15.5.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.ink,
                  ),
                  cursorColor: Hp.orange,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: Hp.faint,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w500,
                    ),
                    // The container above draws the field; switch off the
                    // theme's own fill and outline so they don't nest.
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 1.6.h),
                  ),
                ),
              ),
              IconButton(
                onPressed: onToggle,
                tooltip: obscure
                    ? 'auth_show_password'.tr(context)
                    : 'auth_hide_password'.tr(context),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
                icon: AppGlyph(
                  obscure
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
}

/// One line of the checklist under the fields: grey circle while unmet,
/// green tick once met, red after a save attempt that it blocked.
class _Rule extends StatelessWidget {
  const _Rule({required this.text, required this.met, required this.failed});

  final String text;
  final bool met;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final color = met ? Hp.goodText : (failed ? Hp.danger : Hp.muted);
    return Row(
      children: [
        AppGlyph(
          met
              ? PhosphorIconsDuotone.checkCircle
              : (failed
                    ? PhosphorIconsDuotone.warningCircle
                    : PhosphorIconsDuotone.circle),
          size: 17.sp,
          color: color,
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}
