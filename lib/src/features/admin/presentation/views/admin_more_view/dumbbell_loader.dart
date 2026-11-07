part of '../admin_more_view.dart';

class _DumbbellLoader extends StatelessWidget {
  const _DumbbellLoader();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SpinningDumbbell(size: 48, boxSize: 64),
          const SizedBox(height: 16),
          Text(
            L.t('Signing out...', 'جار تسجيل الخروج...'),
            style: const TextStyle(
              color: Hp.inkSoft,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Gym Settings Sheet ───────────────────────────────────────────────────────

class _GymSettingsSheet extends StatefulWidget {
  final String gymId;
  final AdminRepository adminRepo;
  const _GymSettingsSheet({required this.gymId, required this.adminRepo});

  @override
  State<_GymSettingsSheet> createState() => _GymSettingsSheetState();
}

class _GymSettingsSheetState extends State<_GymSettingsSheet> {
  final _nameCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String _gymCode = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.adminRepo.getGymSettings(widget.gymId);
      _nameCtrl.text = data['gymName'] as String? ?? '';
      _cityCtrl.text = data['gymCity'] as String? ?? '';
      _phoneCtrl.text = data['phone'] as String? ?? '';
      _addressCtrl.text = data['address'] as String? ?? '';
      _gymCode = data['gymCode'] as String? ?? '';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _cityCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_nameCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t('Gym name is required', 'اسم النادي مطلوب')),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.adminRepo.updateGymSettings(
        gymId: widget.gymId,
        gymName: _nameCtrl.text,
        gymCity: _cityCtrl.text,
        phone: _phoneCtrl.text,
        address: _addressCtrl.text,
      );
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              L.t('Gym settings saved', 'تم حفظ إعدادات النادي'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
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
      child: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Hp.orangeText),
            )
          : SingleChildScrollView(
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
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(2.w),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF5BA8FF,
                          ).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(2.w),
                        ),
                        child: AppGlyph(
                          PhosphorIconsDuotone.gear,
                          color: Hp.blueText,
                          size: 16.sp,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Text(
                        L.t('Gym Settings', 'إعدادات النادي'),
                        style: TextStyle(
                          color: Hp.ink,
                          fontSize: 18.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  if (_gymCode.isNotEmpty) ...[
                    SizedBox(height: 1.5.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.h,
                      ),
                      decoration: BoxDecoration(
                        color: Hp.fill,
                        borderRadius: BorderRadius.circular(2.w),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.qrCode,
                            color: Hp.muted,
                            size: 14.sp,
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            L.t('Gym Code: ', 'رمز النادي: '),
                            style: TextStyle(
                              color: Hp.muted,
                              fontSize: 12.sp,
                            ),
                          ),
                          Text(
                            _gymCode,
                            style: TextStyle(
                              color: Hp.ink,
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: 3.h),
                  _field(_nameCtrl, L.t('Gym Name *', 'اسم النادي *')),
                  SizedBox(height: 2.h),
                  _field(_cityCtrl, L.t('City', 'المدينة')),
                  SizedBox(height: 2.h),
                  _field(
                    _phoneCtrl,
                    L.t('Phone', 'الهاتف'),
                    keyboardType: TextInputType.phone,
                  ),
                  SizedBox(height: 2.h),
                  _field(_addressCtrl, L.t('Address', 'العنوان')),
                  SizedBox(height: 4.h),
                  SizedBox(
                    width: double.infinity,
                    height: 6.h,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Hp.blue,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const CircularProgressIndicator(color: Hp.ink)
                          : Text(
                              L.t('Save Changes', 'حفظ التغييرات'),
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

// ─── Invite Codes Sheet ───────────────────────────────────────────────────────
