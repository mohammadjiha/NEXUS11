import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../data/meal_vendor_repository.dart';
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
    showNxSheet<void>(context, (_) => _VendorProfileSheet(vendor: vendor));

class _VendorProfileSheet extends ConsumerStatefulWidget {
  const _VendorProfileSheet({required this.vendor});

  final MealVendor vendor;

  @override
  ConsumerState<_VendorProfileSheet> createState() => _VendorProfileSheetState();
}

class _VendorProfileSheetState extends ConsumerState<_VendorProfileSheet> {
  late final _desc = TextEditingController(text: widget.vendor.description);
  late final _phone = TextEditingController(text: widget.vendor.phone);
  // Typed as one line, "عمان، الزرقاء" — split on either comma on save.
  late final _areas = TextEditingController(
    text: widget.vendor.areas.join('، '),
  );
  late final _min = TextEditingController(
    text: widget.vendor.minOrderAmount == 0
        ? ''
        : widget.vendor.minOrderAmount.toStringAsFixed(
            widget.vendor.minOrderAmount % 1 == 0 ? 0 : 2,
          ),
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
      setState(
        () => _error = L.t(
          'Minimum order must be 0–1000',
          'أقل طلب لازم يكون بين ٠ و١٠٠٠',
        ),
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(mealVendorRepositoryProvider).updateVendor(widget.vendor.id, {
            'description': _desc.text.trim(),
            'phone': _phone.text.trim(),
            'areas': areas,
            'minOrderAmount': min,
          });
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      Navigator.pop(context);
      AppSnackbar.success(context, L.t('Saved', 'انحفظت التعديلات'));
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_profile_sheet');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = L.t('Could not save', 'تعذّر الحفظ');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return NxSheet(
      title: L.t('Kitchen details', 'بيانات المطبخ'),
      subtitle: L.t(
        'Players see these on your page',
        'هاي البيانات بتظهر للاعبين بصفحة مطبخك',
      ),
      children: [
        for (final f in [
          NxTextField(
            controller: _desc,
            label: L.t('Description', 'الوصف'),
            icon: Icons.notes_rounded,
            lines: 3,
            maxLength: 300,
          ),
          NxTextField(
            controller: _phone,
            label: L.t('Phone', 'رقم الهاتف'),
            icon: Icons.phone_rounded,
            keyboard: TextInputType.phone,
            maxLength: 20,
          ),
          NxTextField(
            controller: _areas,
            label: L.t(
              'Delivery areas (comma separated)',
              'مناطق التوصيل (افصل بفاصلة)',
            ),
            icon: Icons.place_rounded,
          ),
          NxTextField(
            controller: _min,
            label: L.t('Minimum order (JD)', 'أقل طلب (د.أ)'),
            icon: Icons.shopping_bag_rounded,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
          ),
        ]) ...[f, SizedBox(height: NxSpace.sm)],

        // Shown, not editable — the terms the kitchen is on.
        NxInset(
          child: Row(
            children: [
              Icon(
                Icons.lock_rounded,
                size: NxIconSize.sm,
                color: NxColor.muted,
              ),
              SizedBox(width: NxSpace.xs),
              Expanded(
                child: Text(
                  L.t(
                    'Commission ${widget.vendor.commissionPercent.toStringAsFixed(0)}% — set by NEXUS',
                    'العمولة ${widget.vendor.commissionPercent.toStringAsFixed(0)}% — تحددها إدارة NEXUS',
                  ),
                  style: NxType.body,
                ),
              ),
            ],
          ),
        ),

        if (_error != null) ...[
          SizedBox(height: NxSpace.sm),
          Text(
            _error!,
            style: NxType.body.copyWith(
              fontWeight: NxType.strong,
              color: NxColor.bad,
            ),
          ),
        ],
        SizedBox(height: NxSpace.lg),
        NxButton(
          label: L.t('Save', 'حفظ'),
          loading: _saving,
          haptic: false,
          onPressed: _save,
        ),
      ],
    );
  }
}
