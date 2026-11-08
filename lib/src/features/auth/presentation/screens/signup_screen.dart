import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/design/home_palette.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/spinning_dumbbell.dart';
import '../../../user/data/user_repository.dart';
import '../../data/auth_repository.dart';
import '../controllers/signup_controller.dart';

part 'signup_screen/handle_next.dart';
part 'signup_screen/step2.dart';

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final PageController _pageController = PageController();

  final _emailController = TextEditingController();

  final _passwordController = TextEditingController();

  final _firstNameController = TextEditingController();

  final _lastNameController = TextEditingController();

  final _phoneController = TextEditingController();

  final _confirmPasswordController = TextEditingController();

  late final TextEditingController _gymIdController;

  final _formKey1 = GlobalKey<FormState>();

  Timer? _clockTimer;

  DateTime _now = DateTime.now();

  bool _termsAccepted = false;

  bool _isEmailOk = false;

  bool _isPasswordOk = false;

  bool _isFirstNameOk = false;

  bool _isLastNameOk = false;

  bool _isPhoneOk = false;

  bool _isConfirmPasswordOk = false;

  String _countrySuffix = 'JO';

  static const Map<String, String> _countryCodes = {
    '962': 'JO',
    '1': 'US',
    '44': 'UK',
    '971': 'AE',
    '966': 'SA',
    '20': 'EG',
    '964': 'IQ',
    '965': 'KW',
    '974': 'QA',
    '973': 'BH',
    '968': 'OM',
    '963': 'SY',
    '961': 'LB',
    '970': 'PS',
    '972': 'PS',
    '212': 'MA',
    '213': 'DZ',
    '216': 'TN',
    '218': 'LY',
    '249': 'SD',
  };

  @override
  void initState() {
    super.initState();
    final pendingGymId = ref.read(pendingGymIdProvider);
    final pendingGymCode = ref.read(pendingGymCodeProvider);
    _gymIdController = TextEditingController(text: pendingGymCode ?? '');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final notifier = ref.read(signupControllerProvider.notifier);
      if (pendingGymId != null && pendingGymId.trim().isNotEmpty) {
        notifier.setGymId(pendingGymId);
      }
      notifier.setGymCode(_gymIdController.text);
    });
    _emailController.addListener(() {
      final isOk =
          _emailController.text.contains('@') &&
          _emailController.text.contains('.');
      if (_isEmailOk != isOk) setState(() => _isEmailOk = isOk);
    });
    _passwordController.addListener(() {
      final isOk = _passwordController.text.length >= 8;
      if (_isPasswordOk != isOk) setState(() => _isPasswordOk = isOk);

      final confirmOk =
          _confirmPasswordController.text == _passwordController.text &&
          _passwordController.text.isNotEmpty;
      if (_isConfirmPasswordOk != confirmOk) {
        setState(() => _isConfirmPasswordOk = confirmOk);
      }
    });
    _firstNameController.addListener(() {
      final isOk = _firstNameController.text.isNotEmpty;
      if (_isFirstNameOk != isOk) setState(() => _isFirstNameOk = isOk);
    });
    _lastNameController.addListener(() {
      final isOk = _lastNameController.text.isNotEmpty;
      if (_isLastNameOk != isOk) setState(() => _isLastNameOk = isOk);
    });
    _phoneController.addListener(() {
      final text = _phoneController.text.replaceAll(' ', '');
      final isOk = text.length >= 8;
      if (_isPhoneOk != isOk) setState(() => _isPhoneOk = isOk);

      String newSuffix = '';
      for (int i = 3; i >= 1; i--) {
        if (text.length >= i) {
          String code = text.substring(0, i);
          if (_countryCodes.containsKey(code)) {
            newSuffix = _countryCodes[code]!;
            break;
          }
        }
      }
      if (_countrySuffix != newSuffix) {
        setState(() => _countrySuffix = newSuffix);
      }
    });
    _confirmPasswordController.addListener(() {
      final isOk =
          _confirmPasswordController.text == _passwordController.text &&
          _passwordController.text.isNotEmpty;
      if (_isConfirmPasswordOk != isOk) {
        setState(() => _isConfirmPasswordOk = isOk);
      }
    });
    _gymIdController.addListener(() {
      ref
          .read(signupControllerProvider.notifier)
          .setGymCode(_gymIdController.text);
    });
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    _phoneController.dispose();
    _confirmPasswordController.dispose();
    _gymIdController.dispose();
    _pageController.dispose();
    _clockTimer?.cancel();
    super.dispose();
  }

  bool _leaving = false;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(signupControllerProvider);
    final isObscured = ref.watch(signupPasswordVisibilityProvider);

    ref.listen<SignupState>(signupControllerProvider, (prev, next) {
      if (prev?.currentStep != next.currentStep &&
          next.currentStep > 0 &&
          next.currentStep <= 5) {
        _pageController.animateToPage(
          next.currentStep - 1,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
      if (next.error != null && prev?.error != next.error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(next.error!.tr(context)), backgroundColor: Colors.red),
        );
      }
    });

    // The system back gesture/button takes the same path as the on-screen
    // arrow: one step back inside the wizard, and out of it only through
    // _leaveWizard, which signs a half-made account out first.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handlePrev(ref.read(signupControllerProvider));
      },
      child: Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsetsDirectional.only(top: 2.h, start: 4.w, end: 4.w),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  GestureDetector(
                    onTap: () => _handlePrev(state),
                    child: Container(
                      width: 9.w,
                      height: 9.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: Hp.line),
                      ),
                      child: AppGlyph(
                        PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                        size: 14.sp,
                        color: Hp.ink,
                      ),
                    ),
                  ),
                  if (state.currentStep < 5)
                    _buildStepIndicator(state.currentStep),
                  if (state.currentStep >= 5) SizedBox(width: 20.w),
                  // No "skip" on the gym step: an account always belongs to
                  // a gym (see SignupController.verifyEmail).
                  SizedBox(width: 12.w),
                ],
              ),
            ),
            SizedBox(height: 1.h),
            Expanded(
              child: Stack(
                children: [
                  PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      _buildStep1(isObscured, context),
                      _buildStep2(state.selectedRole, context),
                      _buildStep3(state, context),
                      _buildStep4(context),
                      _buildStep5(context),
                    ],
                  ),
                  if (state.currentStep < 5)
                    PositionedDirectional(
                      bottom: -1.h,
                      start: 0,
                      end: 0,
                      child: Container(
                        padding: EdgeInsetsDirectional.only(
                          start: 4.w,
                          end: 4.w,
                          bottom: 4.h,
                          top: 3.h,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              Colors.white,
                              Colors.white.withValues(alpha: 0.9),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                            stops: const [0.0, 0.7, 1.0],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: state.isLoading
                                    ? null
                                    : () => _handleNext(state, context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFA4D5E),
                                  padding: EdgeInsets.symmetric(
                                    vertical: 2.5.h,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4.w),
                                  ),
                                ),
                                child: state.isLoading
                                    ? _buildLoadingDumbbell()
                                    : Text(
                                        '${state.currentStep == 3
                                            ? 'auth_i_verified'.tr(context)
                                            : (state.currentStep == 4
                                                  ? 'auth_join_finish'.tr(context)
                                                  : 'auth_continue'.tr(context))} →',
                                        style: TextStyle(
                                          fontSize: 16.sp,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                        ),
                                      ),
                              ),
                            ),
                            SizedBox(height: 2.h),
                            // if (state.currentStep == 1) Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text("Have an account? ", style: TextStyle(fontSize: 14.sp, color: Hp.muted)), GestureDetector(onTap: () => context.pop(), child: Text('Sign In', style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w500, color: Color(0xFFFA4D5E))))]),
                          ],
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

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
