part of '../forgot_phone_screen.dart';

extension _ForgotPhoneScreenStateVerificationId on _ForgotPhoneScreenState {
  // Proxied onto PendingPhoneVerification so a browser round-trip cannot
  // take them with it. The local names stay so every call site reads the same.
  String? get _verificationId => PendingPhoneVerification.verificationId;

  set _verificationId(String? v) => PendingPhoneVerification.verificationId = v;

  int? get _resendToken => PendingPhoneVerification.resendToken;

  set _resendToken(int? v) => PendingPhoneVerification.resendToken = v;

  void _startResendCountdown() {
    _resendTimer?.cancel();
    _rebuild(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) { t.cancel(); return; }
      _rebuild(() {
        _resendSeconds--;
        if (_resendSeconds <= 0) t.cancel();
      });
    });
  }

  String _functionError(FirebaseFunctionsException e) {
    switch (e.code) {
      // The number found an account, but that account's Auth record is gone
      // — see _authUpdateError in functions/shared.js. Distinct from
      // 'not-found' below, which means the number matched nothing at all:
      // one is "we don't know you", the other is "we know you and something
      // is broken on our side". Telling the player the first when it is the
      // second sends them off to re-check a phone number that was correct.
      case 'data-loss':
        return 'auth_account_missing'.tr(context);
      case 'not-found':
        return 'no_account_for_number'.tr(context);
      case 'unauthenticated':
      case 'failed-precondition':
        return 'verification_session_expired'.tr(context);
      case 'invalid-argument':
        return 'password_min_6_chars'.tr(context);
      case 'internal':
        return 'internal_error_contact_coach'.tr(context);
      default:
        return 'generic_error_retry'.tr(context);
    }
  }

  String _authError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-verification-code':
        return 'otp_invalid_code'.tr(context);
      case 'session-expired':
        return 'otp_session_expired'.tr(context);
      case 'too-many-requests':
        return 'otp_too_many_requests'.tr(context);
      case 'invalid-phone-number':
        return 'otp_invalid_phone_generic'.tr(context);
      case 'invalid-app-credential':
      case 'app-not-authorized':
      case 'missing-client-identifier':
      case 'missing-recaptcha-token':
      case 'captcha-check-failed':
        // Five different setup faults share this message, so show which one.
        return '${'otp_app_verification_failed'.tr(context)} (${e.code})';
      default:
        return 'generic_error_retry'.tr(context);
    }
  }

  // ---------------------------------------------------------------------------
  // Step 1 — Send OTP
  // ---------------------------------------------------------------------------

  Future<void> _sendOtp({bool isResend = false}) async {
    final phone = normalizePhone(_phoneController.text);
    if (phone.length < 10) {
      _rebuild(() => _error = 'enter_valid_phone'.tr(context));
      return;
    }

    if (!OtpRateLimiter.canSend(phone)) {
      final mins = (OtpRateLimiter.secondsUntilReset(phone) / 60).ceil().clamp(1, 999);
      _rebuild(() => _error = 'otp_rate_limited'.trP(context, {'minutes': mins}));
      return;
    }

    // The browser hop may start on the next line. Marked BEFORE the call so
    // a callback that arrives faster than the setState still finds the flag.
    PendingPhoneVerification.expectHop();
    _rebuild(() { _isLoading = true; _error = null; });

    await ref.read(authRepositoryProvider).verifyPhoneNumber(
      phoneNumber: phone,
      forceResendingToken: isResend ? _resendToken : null,
      timeout: const Duration(seconds: 60),
      verificationCompleted: (credential) async {
        await _signInWithCredential(credential);
      },
      verificationFailed: (e) {
        debugPrint('[ForgotPhone] verificationFailed: code=${e.code} msg=${e.message}');
        if (!mounted) return;
        _rebuild(() { _isLoading = false; _error = _authError(e); });
      },
      codeSent: (verificationId, resendToken) {
        OtpRateLimiter.recordSend(phone);

        // Stored BEFORE the mounted check, and this ordering is the whole
        // point. The reCAPTCHA hop can dispose this screen while the request
        // is still open; codeSent then fires on a dead State, hit
        // `if (!mounted) return` and threw the verificationId away. The SMS
        // arrived and the app had nothing to match it against — which is
        // exactly what a user sees as "the code came but the app went back to
        // asking for my number".
        PendingPhoneVerification.verificationId = verificationId;
        PendingPhoneVerification.resendToken = resendToken;
        PendingPhoneVerification.phone = phone;
        // Deliberately NOT ending the hop window here. On iOS the browser
        // hands its URL back AFTER this fires — see _hopDeadline's note.

        if (!mounted) return;
        _rebuild(() {
          _verificationId = verificationId;
          _resendToken    = resendToken;
          _isLoading      = false;
          if (!isResend) _step = _Step.otp;
          _error = null;
        });
        _startResendCountdown();
      },
      codeAutoRetrievalTimeout: (verificationId) {
        PendingPhoneVerification.verificationId = verificationId;
        _verificationId = verificationId;
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Step 2 — Verify OTP
  // ---------------------------------------------------------------------------

  Future<void> _verifyOtp() async {
    final code = _otpController.text.trim();
    final vid  = _verificationId;
    if (vid == null || code.length < 4) {
      _rebuild(() => _error = 'otp_enter_code'.tr(context));
      return;
    }
    await _signInWithCredential(
      PhoneAuthProvider.credential(verificationId: vid, smsCode: code),
    );
  }

  Future<void> _signInWithCredential(PhoneAuthCredential credential) async {
    _rebuild(() { _isLoading = true; _error = null; });
    // Armed BEFORE the code is checked: from the moment it succeeds this
    // device is signed in as whoever owns the number — a coach, an admin —
    // and only finishing the new password makes that a real sign-in. See
    // beginAuthFlow in app_router.
    beginPhoneAuthFlow();
    try {
      await ref.read(authRepositoryProvider).signInWithCredential(credential);
      if (!mounted) return;
      _rebuild(() { _isLoading = false; _step = _Step.newPassword; });
    } on FirebaseAuthException catch (e) {
      await _signOutOfFlow();
      if (!mounted) return;
      _rebuild(() { _isLoading = false; _error = _authError(e); });
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_phone_screen');
      await _signOutOfFlow();
      if (!mounted) return;
      _rebuild(() { _isLoading = false; _error = 'generic_error_retry'.tr(context); });
    }
  }

  /// Ends the code's sign-in. Whatever the flow did not finish, this device
  /// must not stay signed in as the account behind that number.
  Future<void> _signOutOfFlow() async {
    try {
      if (ref.read(authRepositoryProvider).currentUser != null) {
        await ref.read(authRepositoryProvider).endSession();
      }
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_phone_screen');
      // The router still treats the session as signed out and retries the
      // sign-out, because the flow flag is only cleared below on success.
      return;
    }
    endPhoneAuthFlow();
  }

  /// One back step. The arrow and the system back button both come here.
  Future<void> _goBack() async {
    if (_isLoading) return;
    if (_step == _Step.otp) {
      _rebuild(() { _step = _Step.phone; _error = null; });
    } else if (_step == _Step.newPassword) {
      // Back from the new password used to step to the code entry STILL
      // SIGNED IN as the account — and one more back left the screen with
      // that session alive, which the router took for a real sign-in and
      // sent to the account's home (a coach's dashboard, an admin's). The
      // code is spent anyway, so going back means starting over: sign out,
      // forget the verification, ask for the number again.
      _rebuild(() => _isLoading = true);
      await _signOutOfFlow();
      PendingPhoneVerification.clear();
      _otpController.clear();
      _passwordController.clear();
      _confirmController.clear();
      if (!mounted) return;
      _rebuild(() { _isLoading = false; _step = _Step.phone; _error = null; });
    } else {
      await _signOutOfFlow();
      PendingPhoneVerification.clear();
      if (!mounted) return;
      if (context.canPop()) {
        context.pop();
      } else {
        // Reached here via context.go (canonical location), so there's
        // nothing to pop — go back to login explicitly.
        context.go('/login');
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Step 3 — Reset Password via Cloud Function
  // ---------------------------------------------------------------------------

  Future<void> _resetPassword() async {
    final pass    = _passwordController.text.trim();
    final confirm = _confirmController.text.trim();

    if (pass.length < 6) {
      _rebuild(() => _error = 'password_min_6_chars'.tr(context));
      return;
    }
    if (pass != confirm) {
      _rebuild(() => _error = 'passwords_dont_match'.tr(context));
      return;
    }

    _rebuild(() { _isLoading = true; _error = null; });

    try {
      // Send this device's id so the server auto-rebinds the one-device lock
      // to it (ownership already proven by the SMS OTP) — the owner won't get
      // locked out of their own account after resetting the password.
      final device = await DeviceIdService.identity();

      final auth = ref.read(authRepositoryProvider);
      final payload = <String, dynamic>{
        'newPassword': pass,
        'deviceId': device.id,
        'deviceName': device.name,
        'platform': device.platform,
      };
      var data = _ForgotPhoneScreenState._asMap(await auth.resetPasswordViaPhone(payload));

      // A number shared by several accounts (a family on one line). The
      // server refuses to guess and changes NOTHING — it answers
      // {success: false, needsChoice: true, candidates: [...]}. This screen
      // never read that answer: it signed out and told the user «password
      // changed» when no password had been touched, so everybody on a shared
      // number was locked out of a reset that claimed to have worked. Ask
      // which account is theirs, then ask the server again for that one (it
      // validates the choice against its own list).
      if (data['needsChoice'] == true) {
        final candidates = ((data['candidates'] as List?) ?? const [])
            .map(_ForgotPhoneScreenState._asMap)
            .where((c) => (c['uid'] as String? ?? '').isNotEmpty)
            .toList();
        if (!mounted) return;
        final chosenUid = await _pickAccount(candidates);
        if (chosenUid == null) {
          // Still signed in on purpose: they can press «change» again and
          // pick. Leaving the screen signs out (_goBack).
          if (mounted) _rebuild(() => _isLoading = false);
          return;
        }
        data = _ForgotPhoneScreenState._asMap(
          await auth.resetPasswordViaPhone({...payload, 'chosenUid': chosenUid}),
        );
      }
      // Only an explicit success counts. Anything else must never reach the
      // «password changed» message below.
      if (data['success'] != true) {
        throw StateError('resetPasswordViaPhone did not succeed: $data');
      }
      final email = data['email'] as String?;

      await ref.read(authRepositoryProvider).endSession();
      endPhoneAuthFlow();
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('password_changed_can_login'.tr(context)),
          backgroundColor: Hp.good,
          behavior: SnackBarBehavior.floating,
        ),
      );

      // Redirect to login with email pre-filled — user only needs to type new password
      final emailParam = (email != null && email.isNotEmpty)
          ? '?email=${Uri.encodeComponent(email)}'
          : '';
      // Done. Left behind, this would send the NEXT person who opens this
      // screen straight to a code entry for a verification that has already
      // been spent.
      PendingPhoneVerification.clear();
      context.go('/login$emailParam');
    } on FirebaseFunctionsException catch (e) {
      await _signOutOfFlow();
      _restartAfterFailedReset();
      if (!mounted) return;
      _rebuild(() { _isLoading = false; _error = _functionError(e); });
    } catch (caught) {
      logIgnoredError(caught, 'auth.forgot_phone_screen');
      await _signOutOfFlow();
      _restartAfterFailedReset();
      if (!mounted) return;
      _rebuild(() { _isLoading = false; _error = 'generic_error_retry'.tr(context); });
    }
  }

  /// Signed out after a failed reset, the new-password step can only fail
  /// again («session expired»): the code that proved the number is spent.
  /// Start over from the number, keeping the error on screen.
  void _restartAfterFailedReset() {
    PendingPhoneVerification.clear();
    _otpController.clear();
    if (mounted) _rebuild(() => _step = _Step.phone);
  }

  /// Which of the accounts on this shared number is theirs. Shows only what
  /// the server chose to reveal: a first name and a masked email.
  Future<String?> _pickAccount(List<Map<String, dynamic>> candidates) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(
          L.t('Which account is yours?', 'أي حساب إلك؟'),
          style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t(
                'More than one account uses this phone number. Pick the one whose password you want to change.',
                'في أكثر من حساب على هالرقم. اختار الحساب اللي بدك تغيّر كلمة مروره.',
              ),
              style: TextStyle(fontSize: 13.5.sp, height: 1.5, color: Hp.inkSoft),
            ),
            SizedBox(height: 1.5.h),
            for (final c in candidates)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${c['name'] ?? '—'}',
                    style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                subtitle: Text('${c['emailHint'] ?? ''}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                onTap: () => Navigator.pop(ctx, c['uid'] as String),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Cancel', 'إلغاء'),
                style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.muted)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  Widget _buildPhoneStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          title: 'account_recovery_title'.tr(context),
          subtitle: 'account_recovery_subtitle'.tr(context),
        ),
        SizedBox(height: 4.h),
        _inputField(
          controller: _phoneController,
          label: 'phone_number_label'.tr(context),
          hint: '+9627xxxxxxxx',
          icon: PhosphorIconsDuotone.deviceMobile,
          keyboard: TextInputType.phone,
        ),
        _errorWidget(),
        SizedBox(height: 4.h),
        _primaryButton(
          label: 'send_otp_code'.tr(context),
          onPressed: _sendOtp,
        ),
      ],
    );
  }

  Widget _buildOtpStep() {
    final displayPhone = normalizePhone(_phoneController.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          title: 'verification_code_title'.tr(context),
          subtitle: '${'otp_sent_to_number_prefix'.tr(context)}$displayPhone',
        ),
        SizedBox(height: 4.h),
        _inputField(
          controller: _otpController,
          label: 'otp_code_label'.tr(context),
          hint: '123456',
          icon: PhosphorIconsDuotone.password,
          keyboard: TextInputType.number,
          formatters: [FilteringTextInputFormatter.digitsOnly],
        ),
        _errorWidget(),
        SizedBox(height: 2.h),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: _resendSeconds > 0
              ? Text(
                  'otp_resend_in_seconds'.trP(context, {'seconds': _resendSeconds}),
                  style: TextStyle(fontSize: 13.sp, color: Hp.muted),
                )
              : TextButton(
                  onPressed: _isLoading ? null : () => _sendOtp(isResend: true),
                  child: Text(
                    'otp_resend_code'.tr(context),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.orangeText,
                    ),
                  ),
                ),
        ),
        SizedBox(height: 3.h),
        _primaryButton(
          label: 'confirm_code'.tr(context),
          onPressed: _verifyOtp,
        ),
      ],
    );
  }

  Widget _buildPasswordStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stepHeader(
          title: 'new_password_title'.tr(context),
          subtitle: 'new_password_subtitle'.tr(context),
        ),
        SizedBox(height: 4.h),
        _passwordField(
          controller: _passwordController,
          label: 'new_password_label'.tr(context),
          show: _showPassword,
          onToggle: () => _rebuild(() => _showPassword = !_showPassword),
        ),
        SizedBox(height: 2.h),
        _passwordField(
          controller: _confirmController,
          label: 'confirm_password_label'.tr(context),
          show: _showConfirm,
          onToggle: () => _rebuild(() => _showConfirm = !_showConfirm),
        ),
        _errorWidget(),
        SizedBox(height: 4.h),
        _primaryButton(
          label: 'change_password_btn'.tr(context),
          onPressed: _resetPassword,
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Reusable sub-widgets
  // ---------------------------------------------------------------------------
}
