part of '../vendor_setup_wizard.dart';

extension _VendorSetupWizardStateContract on _VendorSetupWizardState {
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
          onTap: () => _rebuild(() => _accepted = !_accepted),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
              value: _accepted,
              activeColor: Ax.orange,
              onChanged: (x) => _rebuild(() => _accepted = x ?? false),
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
                  () => _rebuild(() {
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
