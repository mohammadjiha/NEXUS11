part of '../admin_more_view.dart';

class _EditCoachSheet extends StatefulWidget {
  final UserModel coach;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onSaved;

  const _EditCoachSheet({
    required this.coach,
    required this.gymId,
    required this.adminRepo,
    required this.onSaved,
  });

  @override
  State<_EditCoachSheet> createState() => _EditCoachSheetState();
}

class _EditCoachSheetState extends State<_EditCoachSheet> {
  late final TextEditingController _firstCtrl;
  late final TextEditingController _lastCtrl;
  late final TextEditingController _phoneCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _firstCtrl = TextEditingController(text: widget.coach.firstName ?? '');
    _lastCtrl = TextEditingController(text: widget.coach.lastName ?? '');
    _phoneCtrl = TextEditingController(text: widget.coach.phone ?? '');
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_firstCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(L.t('First name is required', 'الاسم الأول مطلوب')),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.adminRepo.updateCoachInfo(
        gymId: widget.gymId,
        coachUid: widget.coach.uid,
        firstName: _firstCtrl.text.trim(),
        lastName: _lastCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
      );
      widget.onSaved();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Coach updated', 'تم تحديث المدرب'))),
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
        maxHeight: MediaQuery.of(context).size.height * 0.75,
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
              L.t('Edit Coach', 'تعديل المدرب'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 19.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              widget.coach.email,
              style: TextStyle(color: Hp.muted, fontSize: 13.sp),
            ),
            SizedBox(height: 3.h),

            Row(
              children: [
                Expanded(
                  child: _field(_firstCtrl, L.t('First Name', 'الاسم الأول')),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: _field(_lastCtrl, L.t('Last Name', 'اسم العائلة')),
                ),
              ],
            ),
            SizedBox(height: 2.h),
            _field(
              _phoneCtrl,
              L.t('Phone', 'الهاتف'),
              keyboardType: TextInputType.phone,
            ),

            SizedBox(height: 4.h),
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
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Hp.ink)
                    : Text(
                        L.t('Save', 'حفظ'),
                        style: TextStyle(
                          color: Hp.ink,
                          fontSize: 16.sp,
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
      style: TextStyle(color: Hp.ink, fontSize: 15.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Hp.muted, fontSize: 13.sp),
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

// ─── Dumbbell Loader ─────────────────────────────────────────────────────────
