part of '../admin_more_view.dart';

class _InviteCoachSheet extends StatefulWidget {
  final String gymId;
  final VoidCallback onInvited;

  const _InviteCoachSheet({required this.gymId, required this.onInvited});

  @override
  State<_InviteCoachSheet> createState() => _InviteCoachSheetState();
}

class _InviteCoachSheetState extends State<_InviteCoachSheet> {
  final _firstCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _saving = false;
  bool _showPassword = false;

  @override
  void initState() {
    super.initState();
    _passwordCtrl.text = _generatePassword();
  }

  String _generatePassword() {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghjkmnpqrstuvwxyz';
    const digits = '23456789';
    const special = '@#!%&*';
    final rng = Random.secure();
    final chars = [
      upper[rng.nextInt(upper.length)],
      upper[rng.nextInt(upper.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      digits[rng.nextInt(digits.length)],
      digits[rng.nextInt(digits.length)],
      special[rng.nextInt(special.length)],
    ]..shuffle(rng);
    return chars.join();
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _save(AdminRepository repo, String addedByUid) async {
    final first = _firstCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (first.isEmpty) {
      _snack(L.t('First name is required', 'الاسم الأول مطلوب'));
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      _snack(L.t('Enter a valid email', 'أدخل بريدًا إلكترونيًا صحيحًا'));
      return;
    }
    if (phone.isEmpty) {
      _snack(
        L.t(
          'Phone number is required to send SMS',
          'رقم الهاتف مطلوب لإرسال الرسالة النصية',
        ),
      );
      return;
    }
    if (password.length < 6) {
      _snack(
        L.t(
          'Password must be at least 6 characters',
          'كلمة المرور يجب أن تكون 6 أحرف على الأقل',
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await repo.addCoach(
        gymId: widget.gymId,
        email: email,
        password: password,
        firstName: first,
        lastName: _lastCtrl.text.trim(),
        phone: phone,
        addedByUid: addedByUid,
      );

      widget.onInvited();

      if (mounted) Navigator.pop(context);

      // Open native SMS app with credentials pre-filled
      final coachName = '$first ${_lastCtrl.text.trim()}'.trim();
      final smsBody = Uri.encodeComponent(
        L.t("Hi $coachName 👋\nYou've been added as a coach on the NEXUS app.\nYour login details:\nEmail: $email\nPassword: $password\nDownload the app and sign in right away.", 'مرحباً $coachName 👋\n'
        'تم إضافتك كمدرب في تطبيق NEXUS.\n'
        'بيانات الدخول:\n'
        'الإيميل: $email\n'
        'كلمة المرور: $password\n'
        'حمّل التطبيق وسجّل دخولك مباشرة.'),
      );

      // Clean phone — strip spaces/dashes for the SMS URL
      final cleanPhone = phone.replaceAll(RegExp(r'[\s\-()]'), '');
      final smsUri = Uri.parse('sms:$cleanPhone?body=$smsBody');

      if (await canLaunchUrl(smsUri)) {
        await launchUrl(smsUri);
      } else {
        // Fallback: just show snackbar with credentials
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                L.t(
                  'Coach account created\nEmail: $email',
                  'تم إنشاء حساب المدرب\nالبريد: $email',
                ),
              ),
              duration: const Duration(seconds: 6),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    AppSnackbar.auto(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (ctx, ref, _) {
        final adminUid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid)) ?? '';
        final repo = ref.read(adminRepositoryProvider);

        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.88,
          ),
          padding: EdgeInsets.fromLTRB(
            5.w,
            2.h,
            5.w,
            MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom +
            2.h,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 12.w,
                    height: 4,
                    margin: EdgeInsets.only(bottom: 2.h),
                    decoration: BoxDecoration(
                      color: Hp.fill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                Text(
                  L.t('Add Coach', 'إضافة مدرب'),
                  style: TextStyle(
                    color: Hp.ink,
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  L.t(
                    'Creates a full account immediately — credentials sent by SMS.',
                    'ينشئ حسابًا كاملًا فورًا — تُرسل بيانات الدخول عبر رسالة نصية.',
                  ),
                  style: TextStyle(color: Hp.muted, fontSize: 13.sp),
                ),
                SizedBox(height: 3.h),

                Row(
                  children: [
                    Expanded(
                      child: _field(
                        _firstCtrl,
                        L.t('First Name *', 'الاسم الأول *'),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _field(_lastCtrl, L.t('Last Name', 'اسم العائلة')),
                    ),
                  ],
                ),
                SizedBox(height: 2.h),
                _field(
                  _emailCtrl,
                  L.t('Email *', 'البريد الإلكتروني *'),
                  keyboardType: TextInputType.emailAddress,
                ),
                SizedBox(height: 2.h),
                _field(
                  _phoneCtrl,
                  L.t('Phone * (for SMS)', 'الهاتف * (للرسالة النصية)'),
                  keyboardType: TextInputType.phone,
                ),
                SizedBox(height: 2.h),

                // Password with show/hide toggle
                TextField(
                  controller: _passwordCtrl,
                  obscureText: !_showPassword,
                  style: TextStyle(color: Hp.ink, fontSize: 14.sp),
                  decoration: InputDecoration(
                    labelText: L.t('Temporary Password *', 'كلمة مرور مؤقتة *'),
                    labelStyle: TextStyle(
                      color: Hp.muted,
                      fontSize: 12.sp,
                    ),
                    filled: true,
                    fillColor: Hp.fill,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.5.h,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.5.w),
                      borderSide: BorderSide.none,
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: AppGlyph(
                            _showPassword
                                ? PhosphorIconsDuotone.eyeSlash
                                : PhosphorIconsDuotone.eye,
                            color: Hp.muted,
                            size: 18,
                          ),
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                        IconButton(
                          icon: const AppGlyph(
                            PhosphorIconsDuotone.arrowClockwise,
                            color: Hp.orangeText,
                            size: 18,
                          ),
                          tooltip: L.t(
                            'Generate new password',
                            'توليد كلمة مرور جديدة',
                          ),
                          onPressed: () => setState(
                            () => _passwordCtrl.text = _generatePassword(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 0.8.h),
                Text(
                  L.t(
                    'Auto-generated — tap the refresh button to regenerate. SMS will open with credentials pre-filled.',
                    'مولّدة تلقائيًا — اضغط زر التحديث لإعادة التوليد. ستفتح رسالة نصية ببيانات الدخول جاهزة.',
                  ),
                  style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
                ),

                SizedBox(height: 3.h),
                SizedBox(
                  width: double.infinity,
                  height: 6.h,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Hp.orange,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                    ),
                    onPressed: _saving ? null : () => _save(repo, adminUid),
                    child: _saving
                        ? const CircularProgressIndicator(color: Hp.ink)
                        : Text(
                            L.t(
                              'Create Account & Send SMS',
                              'إنشاء الحساب وإرسال SMS',
                            ),
                            style: TextStyle(
                              color: Hp.ink,
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType keyboardType = TextInputType.text,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(color: Hp.ink, fontSize: 14.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Hp.muted, fontSize: 12.sp),
        filled: true,
        fillColor: Hp.fill,
        contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
