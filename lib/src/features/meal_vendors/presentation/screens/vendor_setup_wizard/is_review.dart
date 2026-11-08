part of '../vendor_setup_wizard.dart';

extension _VendorSetupWizardStateIsReview on _VendorSetupWizardState {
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
    _rebuild(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(mealVendorRepositoryProvider).updateVendor(widget.vendor.id, {
        ...data,
        'setupStep': _step + 1,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) _rebuild(() => _saving = false);
      return true;
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.vendor_setup_wizard');
      return _fail(L.t('Could not save — check your connection', 'ما انحفظ، تأكد من الإنترنت'));
    }
  }

  bool _fail(String msg) {
    if (mounted) {
      _rebuild(() {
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
    if (_step < 4) _rebuild(() => _step++);
  }

  Future<void> _submit() async {
    if (_saving) return;
    _rebuild(() {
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
      _rebuild(() {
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
    void busy(bool b) => _rebuild(() {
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
                  onPressed: () => _rebuild(() => _editingAfterSubmit = false),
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
                    onTap: i < _step ? () => _rebuild(() => _step = i) : null,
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
                  onPressed: _saving ? null : () => _rebuild(() {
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
            _delivery, (x) => _rebuild(() => _delivery = x)),
        if (_delivery) ...[
          _label(L.t('Delivery areas (comma separated)', 'مناطق التوصيل (افصل بفاصلة)')),
          _input(_areas, hint: L.t('Abdoun, Sweifieh, Khalda', 'عبدون، الصويفية، خلدا')),
        ],
        Divider(color: Ax.line, height: 3.h),
        _switch(L.t('Pickup from the kitchen', 'استلام من المطبخ'),
            L.t('The player collects the order', 'اللاعب بيجي ياخذ طلبه'),
            _pickup, (x) => _rebuild(() => _pickup = x)),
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
              _chip(_dayLabel(d), _days.contains(d), () => _rebuild(() {
                    if (!_days.remove(d)) _days.add(d);
                  })),
          ]),
        ]),
        _card([
          _timeRow(L.t('Opens', 'بفتح'), _open, (x) => _rebuild(() => _open = x)),
          _timeRow(L.t('Closes', 'بسكّر'), _close, (x) => _rebuild(() => _close = x)),
          _timeRow(
            L.t('Last order', 'آخر طلب'),
            _cutoff,
            (x) => _rebuild(() => _cutoff = x),
            emptyLabel: L.t('Until closing', 'لحد السكّر'),
            onClear: _cutoff.isEmpty ? null : () => _rebuild(() => _cutoff = ''),
          ),
        ]),
        _card([
          _label(L.t('Usual preparation time', 'وقت التحضير المعتاد')),
          Wrap(spacing: 2.w, runSpacing: 1.h, children: [
            for (final m in const [20, 30, 45, 60, 90])
              _chip(L.t('$m min', '$m د'), _prep == m, () => _rebuild(() => _prep = m)),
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
}
