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

// ─────────────────────────────────────────────────────────────────────────────
// Kitchen activation — what a new kitchen sees until the Super Admin
// switches it on.
//
//   1 Profile   name, pictures, description, areas, delivery / pickup
//   2 Hours     open days, open / close / last order, prep time, daily cap
//   3 Menu      at least one dish — by hand or from a CSV
//   4 Contract  the terms NEXUS set (read-only) + accept
//   5 Preview   the storefront as a player sees it → «أرسل للمراجعة»
//
// Each step saves when you leave it, so a kitchen can stop and come back.
// Only fields firestore.rules lets a kitchen write are touched here; status
// only ever goes pending_setup/rejected → pending_review. Activation (status
// active + isActive) is the Super Admin's.
// ─────────────────────────────────────────────────────────────────────────────

const _kDays = [6, 7, 1, 2, 3, 4, 5]; // Sat → Fri, the Jordanian week

String _dayLabel(int d) => switch (d) {
      6 => L.t('Sat', 'سبت'),
      7 => L.t('Sun', 'أحد'),
      1 => L.t('Mon', 'اثنين'),
      2 => L.t('Tue', 'ثلاثاء'),
      3 => L.t('Wed', 'أربعاء'),
      4 => L.t('Thu', 'خميس'),
      _ => L.t('Fri', 'جمعة'),
    };

String cycleLabel(String c) => switch (c) {
      'weekly' => L.t('Weekly', 'أسبوعي'),
      'biweekly' => L.t('Every two weeks', 'كل أسبوعين'),
      'monthly' => L.t('Monthly', 'شهري'),
      _ => L.t('Agreed with NEXUS', 'حسب الاتفاق'),
    };

String methodLabel(String m) => switch (m) {
      'cash' => L.t('Cash', 'نقداً'),
      'bank' => L.t('Bank transfer', 'تحويل بنكي'),
      'cliq' => 'CliQ',
      _ => L.t('Agreed with NEXUS', 'حسب الاتفاق'),
    };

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

  bool get _isReview => widget.vendor.status == 'pending_review';
  bool get _isRejected => widget.vendor.status == 'rejected';

  // ── Save each step ─────────────────────────────────────────────────────────

  Future<bool> _saveStep() async {
    Map<String, dynamic> data;
    switch (_step) {
      case 0:
        final name = _name.text.trim();
        final areas = _areas.text
            .split(RegExp(r'[,،]'))
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty)
            .toList();
        if (name.length < 2) {
          return _fail(L.t('Write your kitchen name', 'اكتب اسم المطبخ'));
        }
        if (!_delivery && !_pickup) {
          return _fail(L.t('Choose delivery, pickup or both',
              'اختار توصيل أو استلام أو الاثنين'));
        }
        if (_delivery && areas.isEmpty) {
          return _fail(L.t('Add at least one delivery area', 'أضف منطقة توصيل وحدة على الأقل'));
        }
        if (_pickup && _pickupAddr.text.trim().isEmpty) {
          return _fail(L.t('Write the pickup address', 'اكتب عنوان الاستلام'));
        }
        if (areas.length > 12) return _fail(L.t('At most 12 areas', 'أكثر إشي ١٢ منطقة'));
        final min = double.tryParse(_min.text.trim()) ?? 0;
        if (min < 0 || min > 1000) {
          return _fail(L.t('Minimum order must be 0–1000', 'أقل طلب بين ٠ و١٠٠٠'));
        }
        data = {
          if (widget.vendor.status != 'active' && name != widget.vendor.name)
            'name': name.length > 60 ? name.substring(0, 60) : name,
          'description': _desc.text.trim().length > 300
              ? _desc.text.trim().substring(0, 300)
              : _desc.text.trim(),
          'phone': _phone.text.trim().length > 20
              ? _phone.text.trim().substring(0, 20)
              : _phone.text.trim(),
          'areas': areas,
          'minOrderAmount': min,
          'deliveryEnabled': _delivery,
          'pickupEnabled': _pickup,
          'pickupAddress': _pickupAddr.text.trim(),
        };
      case 1:
        if (_days.isEmpty) return _fail(L.t('Pick your open days', 'اختار أيام الدوام'));
        final o = mealVendorMinutes(_open) ?? 0, c = mealVendorMinutes(_close) ?? 0;
        if (c <= o) {
          return _fail(L.t('Closing time must be after opening', 'وقت السكّر لازم يكون بعد الفتح'));
        }
        final cut = mealVendorMinutes(_cutoff);
        if (cut != null && (cut < o || cut > c)) {
          return _fail(L.t('Last order must be within your hours',
              'آخر طلب لازم يكون ضمن الدوام'));
        }
        data = {
          'openDays': _days.toList()..sort(),
          'openTime': _open,
          'closeTime': _close,
          'cutoffTime': _cutoff,
          'prepMinutes': _prep,
          'maxOrdersPerDay': (int.tryParse(_cap.text.trim()) ?? 0).clamp(0, 5000),
        };
      case 2:
        final menu = ref.read(vendorMenuProvider(widget.vendor.id)).asData?.value ?? const [];
        if (!menu.any((p) => p.isActive)) {
          return _fail(L.t('Add at least one visible dish', 'أضف صنف واحد ظاهر على الأقل'));
        }
        data = {};
      case 3:
        if (!_accepted) {
          return _fail(L.t('Read and accept the terms to continue',
              'اقرأ الشروط ووافق عليها عشان تكمّل'));
        }
        data = {
          if (widget.vendor.contractAcceptedAt == null)
            'contractAcceptedAt': FieldValue.serverTimestamp(),
        };
      default:
        data = {};
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(mealVendorRepositoryProvider).updateVendor(widget.vendor.id, {
        ...data,
        'setupStep': _step + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) setState(() => _saving = false);
      return true;
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_setup_wizard');
      return _fail(L.t('Could not save — check your connection', 'ما انحفظ، تأكد من الإنترنت'));
    }
  }

  bool _fail(String msg) {
    if (mounted) {
      setState(() {
        _saving = false;
        _error = msg;
      });
    }
    return false;
  }

  Future<void> _next() async {
    if (_saving) return;
    if (!await _saveStep()) return;
    if (!mounted) return;
    unawaited(HapticFeedback.selectionClick());
    if (_step < 4) setState(() => _step++);
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(mealVendorRepositoryProvider).updateVendor(widget.vendor.id, {
        'status': 'pending_review',
        'setupStep': 5,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editingAfterSubmit = false;
      });
      AppSnackbar.success(context, L.t('Sent to NEXUS for review', 'انبعت لـ NEXUS للمراجعة'));
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_setup_wizard');
      _fail(L.t('Could not send — try again', 'ما انبعت، جرّب كمان مرة'));
    }
  }

  Future<void> _pickImage(String slot) async {
    if (slot == 'logo' ? _logoBusy : _coverBusy) return;
    final bytes = await pickVendorImage(
      context,
      slot == 'logo' ? VendorImageKind.logo : VendorImageKind.cover,
    );
    if (bytes == null || !mounted) return;
    void busy(bool b) => setState(() {
          if (slot == 'logo') {
            _logoBusy = b;
          } else {
            _coverBusy = b;
          }
        });
    busy(true);
    final url = await VendorImageService.upload(
      vendorId: widget.vendor.id,
      slot: slot,
      bytes: bytes,
    );
    if (url != null) {
      try {
        await ref.read(mealVendorRepositoryProvider).updateVendor(widget.vendor.id, {slot == 'logo' ? 'logoUrl' : 'coverUrl': url});
      } catch (e, st) {
        reportSilentError(e, st, 'vendor.setup.saveImageUrl');
      }
    } else if (mounted) {
      AppSnackbar.error(context, L.t('Could not upload the picture', 'تعذّر رفع الصورة'));
    }
    if (mounted) busy(false);
  }

  Future<void> _pickTime(String current, ValueChanged<String> set) async {
    final m = mealVendorMinutes(current) ?? 600;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (t == null) return;
    set('${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
  }

  // ── Build ──────────────────────────────────────────────────────────────────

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

  Widget _header(String title) {
    return Container(
      width: double.infinity,
      color: Ax.hero,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.4.w, 1.5.h, 4.4.w, 2.2.h),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(
                  L.t('Step ${_step + 1} of 5', 'الخطوة ${_step + 1} من ٥'),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.5.sp, fontWeight: FontWeight.w700),
                ),
              ),
              if (_editingAfterSubmit)
                TextButton(
                  onPressed: () => setState(() => _editingAfterSubmit = false),
                  child: Text(L.t('Done', 'خلصت'),
                      style: TextStyle(color: Colors.white, fontSize: 14.sp, fontWeight: FontWeight.w800)),
                )
              else
                IconButton(
                  tooltip: L.t('Sign out', 'تسجيل خروج'),
                  onPressed: () async {
                    await ref.read(authRepositoryProvider).endSession();
                    if (mounted) context.go('/onboarding');
                  },
                  icon: Icon(Icons.logout_rounded, color: Ax.onHeroMuted, size: 18.sp),
                ),
            ]),
            SizedBox(height: 0.4.h),
            Text(title,
                style: TextStyle(color: Colors.white, fontSize: 22.sp, fontWeight: FontWeight.w900)),
            SizedBox(height: 1.6.h),
            Row(children: [
              for (var i = 0; i < 5; i++) ...[
                Expanded(
                  child: GestureDetector(
                    // Going back is free; going forward goes through the checks.
                    onTap: i < _step ? () => setState(() => _step = i) : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 5,
                      decoration: BoxDecoration(
                        color: i <= _step ? Ax.orange : Ax.heroRaised,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
                if (i < 4) SizedBox(width: 1.5.w),
              ],
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final last = _step == 4;
    return Container(
      decoration: BoxDecoration(color: Colors.white, boxShadow: Ax.cardShadow),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.4.w, 1.2.h, 4.4.w, 1.2.h),
          child: Row(children: [
            if (_step > 0) ...[
              SizedBox(
                height: 6.4.h,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Ax.ink,
                    side: const BorderSide(color: Ax.line, width: 1.4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: EdgeInsets.symmetric(horizontal: 5.w),
                  ),
                  onPressed: _saving ? null : () => setState(() {
                    _step--;
                    _error = null;
                  }),
                  child: Text(L.t('Back', 'رجوع'),
                      style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800)),
                ),
              ),
              SizedBox(width: 3.w),
            ],
            Expanded(
              child: SizedBox(
                height: 6.4.h,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Ax.orange,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _saving ? null : (last ? _submit : _next),
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                        )
                      : Text(
                          last
                              ? (_isReview
                                  ? L.t('Send the update', 'ابعت التعديل')
                                  : L.t('Send for review', 'أرسل للمراجعة'))
                              : L.t('Save & continue', 'احفظ وكمّل'),
                          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900),
                        ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ── Step 1: profile ────────────────────────────────────────────────────────

  List<Widget> _profile() {
    final v = widget.vendor;
    final nameLocked = v.status == 'active';
    return [
      _card([
        Row(children: [
          GestureDetector(
            onTap: () => _pickImage('logo'),
            child: Stack(clipBehavior: Clip.none, children: [
              VendorAvatar(name: v.name, vendorId: v.id, logoUrl: v.logoUrl, size: 18.w),
              if (_logoBusy)
                Positioned.fill(
                  child: Container(
                    color: Colors.black26,
                    alignment: Alignment.center,
                    child: const CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  ),
                ),
            ]),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _smallButton(Icons.image_rounded,
                  v.logoUrl.isEmpty ? L.t('Add logo', 'أضف شعار') : L.t('Change logo', 'غيّر الشعار'),
                  () => _pickImage('logo')),
              SizedBox(height: 0.8.h),
              _smallButton(
                  Icons.panorama_rounded,
                  _coverBusy
                      ? L.t('Uploading…', 'عم يرفع…')
                      : (v.coverUrl.isEmpty ? L.t('Add cover photo', 'أضف صورة غلاف') : L.t('Change cover', 'غيّر الغلاف')),
                  () => _pickImage('cover')),
            ]),
          ),
        ]),
      ]),
      _card([
        _label(L.t('Kitchen name', 'اسم المطبخ')),
        _input(_name, enabled: !nameLocked, maxLength: 60),
        _label(L.t('About your kitchen', 'نبذة عن المطبخ')),
        _input(_desc, lines: 3, maxLength: 300,
            hint: L.t('What you cook, what makes it healthy…', 'شو بتطبخ، وشو بميّز أكلك الصحي…')),
        _label(L.t('Kitchen phone (for players)', 'رقم المطبخ (للاعبين)')),
        _input(_phone, keyboard: TextInputType.phone, maxLength: 20),
        _label(L.t('Minimum order (JD)', 'أقل طلب (د.أ)')),
        _input(_min, keyboard: const TextInputType.numberWithOptions(decimal: true),
            hint: L.t('Empty = no minimum', 'فاضي = بلا حد أدنى')),
      ]),
      _card([
        _switch(L.t('Delivery', 'توصيل'), L.t('You deliver to the player', 'بتوصّل الطلب للاعب'),
            _delivery, (x) => setState(() => _delivery = x)),
        if (_delivery) ...[
          _label(L.t('Delivery areas (comma separated)', 'مناطق التوصيل (افصل بفاصلة)')),
          _input(_areas, hint: L.t('Abdoun, Sweifieh, Khalda', 'عبدون، الصويفية، خلدا')),
        ],
        Divider(color: Ax.line, height: 3.h),
        _switch(L.t('Pickup from the kitchen', 'استلام من المطبخ'),
            L.t('The player collects the order', 'اللاعب بيجي ياخذ طلبه'),
            _pickup, (x) => setState(() => _pickup = x)),
        if (_pickup) ...[
          _label(L.t('Pickup address', 'عنوان الاستلام')),
          _input(_pickupAddr, lines: 2, maxLength: 200),
        ],
      ]),
    ];
  }

  // ── Step 2: hours ──────────────────────────────────────────────────────────

  List<Widget> _hours() => [
        _card([
          _label(L.t('Days you take orders', 'أيام استقبال الطلبات')),
          Wrap(spacing: 2.w, runSpacing: 1.h, children: [
            for (final d in _kDays)
              _chip(_dayLabel(d), _days.contains(d), () => setState(() {
                    if (!_days.remove(d)) _days.add(d);
                  })),
          ]),
        ]),
        _card([
          _timeRow(L.t('Opens', 'بفتح'), _open, (x) => setState(() => _open = x)),
          _timeRow(L.t('Closes', 'بسكّر'), _close, (x) => setState(() => _close = x)),
          _timeRow(
            L.t('Last order', 'آخر طلب'),
            _cutoff,
            (x) => setState(() => _cutoff = x),
            emptyLabel: L.t('Until closing', 'لحد السكّر'),
            onClear: _cutoff.isEmpty ? null : () => setState(() => _cutoff = ''),
          ),
        ]),
        _card([
          _label(L.t('Usual preparation time', 'وقت التحضير المعتاد')),
          Wrap(spacing: 2.w, runSpacing: 1.h, children: [
            for (final m in const [20, 30, 45, 60, 90])
              _chip(L.t('$m min', '$m د'), _prep == m, () => setState(() => _prep = m)),
          ]),
          _label(L.t('Max orders per day', 'أقصى عدد طلبات باليوم')),
          _input(_cap, keyboard: TextInputType.number,
              hint: L.t('Empty = no limit', 'فاضي = بلا حد')),
          SizedBox(height: 0.8.h),
          Text(
            L.t('When you reach it, NEXUS stops new orders for the day on its own.',
                'لما توصل الحد، NEXUS بتوقف الطلبات الجديدة لهاليوم لحالها.'),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted),
          ),
        ]),
      ];

  // ── Step 3: menu ───────────────────────────────────────────────────────────

  List<Widget> _menu() {
    final menu = ref.watch(vendorMenuProvider(widget.vendor.id)).asData?.value ?? const [];
    final live = menu.where((p) => p.isActive).length;
    return [
      _card([
        Row(children: [
          Expanded(
            child: _bigAction(Icons.add_rounded, L.t('Add a dish', 'أضف صنف'),
                () => VendorProductEditor.show(context, vendorId: widget.vendor.id)),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: _bigAction(Icons.upload_file_rounded, L.t('Import a file', 'استورد ملف'),
                () => importVendorMenuCsv(context, widget.vendor.id)),
          ),
        ]),
        SizedBox(height: 1.2.h),
        Text(
          L.t('File: CSV with headers — name, price, calories, protein, carbs, fat, portion, category, allergens, daily',
              'الملف: CSV بعناوين — الاسم، السعر، السعرات، بروتين، كارب، دهون، الحجم، التصنيف، الحساسية، الكمية اليومية'),
          style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.4),
        ),
      ]),
      if (menu.isEmpty)
        _notice(Icons.restaurant_menu_rounded, Ax.inkSoft, Colors.white,
            L.t('No dishes yet. Players can only order what you add here.',
                'ما في أصناف لسا. اللاعب بيطلب بس من يلي بتضيفه هون.'))
      else
        _card([
          Text(L.t('${menu.length} dishes · $live visible', '${menu.length} صنف · $live ظاهر'),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft)),
          SizedBox(height: 0.8.h),
          for (final p in menu)
            InkWell(
              onTap: () => VendorProductEditor.show(context, vendorId: widget.vendor.id, existing: p),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 1.h),
                child: Row(children: [
                  Icon(p.isActive ? Icons.check_circle_rounded : Icons.visibility_off_rounded,
                      size: 16.sp, color: p.isActive ? Ax.goodText : Ax.faint),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Text(p.name,
                        style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w700, color: Ax.ink)),
                  ),
                  Text('${p.price.toStringAsFixed(2)} ${L.t('JD', 'د.أ')}',
                      style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
                ]),
              ),
            ),
        ]),
    ];
  }

  // ── Step 4: contract ───────────────────────────────────────────────────────

  List<Widget> _contract() {
    final v = widget.vendor;
    final pct = v.commissionPercent.toStringAsFixed(v.commissionPercent % 1 == 0 ? 0 : 1);
    return [
      _card([
        Row(children: [
          Icon(Icons.lock_rounded, size: 16.sp, color: Ax.muted),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(L.t('Set by NEXUS — read only', 'تحددها NEXUS — للقراءة فقط'),
                style: TextStyle(fontSize: 13.sp, color: Ax.muted, fontWeight: FontWeight.w700)),
          ),
        ]),
        SizedBox(height: 1.2.h),
        _term(L.t('NEXUS commission', 'عمولة NEXUS'), L.t('$pct% of each order', '$pct% من كل طلب')),
        _term(L.t('Payment by players', 'الدفع من اللاعب'),
            L.t('Cash on delivery / pickup', 'نقداً عند التوصيل أو الاستلام')),
        _term(L.t('Settlement', 'التسوية'), cycleLabel(v.settlementCycle)),
        _term(L.t('Settlement method', 'طريقة التسوية'), methodLabel(v.settlementMethod)),
        _term(
          L.t('Cancellation', 'الإلغاء'),
          v.cancellationPolicy.isEmpty
              ? L.t('An order can be cancelled before you accept it.',
                  'الطلب بينلغى قبل ما تقبله.')
              : v.cancellationPolicy,
        ),
        _term(
          L.t('Allergies', 'الحساسية'),
          L.t('You confirm you have read the player\'s allergies before accepting an order.',
              'بتأكد إنك قرأت حساسية اللاعب قبل ما تقبل أي طلب.'),
        ),
      ]),
      _card([
        InkWell(
          onTap: () => setState(() => _accepted = !_accepted),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
              value: _accepted,
              activeColor: Ax.orange,
              onChanged: (x) => setState(() => _accepted = x ?? false),
            ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: 1.2.h),
                child: Text(
                  L.t('I have read these terms and agree to them on behalf of the kitchen.',
                      'قرأت الشروط وبوافق عليها باسم المطبخ.'),
                  style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w700, color: Ax.ink),
                ),
              ),
            ),
          ]),
        ),
      ]),
    ];
  }

  // ── Step 5: preview ────────────────────────────────────────────────────────

  List<Widget> _preview() {
    final v = widget.vendor;
    final menu = ref.watch(vendorMenuProvider(v.id)).asData?.value ?? const [];
    final checks = <(bool, String)>[
      (v.name.trim().length >= 2, L.t('Name', 'الاسم')),
      (v.logoUrl.isNotEmpty, L.t('Logo (recommended)', 'الشعار (مستحسن)')),
      (v.description.isNotEmpty, L.t('Description', 'النبذة')),
      (v.openTime.isNotEmpty && v.closeTime.isNotEmpty, L.t('Hours', 'الدوام')),
      (menu.any((p) => p.isActive), L.t('At least one dish', 'صنف واحد على الأقل')),
      (v.contractAcceptedAt != null, L.t('Terms accepted', 'الموافقة على الشروط')),
    ];
    return [
      _card([
        for (final c in checks)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 0.7.h),
            child: Row(children: [
              Icon(c.$1 ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  size: 17.sp, color: c.$1 ? Ax.goodText : Ax.faint),
              SizedBox(width: 2.5.w),
              Text(c.$2, style: TextStyle(fontSize: 14.5.sp, color: Ax.ink, fontWeight: FontWeight.w700)),
            ]),
          ),
      ]),
      _bigAction(
        Icons.visibility_rounded,
        L.t('See your page as a player', 'شوف صفحتك متل ما بشوفها اللاعب'),
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => VendorStorefrontScreen(vendor: v)),
        ),
      ),
      SizedBox(height: 1.5.h),
      _notice(
        Icons.shield_rounded,
        Ax.blueText,
        Ax.blueBg,
        L.t('Your kitchen stays hidden from players until NEXUS reviews and activates it. We\'ll notify you.',
            'مطبخك بضل مخفي عن اللاعبين لحد ما NEXUS تراجعه وتفعّله. رح يوصلك إشعار.'),
      ),
    ];
  }

  // ── Waiting for review ─────────────────────────────────────────────────────

  Widget _waiting() {
    return Scaffold(
      backgroundColor: Ax.ground,
      body: Column(children: [
        Container(
          width: double.infinity,
          color: Ax.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.4.w, 2.h, 4.4.w, 3.h),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    padding: EdgeInsets.all(2.6.w),
                    decoration: BoxDecoration(color: Ax.orange, borderRadius: BorderRadius.circular(14)),
                    child: Icon(Icons.hourglass_top_rounded, color: Colors.white, size: 20.sp),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () async {
                      await ref.read(authRepositoryProvider).endSession();
                      if (mounted) context.go('/onboarding');
                    },
                    icon: Icon(Icons.logout_rounded, color: Ax.onHeroMuted, size: 18.sp),
                  ),
                ]),
                SizedBox(height: 1.6.h),
                Text(L.t('Under review', 'قيد المراجعة'),
                    style: TextStyle(color: Colors.white, fontSize: 22.sp, fontWeight: FontWeight.w900)),
                SizedBox(height: 0.6.h),
                Text(
                  L.t('NEXUS is checking ${widget.vendor.name}. You\'ll get a notification when it goes live.',
                      'NEXUS عم تراجع ${widget.vendor.name}. رح يوصلك إشعار أول ما يتفعّل.'),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 14.sp, height: 1.4),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.4.w, 2.h, 4.4.w, 3.h),
            children: [
              _bigAction(Icons.edit_rounded, L.t('Edit details or menu', 'عدّل البيانات أو القائمة'),
                  () => setState(() {
                        _editingAfterSubmit = true;
                        _step = 0;
                      })),
              SizedBox(height: 1.5.h),
              _bigAction(
                Icons.visibility_rounded,
                L.t('Preview your page', 'عاين صفحتك'),
                () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => VendorStorefrontScreen(vendor: widget.vendor)),
                ),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  // ── Pieces ─────────────────────────────────────────────────────────────────

  Widget _card(List<Widget> children) => Container(
        margin: EdgeInsets.only(bottom: 1.6.h),
        padding: EdgeInsets.all(4.w),
        decoration: Ax.card,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );

  Widget _label(String t) => Padding(
        padding: EdgeInsets.only(top: 1.4.h, bottom: 0.7.h),
        child: Text(t, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.inkSoft)),
      );

  Widget _input(
    TextEditingController c, {
    int lines = 1,
    int? maxLength,
    TextInputType? keyboard,
    String? hint,
    bool enabled = true,
  }) =>
      TextField(
        controller: c,
        enabled: enabled,
        maxLines: lines,
        maxLength: maxLength,
        keyboardType: keyboard,
        style: TextStyle(fontSize: 15.sp, color: enabled ? Ax.ink : Ax.muted, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          counterText: '',
          hintText: hint,
          hintStyle: TextStyle(color: Ax.faint, fontSize: 14.sp),
          filled: true,
          fillColor: Ax.fill,
          contentPadding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.5.h),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Ax.orange, width: 1.4),
          ),
        ),
      );

  Widget _switch(String title, String sub, bool v, ValueChanged<bool> onChanged) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
            Text(sub, style: TextStyle(fontSize: 13.sp, color: Ax.muted)),
          ]),
        ),
        Switch(
          value: v,
          onChanged: onChanged,
          activeThumbColor: Colors.white,
          activeTrackColor: Ax.orange,
          inactiveThumbColor: Colors.white,
          inactiveTrackColor: Ax.faint,
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ]);

  Widget _chip(String t, bool on, VoidCallback onTap) => GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
          decoration: BoxDecoration(
            color: on ? Ax.orangeBg : Colors.white,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? Ax.orange : Ax.line, width: on ? 1.6 : 1),
          ),
          child: Text(t,
              style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: on ? FontWeight.w900 : FontWeight.w600,
                  color: on ? Ax.orangeText : Ax.ink)),
        ),
      );

  Widget _timeRow(String label, String value, ValueChanged<String> set,
          {String? emptyLabel, VoidCallback? onClear}) =>
      Padding(
        padding: EdgeInsets.symmetric(vertical: 0.6.h),
        child: Row(children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
          ),
          if (onClear != null)
            IconButton(
              onPressed: onClear,
              icon: Icon(Icons.close_rounded, size: 16.sp, color: Ax.muted),
            ),
          GestureDetector(
            onTap: () => _pickTime(value, set),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.1.h),
              decoration: BoxDecoration(color: Ax.fill, borderRadius: BorderRadius.circular(12)),
              child: Text(
                value.isEmpty ? (emptyLabel ?? '—') : value,
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink),
              ),
            ),
          ),
        ]),
      );

  Widget _term(String k, String v) => Padding(
        padding: EdgeInsets.symmetric(vertical: 0.9.h),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: TextStyle(fontSize: 13.sp, color: Ax.muted, fontWeight: FontWeight.w700)),
          SizedBox(height: 0.3.h),
          Text(v, style: TextStyle(fontSize: 15.sp, color: Ax.ink, fontWeight: FontWeight.w800, height: 1.4)),
        ]),
      );

  Widget _smallButton(IconData icon, String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16.sp, color: Ax.orangeText),
          SizedBox(width: 1.5.w),
          Text(t, style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.orangeText)),
        ]),
      );

  Widget _bigAction(IconData icon, String t, VoidCallback onTap) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 2.h),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Ax.line),
            ),
            child: Column(children: [
              Icon(icon, color: Ax.orange, size: 22.sp),
              SizedBox(height: 0.8.h),
              Text(t,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
            ]),
          ),
        ),
      );

  Widget _notice(IconData icon, Color fg, Color bg, String text) => Container(
        margin: EdgeInsets.only(bottom: 1.6.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: bg == Colors.white ? Border.all(color: Ax.line) : null,
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: fg, size: 17.sp),
          SizedBox(width: 2.5.w),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 13.5.sp, color: fg, fontWeight: FontWeight.w700, height: 1.4)),
          ),
        ]),
      );
}
