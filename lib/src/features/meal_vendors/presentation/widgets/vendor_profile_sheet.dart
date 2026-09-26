import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../domain/models/meal_vendor_models.dart';

/// Lets a kitchen edit what it tells players about itself.
///
/// Four fields and only four: description, phone, delivery areas, minimum
/// order. firestore.rules holds a kitchen to exactly these (plus its two
/// pictures) and checks each one's shape, so this sheet writes nothing else —
/// in particular no `updatedAt`, which is not on the kitchen's allowlist and
/// would get the whole save refused.
///
/// The commission rate is shown, read-only, so the kitchen can see the terms
/// it is on without being able to change them.
Future<void> showVendorProfileSheet(BuildContext context, MealVendor vendor) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _VendorProfileSheet(vendor: vendor),
    );

class _VendorProfileSheet extends StatefulWidget {
  const _VendorProfileSheet({required this.vendor});

  final MealVendor vendor;

  @override
  State<_VendorProfileSheet> createState() => _VendorProfileSheetState();
}

class _VendorProfileSheetState extends State<_VendorProfileSheet> {
  late final _desc = TextEditingController(text: widget.vendor.description);
  late final _phone = TextEditingController(text: widget.vendor.phone);
  // Typed as one line, "عمان، الزرقاء" — split on either comma on save.
  late final _areas =
      TextEditingController(text: widget.vendor.areas.join('، '));
  late final _min = TextEditingController(
    text: widget.vendor.minOrderAmount == 0
        ? ''
        : widget.vendor.minOrderAmount.toStringAsFixed(
            widget.vendor.minOrderAmount % 1 == 0 ? 0 : 2),
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _desc.dispose();
    _phone.dispose();
    _areas.dispose();
    _min.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final areas = _areas.text
        .split(RegExp(r'[,،]'))
        .map((a) => a.trim())
        .where((a) => a.isNotEmpty)
        .toList();
    final min = double.tryParse(_min.text.trim().replaceAll('٫', '.')) ?? 0;

    // The same limits the rules enforce, checked here first so the kitchen
    // gets a sentence instead of a refused write.
    if (areas.length > 12) {
      setState(() => _error = L.t('At most 12 areas', 'أكثر إشي ١٢ منطقة'));
      return;
    }
    if (min < 0 || min > 1000) {
      setState(() => _error =
          L.t('Minimum order must be 0–1000', 'أقل طلب لازم يكون بين ٠ و١٠٠٠'));
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FirebaseFirestore.instance
          .collection('vendors')
          .doc(widget.vendor.id)
          .update({
        'description': _desc.text.trim(),
        'phone': _phone.text.trim(),
        'areas': areas,
        'minOrderAmount': min,
      });
      if (!mounted) return;
      HapticFeedback.lightImpact();
      Navigator.pop(context);
      AppSnackbar.success(context, L.t('Saved', 'انحفظت التعديلات'));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = L.t('Could not save', 'تعذّر الحفظ');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Lifts the sheet above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        padding: EdgeInsets.fromLTRB(5.w, 1.2.h, 5.w, 2.5.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 12.w,
                    height: 0.6.h,
                    decoration: BoxDecoration(
                      color: NexusPalette.line,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  L.t('Kitchen details', 'بيانات المطبخ'),
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800,
                    color: NexusPalette.ink,
                  ),
                ),
                SizedBox(height: 0.4.h),
                Text(
                  L.t('Players see these on your page',
                      'هاي البيانات بتظهر للاعبين بصفحة مطبخك'),
                  style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
                ),
                SizedBox(height: 2.2.h),
                _field(
                  _desc,
                  L.t('Description', 'الوصف'),
                  Icons.notes_rounded,
                  lines: 3,
                  maxLength: 300,
                ),
                _field(
                  _phone,
                  L.t('Phone', 'رقم الهاتف'),
                  Icons.phone_rounded,
                  keyboard: TextInputType.phone,
                  maxLength: 20,
                ),
                _field(
                  _areas,
                  L.t('Delivery areas (comma separated)',
                      'مناطق التوصيل (افصل بفاصلة)'),
                  Icons.place_rounded,
                ),
                _field(
                  _min,
                  L.t('Minimum order (JD)', 'أقل طلب (د.أ)'),
                  Icons.shopping_bag_rounded,
                  keyboard:
                      const TextInputType.numberWithOptions(decimal: true),
                ),

                // Shown, not editable — the terms the kitchen is on.
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(
                    color: NexusPalette.fill,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_rounded,
                          size: 18.sp, color: NexusPalette.muted),
                      SizedBox(width: 2.5.w),
                      Expanded(
                        child: Text(
                          L.t(
                            'Commission ${widget.vendor.commissionPercent.toStringAsFixed(0)}% — set by NEXUS',
                            'العمولة ${widget.vendor.commissionPercent.toStringAsFixed(0)}% — تحددها إدارة NEXUS',
                          ),
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: NexusPalette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_error != null) ...[
                  SizedBox(height: 1.4.h),
                  Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: NexusPalette.bad,
                    ),
                  ),
                ],
                SizedBox(height: 2.h),
                SizedBox(
                  width: double.infinity,
                  height: 13.w,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: NexusPalette.ink,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3.5.w),
                      ),
                    ),
                    child: _saving
                        ? SizedBox(
                            width: 5.w,
                            height: 5.w,
                            child: const CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            L.t('Save', 'حفظ'),
                            style: TextStyle(
                              fontSize: 15.5.sp,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController c,
    String label,
    IconData icon, {
    int lines = 1,
    int? maxLength,
    TextInputType? keyboard,
  }) =>
      Padding(
        padding: EdgeInsets.only(bottom: 1.6.h),
        child: TextField(
          controller: c,
          maxLines: lines,
          maxLength: maxLength,
          keyboardType: keyboard,
          style: TextStyle(fontSize: 14.sp, color: NexusPalette.ink),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
            prefixIcon: Icon(icon, size: 18.sp, color: NexusPalette.brand),
            filled: true,
            fillColor: NexusPalette.fill,
            counterText: '',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.5.w),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      );
}
