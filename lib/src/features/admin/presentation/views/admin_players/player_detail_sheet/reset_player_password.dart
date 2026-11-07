part of '../../admin_players_view.dart';

extension _PlayerDetailSheetStateResetPlayerPassword on _PlayerDetailSheetState {
  // ── Reset an existing player's password (and repair a bad login email) ───────
  Future<void> _resetPlayerPassword(BuildContext context, UserModel p) async {
    _rebuild(() => _savingPw = true);
    // Fresh 8-char password.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final seed = DateTime.now().microsecondsSinceEpoch;
    final newPw = List.generate(
      8,
      (i) => chars[(seed + i * 7919) % chars.length],
    ).join();
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('updatePlayerPassword')
          .call({
            'targetUid': p.uid,
            'newPassword': newPw,
            // Auto-generated placeholder — player must still set their own on
            // first login.
            'temporary': true,
          });
      final authEmail =
          (result.data as Map?)?['authEmail'] as String? ?? p.email;
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              L.t('Reset done\nPassword: $newPw\nEmail: $authEmail', 'تم إعادة التعيين\nكلمة المرور: $newPw\nالإيميل: $authEmail'),
              style: TextStyle(fontSize: 15.sp, height: 1.5),
            ),
            duration: const Duration(seconds: 8),
            backgroundColor: Hp.good,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      widget.onRefresh();
      if (mounted) _rebuild(() => _pwFuture = null); // refetch new password
    } catch (e) {
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              L.t('Reset failed: $e', 'فشل إعادة التعيين: $e'),
              style: TextStyle(fontSize: 15.sp),
            ),
            backgroundColor: Hp.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) _rebuild(() => _savingPw = false);
    }
  }

  // ── Password section — fetches users/{uid}/credentials/current on demand ──
  Widget _buildPasswordSection(BuildContext context, UserModel p) {
    // Create the fetch once and reuse it across rebuilds (see _pwFuture note).
    _pwFuture ??= FirebaseFirestore.instance
        .collection('users')
        .doc(p.uid)
        .collection('credentials')
        .doc('current')
        .get();
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: _pwFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final pw = snap.data?.data()?['password'] as String?;
        if (pw == null || pw.isEmpty) {
          return _buildNoPasswordCard(context, p);
        }
        return _buildPasswordCard(context, p, pw);
      },
    );
  }

  // ── Password card (has temporaryPassword) ────────────────────────────────────
  Widget _buildPasswordCard(BuildContext context, UserModel p, String pw) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    // authEmail = the real Firebase Auth email used for login
    // Falls back to p.email only if authEmail hasn't been saved yet
    final loginEmail = (p.authEmail != null && p.authEmail!.isNotEmpty)
        ? p.authEmail!
        : p.email;
    final msg =
        L.t('Hi $name 👋\nYour NEXUS app account details:\n📧 Email: $loginEmail\n🔑 Password: $pw', 'مرحباً $name 👋\n'
        'بيانات حسابك في تطبيق NEXUS:\n'
        '📧 الإيميل: $loginEmail\n'
        '🔑 كلمة المرور: $pw');

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: Hp.orange.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppGlyph(
                PhosphorIconsDuotone.lock,
                color: Hp.orangeText,
                size: 16,
              ),
              SizedBox(width: 2.w),
              Text(
                L.t('Sign-in details', 'بيانات الدخول'),
                style: TextStyle(
                  color: Hp.orangeText,
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          // Email row — shows actual Firebase Auth login email
          Row(
            children: [
              AppGlyph(PhosphorIconsDuotone.envelope, color: Hp.muted, size: 16.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  loginEmail,
                  style: TextStyle(color: Hp.inkSoft, fontSize: 15.sp),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          // Password row
          Row(
            children: [
              AppGlyph(PhosphorIconsDuotone.key, color: Hp.muted, size: 16.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  pw,
                  style: TextStyle(
                    color: Hp.ink,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          // ── Message preview ────────────────────────────────────────────
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(color: Hp.line),
            ),
            child: Text(
              msg,
              style: TextStyle(
                color: Hp.inkSoft,
                fontSize: 14.sp,
                height: 1.6,
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          // Action buttons row
          Row(
            children: [
              // Copy button
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: msg));
                    _sheetMessengerKey.currentState?.showSnackBar(
                      SnackBar(
                        content: Text(
                          L.t('Message copied', 'تم نسخ الرسالة'),
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        duration: const Duration(seconds: 2),
                        backgroundColor: Colors.blueGrey[800],
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.copy,
                          color: Hp.inkSoft,
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          L.t('Copy', 'نسخ'),
                          style: TextStyle(
                            color: Hp.inkSoft,
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              // WhatsApp button
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    final phone = p.phone ?? '';
                    if (phone.isEmpty) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            L.t('This player has no phone number', 'لا يوجد رقم هاتف لهذا اللاعب'),
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    _sendViaWhatsApp(context, phone, msg);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFF25D366).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                      border: Border.all(
                        color: const Color(0xFF25D366).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.paperPlaneRight,
                          color: const Color(0xFF25D366),
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          L.t('WhatsApp', 'واتساب'),
                          style: TextStyle(
                            color: const Color(0xFF25D366),
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              // Reset password again (regenerates + repairs a bad login email).
              Expanded(
                child: GestureDetector(
                  onTap: _savingPw
                      ? null
                      : () => _resetPlayerPassword(context, p),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: Hp.orange.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                      border: Border.all(
                        color: Hp.orange.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.lockOpen,
                          color: Hp.orangeText,
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          L.t('Reset', 'إعادة تعيين'),
                          style: TextStyle(
                            color: Hp.orangeText,
                            fontSize: 14.sp,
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
        ],
      ),
    );
  }

  // ── No password card (old data / no temporaryPassword saved) ─────────────────
  Widget _buildNoPasswordCard(BuildContext context, UserModel p) {
    return StatefulBuilder(
      builder: (ctx, setSt) {
        return Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(color: Hp.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  AppGlyph(
                    PhosphorIconsDuotone.lockOpen,
                    color: Hp.muted,
                    size: 20.sp,
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    L.t('Password not saved', 'كلمة المرور غير محفوظة'),
                    style: TextStyle(
                      color: Hp.muted,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.5.h),
              // Option 1: Send reset email
              GestureDetector(
                onTap: () async {
                  try {
                    await FirebaseAuth.instance.sendPasswordResetEmail(
                      email: p.email,
                    );
                    if (ctx.mounted) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            L.t('Reset link sent to ${p.email}', 'تم إرسال رابط إعادة التعيين إلى ${p.email}'),
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          backgroundColor: Hp.good,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            L.t('Error: $e', 'خطأ: $e'),
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  decoration: BoxDecoration(
                    color: Hp.blue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: Hp.blue.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppGlyph(
                        PhosphorIconsDuotone.envelope,
                        color: Hp.blueText,
                        size: 18.sp,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        L.t('Email a reset link', 'إرسال رابط إعادة تعيين للإيميل'),
                        style: TextStyle(
                          color: Hp.blueText,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 1.5.h),
              // Divider with OR
              Row(
                children: [
                  const Expanded(child: Divider(color: Hp.line)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 3.w),
                    child: Text(
                      L.t('or', 'أو'),
                      style: TextStyle(color: Hp.muted, fontSize: 14.sp),
                    ),
                  ),
                  const Expanded(child: Divider(color: Hp.line)),
                ],
              ),
              SizedBox(height: 1.5.h),
              // Option 2: Set manual password
              TextField(
                controller: _resetPwCtrl,
                style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                decoration: InputDecoration(
                  hintText: L.t('Type a new password (it becomes the real password)', 'اكتب كلمة مرور جديدة (تصير كلمة المرور الفعلية)'),
                  hintStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
                  filled: true,
                  fillColor: Hp.fill,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.2.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.w),
                    borderSide: const BorderSide(color: Hp.line),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.w),
                    borderSide: const BorderSide(color: Hp.line),
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              GestureDetector(
                onTap: _savingPw
                    ? null
                    : () async {
                        final newPw = _resetPwCtrl.text.trim();
                        if (newPw.length < 6) {
                          _sheetMessengerKey.currentState?.showSnackBar(
                            SnackBar(
                              content: Text(
                                L.t('The password must be at least 6 characters', 'كلمة المرور يجب أن تكون 6 أحرف على الأقل'),
                                style: TextStyle(fontSize: 15.sp),
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }
                        setSt(() => _savingPw = true);
                        try {
                          // Call Cloud Function — only Admin SDK can change
                          // another user's Firebase Auth password.
                          // The function also saves authEmail to Firestore.
                          final result =
                              await FirebaseFunctions.instanceFor(
                                region: 'us-central1',
                              ).httpsCallable('updatePlayerPassword').call({
                                'targetUid': p.uid,
                                'newPassword': newPw,
                                // Admin deliberately chose this exact password — it
                                // should just work at login, no forced follow-up
                                // change that would silently overwrite it.
                                'temporary': false,
                              });

                          // authEmail returned from function = the real login email
                          final returnedAuthEmail =
                              (result.data
                                      as Map<String, dynamic>?)?['authEmail']
                                  as String?;

                          if (ctx.mounted) {
                            final displayEmail = returnedAuthEmail ?? p.email;
                            _sheetMessengerKey.currentState?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  L.t('Password changed\nSign-in email: $displayEmail', 'تم تغيير كلمة المرور\nالإيميل للدخول: $displayEmail'),
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    height: 1.5,
                                  ),
                                ),
                                duration: const Duration(seconds: 6),
                                backgroundColor: Hp.good,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                          // Trigger list refresh so password card shows updated authEmail
                          widget.onRefresh();
                          _resetPwCtrl.clear();
                          if (mounted) {
                            _rebuild(() => _pwFuture = null); // show new password
                          }
                        } catch (e) {
                          if (ctx.mounted) {
                            _sheetMessengerKey.currentState?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  L.t("Couldn't change the password: $e", 'فشل تغيير كلمة المرور: $e'),
                                  style: TextStyle(fontSize: 15.sp),
                                ),
                                backgroundColor: Hp.danger,
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        } finally {
                          setSt(() => _savingPw = false);
                        }
                      },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.3.h),
                  decoration: BoxDecoration(
                    color: Hp.good.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: Hp.good.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_savingPw)
                        SizedBox(
                          width: 18.sp,
                          height: 18.sp,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Hp.goodText,
                          ),
                        )
                      else
                        AppGlyph(
                          PhosphorIconsDuotone.floppyDisk,
                          color: Hp.goodText,
                          size: 18.sp,
                        ),
                      SizedBox(width: 2.w),
                      Text(
                        _savingPw ? L.t('Saving...', 'جار الحفظ...') : L.t('Save and show on the card', 'حفظ وعرض في البطاقة'),
                        style: TextStyle(
                          color: Hp.goodText,
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _actionBtn({
    required DuoIcon icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            AppGlyph(icon, color: color, size: 18.sp),
            SizedBox(height: 0.6.h),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
