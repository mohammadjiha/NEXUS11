import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../data/meal_vendor_repository.dart';
import '../../data/vendor_image_service.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';
import '../widgets/vendor_image_guide.dart';
import '../widgets/vendor_menu_import.dart';
import 'vendor_menu_screen.dart' show VendorProductEditor, vendorMenuProvider;
import 'vendor_storefront_screen.dart' show VendorStorefrontScreen;

part 'vendor_setup_wizard/is_review.dart';
part 'vendor_setup_wizard/contract.dart';
part 'vendor_setup_wizard/k_days.dart';

class VendorSetupWizard extends ConsumerStatefulWidget {
  const VendorSetupWizard({super.key, required this.vendor});

  final MealVendor vendor;

  @override
  ConsumerState<VendorSetupWizard> createState() => _VendorSetupWizardState();
}

class _VendorSetupWizardState extends ConsumerState<VendorSetupWizard> {
  int _step = 0;

  bool _saving = false;

  bool _editingAfterSubmit = false;

  String? _error;

  // Step 1
  late final _name = TextEditingController(text: widget.vendor.name);

  late final _desc = TextEditingController(text: widget.vendor.description);

  late final _phone = TextEditingController(text: widget.vendor.phone);

  late final _areas = TextEditingController(text: widget.vendor.areas.join('، '));

  late final _min = TextEditingController(
    text: widget.vendor.minOrderAmount == 0
        ? ''
        : widget.vendor.minOrderAmount.toStringAsFixed(0),
  );

  late bool _delivery = widget.vendor.deliveryEnabled;

  late bool _pickup = widget.vendor.pickupEnabled;

  late final _pickupAddr = TextEditingController(text: widget.vendor.pickupAddress);

  bool _logoBusy = false;

  bool _coverBusy = false;

  // Step 2
  late final Set<int> _days = {
    ...(widget.vendor.openDays.isEmpty ? _kDays : widget.vendor.openDays),
  };

  late String _open = widget.vendor.openTime.isEmpty ? '10:00' : widget.vendor.openTime;

  late String _close = widget.vendor.closeTime.isEmpty ? '22:00' : widget.vendor.closeTime;

  late String _cutoff = widget.vendor.cutoffTime;

  late int _prep = widget.vendor.prepMinutes == 0 ? 45 : widget.vendor.prepMinutes;

  late final _cap = TextEditingController(
    text: widget.vendor.maxOrdersPerDay == 0 ? '' : '${widget.vendor.maxOrdersPerDay}',
  );

  // Step 4
  late bool _accepted = widget.vendor.contractAcceptedAt != null;

  @override
  void dispose() {
    for (final c in [_name, _desc, _phone, _areas, _min, _pickupAddr, _cap]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isReview && !_editingAfterSubmit) return _waiting();
    final titles = [
      L.t('Your kitchen', 'مطبخك'),
      L.t('Hours & capacity', 'الدوام والطاقة'),
      L.t('Your menu', 'قائمتك'),
      L.t('Partnership terms', 'شروط الشراكة'),
      L.t('Preview & send', 'معاينة وإرسال'),
    ];
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        _header(titles[_step]),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(4.4.w, 2.h, 4.4.w, 3.h),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_isRejected && _step == 0)
                _notice(
                  Icons.info_rounded,
                  Ax.warn,
                  Ax.warnBg,
                  [
                    L.t('NEXUS asked for some changes. Update your details and send again.',
                        'NEXUS طلبت تعديلات. حدّث بياناتك وابعتها كمان مرة.'),
                    if (widget.vendor.reviewNote.trim().isNotEmpty)
                      '«${widget.vendor.reviewNote.trim()}»',
                  ].join('\n'),
                ),
              ...switch (_step) {
                0 => _profile(),
                1 => _hours(),
                2 => _menu(),
                3 => _contract(),
                _ => _preview(),
              },
              if (_error != null) ...[
                SizedBox(height: 1.5.h),
                _notice(Icons.error_outline_rounded, Ax.danger, Ax.dangerBg, _error!),
              ],
            ]),
          ),
        ),
        _bottomBar(),
      ]),
    );
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
