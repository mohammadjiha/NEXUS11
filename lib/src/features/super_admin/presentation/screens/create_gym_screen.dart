import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/core/localization/app_localizations.dart';
import 'package:sizer/sizer.dart';

import '../../../../core/design/nexus_athletic.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/super_admin_service.dart';

class CreateGymScreen extends ConsumerStatefulWidget {
  const CreateGymScreen({super.key});

  @override
  ConsumerState<CreateGymScreen> createState() => _CreateGymScreenState();
}

class _CreateGymScreenState extends ConsumerState<CreateGymScreen> {
  final _formKey = GlobalKey<FormState>();

  final _gymNameCtrl    = TextEditingController();
  final _gymCityCtrl    = TextEditingController();
  final _gymIdCtrl      = TextEditingController();
  final _firstNameCtrl  = TextEditingController();
  final _lastNameCtrl   = TextEditingController();
  final _emailCtrl      = TextEditingController();
  final _phoneCtrl      = TextEditingController();

  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final service = ref.read(superAdminServiceProvider);
    _gymIdCtrl.text = service.generateGymId();
  }

  @override
  void dispose() {
    _gymNameCtrl.dispose();
    _gymCityCtrl.dispose();
    _gymIdCtrl.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final superAdminUid =
        ref.read(currentUserModelProvider).asData?.value?.uid ?? '';

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final service = ref.read(superAdminServiceProvider);
      final password = service.generatePassword();

      final result = await service.createGym(
        gymName:       _gymNameCtrl.text.trim(),
        gymCity:       _gymCityCtrl.text.trim(),
        gymId:         _gymIdCtrl.text.trim(),
        adminFirstName: _firstNameCtrl.text.trim(),
        adminLastName:  _lastNameCtrl.text.trim(),
        adminEmail:    _emailCtrl.text.trim().toLowerCase(),
        adminPhone:    _phoneCtrl.text.trim(),
        adminPassword: password,
        superAdminUid: superAdminUid,
      );

      if (!mounted) return;
      _showSuccessDialog(result);
    } catch (e) {
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  void _showSuccessDialog(GymCreationResult result) {
    setState(() => _isLoading = false);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: Ax.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.check_circle, color: Ax.good, size: 24),
            SizedBox(width: 2.w),
            Text(
              L.t('Club created ✅', 'تم إنشاء النادي ✅'),
              style: TextStyle(
                color: Ax.ink,
                fontSize: 15.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _credRow(L.t('Club name', 'اسم النادي'), result.gymName),
            _credRow(L.t('Club ID', 'معرّف النادي (ID)'), result.gymId),
            _credRow(L.t('Admin email', 'إيميل الأدمن'), result.adminEmail),
            _credRow(L.t('Password', 'كلمة المرور'), result.adminPassword),
            SizedBox(height: 1.5.h),
            Text(
              L.t("⚠️ Save the password now — it won't be shown again", '⚠️ احفظ كلمة المرور الآن — لن تظهر مجدداً'),
              style: TextStyle(
                fontSize: 13.sp,
                color: Ax.warn,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              final text =
                  L.t('Club: ${result.gymName}\nID: ${result.gymId}\nEmail: ${result.adminEmail}\nPassword: ${result.adminPassword}', 'نادي: ${result.gymName}\nID: ${result.gymId}\nإيميل: ${result.adminEmail}\nكلمة المرور: ${result.adminPassword}');
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(L.t('Copied ✅', 'تم النسخ ✅')),
                  backgroundColor: Ax.good,
                ),
              );
            },
            child: Text(
              L.t('Copy details', 'نسخ البيانات'),
              style: TextStyle(
                color: Ax.blue,
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Ax.good,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pop(); // back to dashboard
            },
            child: Text(
              L.t('Done', 'تم'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _credRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13.sp,
              color: Ax.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5.sp,
              color: Ax.ink,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Ax.ground,
      appBar: AppBar(
        backgroundColor: Ax.hero,
        surfaceTintColor: Colors.transparent,
        leading: GestureDetector(
          onTap: () => Navigator.of(context).pop(),
          child: Container(
            margin: EdgeInsets.all(2.w),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 13.sp,
            ),
          ),
        ),
        title: Text(
          L.t('Create a new club', 'إنشاء نادي جديد'),
          style: TextStyle(
            color: Colors.white,
            fontSize: 14.5.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
          children: [
            // ── Gym Info ──────────────────────────────────────────────────
            _sectionLabel(L.t('🏋️ Club info', '🏋️ معلومات النادي')),
            SizedBox(height: 1.h),
            _field(
              controller: _gymNameCtrl,
              label: L.t('Club name', 'اسم النادي'),
              hint: L.t('e.g. Iron Peak Gym', 'مثال: Iron Peak Gym'),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? L.t('Required', 'مطلوب') : null,
            ),
            SizedBox(height: 1.5.h),
            _field(
              controller: _gymCityCtrl,
              label: L.t('City', 'المدينة'),
              hint: L.t('e.g. Amman, Jordan', 'مثال: Amman, Jordan'),
            ),
            SizedBox(height: 1.5.h),
            Row(
              children: [
                Expanded(
                  child: _field(
                    controller: _gymIdCtrl,
                    label: L.t('Club ID', 'معرّف النادي (ID)'),
                    hint: L.t('e.g. 1002', 'مثال: 1002'),
                    keyboardType: TextInputType.number,
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? L.t('Required', 'مطلوب') : null,
                  ),
                ),
                SizedBox(width: 2.w),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _gymIdCtrl.text =
                          ref.read(superAdminServiceProvider).generateGymId();
                    });
                  },
                  child: Container(
                    margin: EdgeInsets.only(top: 2.h),
                    padding: EdgeInsets.all(3.w),
                    decoration: BoxDecoration(
                      color: Ax.fill,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.refresh_rounded,
                      color: Ax.muted,
                      size: 14.sp,
                    ),
                  ),
                ),
              ],
            ),

            SizedBox(height: 3.h),

            // ── Admin Info ────────────────────────────────────────────────
            _sectionLabel(L.t('👤 Admin details', '👤 بيانات الأدمن')),
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: _field(
                    controller: _firstNameCtrl,
                    label: L.t('First name', 'الاسم الأول'),
                    hint: 'Ahmad',
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? L.t('Required', 'مطلوب') : null,
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: _field(
                    controller: _lastNameCtrl,
                    label: L.t('Last name', 'اسم العائلة'),
                    hint: 'Hassan',
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? L.t('Required', 'مطلوب') : null,
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.5.h),
            _field(
              controller: _emailCtrl,
              label: L.t('Email', 'الإيميل'),
              hint: 'admin@gymname.com',
              keyboardType: TextInputType.emailAddress,
              validator: (v) {
                if (v == null || v.trim().isEmpty) return L.t('Required', 'مطلوب');
                if (!v.contains('@') || !v.contains('.')) return L.t('Invalid email', 'إيميل غير صحيح');
                return null;
              },
            ),
            SizedBox(height: 1.5.h),
            _field(
              controller: _phoneCtrl,
              label: L.t('Phone number (for OTP)', 'رقم الهاتف (للـ OTP)'),
              hint: '+970XXXXXXXXX',
              keyboardType: TextInputType.phone,
              validator: (v) =>
                  v == null || v.trim().isEmpty ? L.t('Required', 'مطلوب') : null,
            ),

            SizedBox(height: 1.h),
            Container(
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Ax.good.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Ax.good.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: Ax.good,
                    size: 13.sp,
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(
                      L.t('The password is created automatically and shown to you after creating the club', 'كلمة المرور ستُنشأ تلقائياً وتظهر لك بعد الإنشاء'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        color: Ax.good,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (_error != null) ...[
              SizedBox(height: 2.h),
              Container(
                padding: EdgeInsets.all(3.w),
                decoration: BoxDecoration(
                  color: Ax.danger.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: Ax.danger,
                  ),
                ),
              ),
            ],

            SizedBox(height: 4.h),

            GestureDetector(
              onTap: _isLoading ? null : _submit,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 2.h),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Ax.orange, Ax.orangeText],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: _isLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      )
                    : Text(
                        L.t('Create club', 'إنشاء النادي'),
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),

            SizedBox(height: 4.h),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) => Text(
        text,
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w800,
          color: Ax.inkSoft,
          letterSpacing: 0.3,
        ),
      );

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color: Ax.muted,
            letterSpacing: 0.3,
          ),
        ),
        SizedBox(height: 0.5.h),
        TextFormField(
          controller: controller,
          keyboardType: keyboardType,
          validator: validator,
          style: TextStyle(
            fontSize: 13.5.sp,
            color: Ax.ink,
            fontWeight: FontWeight.w600,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: Ax.faint,
              fontSize: 13.5.sp,
            ),
            filled: true,
            fillColor: Ax.fill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Ax.line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Ax.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Ax.orange, width: 1.5),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  const BorderSide(color: Ax.orange, width: 1.5),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  const BorderSide(color: Ax.orange, width: 1.5),
            ),
            contentPadding:
                EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            errorStyle: TextStyle(
              fontSize: 13.sp,
              color: Ax.danger,
            ),
          ),
        ),
      ],
    );
  }
}
