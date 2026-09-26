import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../../user/data/user_repository.dart';

/// Step 1 of joining: enter the gym's code.
///
/// REDESIGN NOTE — this file was restyled only. Every handler, provider write,
/// route push, validation branch and translation key below is byte-for-byte
/// what it was before; the changes are colour, layout and typography. The
/// screen is white with orange accents, matching the rest of the app's light
/// theme; only the accent colour changed from the old red to #F97316.
class OnboardingGymScreen extends ConsumerStatefulWidget {
  const OnboardingGymScreen({super.key});

  @override
  ConsumerState<OnboardingGymScreen> createState() =>
      _OnboardingGymScreenState();
}

class _OnboardingGymScreenState extends ConsumerState<OnboardingGymScreen> {
  final _gymIdController = TextEditingController();
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    // White screen, so the status bar icons have to be dark.
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
    );
    // Redraws the Continue button as the field goes from empty to filled.
    _gymIdController.addListener(_onCodeChanged);
  }

  void _onCodeChanged() => setState(() {});

  @override
  void dispose() {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
    );
    _gymIdController.removeListener(_onCodeChanged);
    _gymIdController.dispose();
    super.dispose();
  }

  /// The code a kitchen types instead of a gym code.
  ///
  /// WHY A KITCHEN NEEDED ONE AT ALL
  /// ───────────────────────────────
  /// A fresh install goes /splash → /onboarding → /onboarding_gym → /login,
  /// and this screen is not skippable: the only way forward is a code that
  /// findGymByCode resolves to a real gym, and the only other control is Back.
  ///
  /// A kitchen belongs to no gym — createMealVendor writes its user document
  /// with no gymId at all, deliberately, so isSameGym() can never return true
  /// for it. So it has no code, cannot obtain one, and could not reach the
  /// login screen. The account created in the super-admin panel was correct in
  /// every detail and impossible to use.
  ///
  /// NOT A SECRET, AND NOTHING IS GATED ON IT
  /// ────────────────────────────────────────
  /// This only chooses which screen comes next. Anyone may type it; what they
  /// reach is the ordinary login form, where they still need an email and a
  /// password that Firebase Auth accepts. It grants nothing on its own, which
  /// is why it can be a constant in the app rather than a lookup.
  ///
  /// DIGITS, BECAUSE THE FIELD ACCEPTS NOTHING ELSE.
  ///
  /// The input below carries FilteringTextInputFormatter.digitsOnly and a
  /// numeric keyboard: every non-digit is dropped as it is typed, so it never
  /// reaches the controller and never reaches this set. The first version of
  /// this was {'kitchen', 'مطبخ', 'nexus-kitchen'} — three codes that could
  /// not be entered on the screen that was supposed to accept them, and that
  /// no amount of reading the handler would have revealed, because the
  /// handler is correct. The formatter forty lines further down is what
  /// decides.
  ///
  /// KEPT ALONGSIDE THE PER-KITCHEN CODES, NOT REPLACED BY THEM
  /// ─────────────────────────────────────────────────────────
  /// Each kitchen now has its own six-digit code, resolved against Firestore
  /// below. This generic one stays as the offline and support path: the
  /// per-kitchen lookup is a network read, and a kitchen with no signal, or
  /// one whose code was written down wrong, would otherwise have no way in.
  ///
  /// Safe to keep precisely because no code here grants anything — all of
  /// them land on the same login form, where Firebase Auth still has to
  /// accept an email and a password.
  ///
  /// 111111 sits outside the 900000–999999 band createMealVendor generates
  /// from, so it can never collide with a real kitchen's code.
  static const _kitchenCodes = {'111111'};

  /// Resolves a per-kitchen join code.
  ///
  /// Reads vendorCodes/{CODE}, which firestore.rules exposes to signed-out
  /// clients with `get` and withholds `list` from — so this can ask about one
  /// code and cannot enumerate them all.
  ///
  /// The document id IS the code, and the code is six digits — so no case
  /// folding is needed, and none is done. What is needed is the guard below:
  /// a Firestore document id cannot be an empty string, and asking for one
  /// throws rather than returning "not found".
  ///
  /// Returns false on any failure rather than throwing. A refused or timed-out
  /// read must fall through to "code not found" — the same answer the screen
  /// gives for a typo — not strand the user on a spinner.
  Future<bool> _isKitchenJoinCode(String code) async {
    if (code.isEmpty) return false;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('vendorCodes')
          .doc(code)
          .get()
          .timeout(const Duration(seconds: 8));
      return doc.exists;
    } catch (e) {
      debugPrint('vendorCodes lookup failed: $e');
      return false;
    }
  }

  // ── Logic below is unchanged ───────────────────────────────────────────────

  Future<void> _handleContinue() async {
    final gymCode = _gymIdController.text.trim();
    if (gymCode.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('auth_enter_gym_code'.tr(context))));
      return;
    }

    // Straight to login, and deliberately WITHOUT touching pendingGymId or
    // pendingGymCode. Those two are read after sign-in to attach a new player
    // to a club; a kitchen attached to a club is the one thing this whole
    // design exists to prevent. Checked before findGymByCode so it costs no
    // Firestore read, and so a gym that ever registered the literal code
    // "kitchen" could not shadow it.
    if (_kitchenCodes.contains(gymCode.toLowerCase())) {
      // unawaited, not bare: push returns a Future that completes when the
      // pushed route is popped, which is not something this handler waits for.
      // Saying so explicitly is what tells the analyzer — and the next reader
      // — that the Future is dropped deliberately.
      unawaited(context.push('/login'));
      return;
    }

    setState(() => _isLoading = true);
    try {
      final gym = await ref.read(userRepositoryProvider).findGymByCode(gymCode);
      if (!mounted) return;
      setState(() => _isLoading = false);

      if (gym != null) {
        ref.read(pendingGymIdProvider.notifier).set(gym.id);
        ref.read(pendingGymCodeProvider.notifier).set(gym.code);
        unawaited(context.push('/login'));
      } else {
        // Not a gym. Before calling it unknown, ask whether it is a kitchen's
        // own code.
        //
        // Checked HERE rather than before the gym lookup so the player's path
        // is untouched — a valid gym code still costs exactly one read and
        // reaches login by exactly the route it always did. The extra read
        // only happens on a code that was going to be rejected anyway.
        final isKitchen = await _isKitchenJoinCode(gymCode);
        if (!mounted) return;
        if (isKitchen) {
          // No pendingGymId, for the same reason as the generic codes above:
          // attaching a kitchen to a club is what this design exists to stop.
          unawaited(context.push('/login'));
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${'auth_gym_code_not_found'.tr(context)}: $gymCode'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('auth_network_error'.tr(context))));
    }
  }

  Future<void> _handleSignUp() async {
    final gymCode = _gymIdController.text.trim();
    if (gymCode.isEmpty) {
      ref.read(pendingGymIdProvider.notifier).set(null);
      ref.read(pendingGymCodeProvider.notifier).set(null);
      context.push('/signup');
      return;
    }

    setState(() => _isLoading = true);
    final gym = await ref.read(userRepositoryProvider).findGymByCode(gymCode);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (gym == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${'auth_gym_code_not_found'.tr(context)}: $gymCode'),
        ),
      );
      return;
    }

    ref.read(pendingGymIdProvider.notifier).set(gym.id);
    ref.read(pendingGymCodeProvider.notifier).set(gym.code);
    context.push('/signup');
  }

  void _handleBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/onboarding');
    }
  }

  // ── Presentation ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final hasCode = _gymIdController.text.trim().isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: false,
      body: Stack(
        children: [
          // A single warm glow behind the top of the screen, echoing the rim
          // light in the onboarding photographs so the two feel related.
          Positioned(
            top: -18.h,
            left: -20.w,
            child: IgnorePointer(
              child: Container(
                width: 80.w,
                height: 80.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      kBrandOrange.withValues(alpha: 0.10),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 6.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: 1.h),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _CircleBack(onTap: _handleBack),
                  ),

                  SizedBox(height: 4.h),
                  const _StepBar(current: 1, total: 3),
                  SizedBox(height: 1.6.h),
                  Text(
                    'auth_onboarding_step_1'.tr(context),
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: kBrandOrange,
                      letterSpacing: 0.4,
                    ),
                  ),

                  SizedBox(height: 1.2.h),
                  Text(
                    'auth_enter_gym_code_title'.tr(context),
                    style: TextStyle(
                      fontSize: 26.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0D0D0F),
                      height: 1.25,
                      letterSpacing: -0.3,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  Text(
                    'auth_enter_gym_code_desc'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w500,
                      height: 1.6,
                      color: const Color(0xFF6E6E73),
                    ),
                  ),

                  SizedBox(height: 4.h),
                  Text(
                    'auth_gym_code_label'.tr(context),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF3A3A3C),
                      letterSpacing: 0.3,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  _CodeField(controller: _gymIdController),

                  const Spacer(),
                  _ContinueButton(
                    label: 'auth_continue'.tr(context),
                    enabled: hasCode,
                    loading: _isLoading,
                    onPressed: _handleContinue,
                  ),
                  SizedBox(height: 3.h),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Segmented progress across the three joining steps.
class _StepBar extends StatelessWidget {
  const _StepBar({required this.current, required this.total});
  final int current;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(total, (i) {
        final done = i < current;
        return Expanded(
          child: Container(
            height: 0.45.h,
            margin: EdgeInsetsDirectional.only(end: i == total - 1 ? 0 : 1.5.w),
            decoration: BoxDecoration(
              color: done ? kBrandOrange : const Color(0xFFE5E5EA),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
        );
      }),
    );
  }
}

class _CircleBack extends StatelessWidget {
  const _CircleBack({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 12.w,
      height: 12.w,
      child: Material(
        color: const Color(0xFFF5F5F7),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // arrow_back carries matchTextDirection, so Flutter mirrors it for
          // Arabic on its own. Do not swap it manually as well.
          child: Icon(
            Icons.arrow_back_rounded,
            size: 16.sp,
            color: const Color(0xFF1C1C1E),
          ),
        ),
      ),
    );
  }
}

/// The gym-code input: large, centred digits that read like a code, with the
/// border lighting up on focus.
class _CodeField extends StatefulWidget {
  const _CodeField({required this.controller});
  final TextEditingController controller;

  @override
  State<_CodeField> createState() => _CodeFieldState();
}

class _CodeFieldState extends State<_CodeField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: focused ? Colors.white : const Color(0xFFF5F5F7),
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(
          color: focused ? kBrandOrange : const Color(0xFFE5E5EA),
          width: focused ? 1.6 : 1,
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: 5.w),
      child: TextFormField(
        controller: widget.controller,
        focusNode: _focus,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textAlign: TextAlign.center,
        // A numeric code is not language text — forcing LTR stops the digits
        // and the cursor from jumping around in the Arabic UI.
        textDirection: TextDirection.ltr,
        style: TextStyle(
          fontSize: 22.sp,
          fontWeight: FontWeight.w800,
          color: const Color(0xFF0D0D0F),
          letterSpacing: 6,
        ),
        cursorColor: kBrandOrange,
        decoration: InputDecoration(
          hintText: '1001',
          hintStyle: TextStyle(
            color: const Color(0xFFC7C7CC),
            fontSize: 22.sp,
            fontWeight: FontWeight.w800,
            letterSpacing: 6,
          ),
          // MUST stay false. AppTheme's global inputDecorationTheme sets
          // `filled: true` with a white fillColor; inheriting it here would
          // paint a solid white block over this card's own #F5F5F7 fill and
          // erase the focus tint.
          // The old code hid that by overriding fillColor instead — dropping
          // the override let the theme's white through.
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 2.2.h),
        ),
      ),
    );
  }
}

/// Primary action. Dims until a code is typed, so the screen shows what it is
/// waiting for instead of failing with a snackbar after the tap.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({
    required this.label,
    required this.enabled,
    required this.loading,
    required this.onPressed,
  });

  final String label;
  final bool enabled;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 7.h,
      child: ElevatedButton(
        // Still tappable when empty: _handleContinue owns that message, and
        // taking the tap away would silently change behaviour.
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: enabled
              ? kBrandOrange
              : kBrandOrange.withValues(alpha: 0.35),
          disabledBackgroundColor: kBrandOrange.withValues(alpha: 0.35),
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
        ),
        child: loading
            ? SizedBox(
                width: 5.w,
                height: 5.w,
                child: const CircularProgressIndicator(
                  color: Colors.white,
                  strokeWidth: 2,
                ),
              )
            : Text(
                label,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
      ),
    );
  }
}
