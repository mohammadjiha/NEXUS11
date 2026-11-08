import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/router/app_router.dart'
    show beginPhoneAuthFlow, endPhoneAuthFlow;
import '../../../../core/services/device_id_service.dart';
import '../../../../core/utils/otp_rate_limiter.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../data/auth_repository.dart';

part 'forgot_phone_screen/verification_id.dart';
part 'forgot_phone_screen/step_header.dart';
part 'forgot_phone_screen/email_recovery.dart';
part 'forgot_phone_screen/pending_phone_verification.dart';

class ForgotPhoneScreen extends ConsumerStatefulWidget {
  const ForgotPhoneScreen({super.key});

  @override
  ConsumerState<ForgotPhoneScreen> createState() => _ForgotPhoneScreenState();
}

class _ForgotPhoneScreenState extends ConsumerState<ForgotPhoneScreen> {
  final _phoneController    = TextEditingController();

  final _otpController      = TextEditingController();

  final _passwordController = TextEditingController();

  final _confirmController  = TextEditingController();

  _Step   _step          = _Step.phone;

  @override
  void initState() {
    super.initState();
    // Resume, do not restart. A verification already in flight means the
    // browser hop happened and the SMS is either here or on its way — asking
    // for the phone number again is the failure this holder exists to stop.
    if (PendingPhoneVerification.hasCode) {
      _step = _Step.otp;
      _phoneController.text = PendingPhoneVerification.phone;
    }
  }

  bool    _isLoading     = false;

  String? _error;

  Timer? _resendTimer;

  int    _resendSeconds = 0;

  bool _showPassword = false;

  bool _showConfirm  = false;

  @override
  void dispose() {
    _phoneController.dispose();
    _otpController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static Map<String, dynamic> _asMap(Object? v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  @override
  Widget build(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return PopScope(
      // The system back button takes the same steps as the arrow, so it
      // cannot leave this screen with the code's sign-in still alive.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          // No grey wash when the form scrolls under the bar.
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          leadingWidth: 16.w,
          leading: IconButton(
            // arrow_back carries matchTextDirection — Flutter mirrors it for
            // Arabic. Do not swap it manually as well.
            icon: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              child: AppGlyph(
                PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                size: 15.sp,
                color: Hp.ink,
              ),
            ),
            onPressed: _goBack,
          ),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
            child: Column(
              // stretch, not start: the AnimatedSwitcher below shrink-wraps
              // under loose constraints, which would stop the primary button
              // from filling the width the way it did as the scroll view's
              // direct child.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StepBar(current: _step.index + 1, total: _Step.values.length),
                SizedBox(height: 3.h),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: switch (_step) {
                      _Step.phone       => _buildPhoneStep(),
                      _Step.otp         => _buildOtpStep(),
                      _Step.newPassword => _buildPasswordStep(),
                    },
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

  // ---------------------------------------------------------------------------
  // Step widgets
  // ---------------------------------------------------------------------------

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
