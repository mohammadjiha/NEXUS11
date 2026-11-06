part of '../meal_market_screen.dart';

class _ClosingOffersStrip extends ConsumerWidget {
  const _ClosingOffersStrip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(_liveOffersProvider).asData?.value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    String hm(DateTime t) =>
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: EdgeInsets.only(bottom: 2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_offer_rounded, color: Hp.orange, size: 17.sp),
              SizedBox(width: 2.w),
              Text(
                L.t('Closing offers', 'عروض قبل الإغلاق'),
                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          SizedBox(
            height: 16.h,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: list.length,
              separatorBuilder: (_, _) => SizedBox(width: 3.w),
              itemBuilder: (_, i) {
                final (o, v) = list[i];
                return GestureDetector(
                  onTap: () async {
                    final d = await FirebaseFirestore.instance
                        .collection('vendorProducts')
                        .doc(o.productId)
                        .get();
                    if (!d.exists || !context.mounted) return;
                    await MealOrderSheet.showFor(
                      context,
                      product: VendorProduct.fromMap(d.id, d.data()!),
                      vendor: v,
                      offer: o,
                    );
                  },
                  child: Container(
                    width: 62.w,
                    padding: EdgeInsets.all(3.5.w),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(4.w),
                      border: Border.all(color: Hp.orange, width: 1.4),
                      boxShadow: Hp.cardShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(o.productName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
                        Text(v.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                        const Spacer(),
                        Row(
                          children: [
                            Text('${o.price.toStringAsFixed(2)} ${L.t('JD', 'د.أ')}',
                                style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.orangeText)),
                            SizedBox(width: 2.w),
                            Text(o.originalPrice.toStringAsFixed(2),
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  color: Hp.muted,
                                  decoration: TextDecoration.lineThrough,
                                )),
                          ],
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          [
                            L.t('${o.remaining} left', 'باقي ${o.remaining}'),
                            L.t('until ${hm(o.endsAt!)}', 'لحد ${hm(o.endsAt!)}'),
                            if (o.deliveryEnabled && v.deliveryEnabled) L.t('delivery', 'توصيل'),
                            if (o.pickupEnabled && v.pickupEnabled) L.t('pickup', 'استلام'),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}


// ── Weekly bundle ─────────────────────────────────────────────────────────────

/// Ordering a weekly bundle ("5 lunches a week"): the player picks a dish for
/// each day they want, exactly [VendorProduct.bundleMeals] days out of the
/// next 7 open days. One order for the week, paid in cash once; days can be
/// swapped or skipped later from «طلباتي» until that day's last-order time.
class MealBundleSheet extends ConsumerStatefulWidget {
  const MealBundleSheet({super.key, required this.bundle, required this.vendor});

  final VendorProduct bundle;
  final MealVendor vendor;

  @override
  ConsumerState<MealBundleSheet> createState() => _MealBundleSheetState();
}

class _MealBundleSheetState extends ConsumerState<MealBundleSheet> {
  final _address = TextEditingController();
  final _note = TextEditingController();
  late String _fulfillment =
      widget.vendor.deliveryEnabled || !widget.vendor.pickupEnabled ? 'delivery' : 'pickup';
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  final Map<String, String> _pick = {}; // dateKey → productId
  bool _allergyOk = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  List<DateTime> get _days {
    final open = widget.vendor.openDays;
    final d0 = DateTime(_start.year, _start.month, _start.day);
    return [
      for (var i = 0; i < 7; i++)
        if (open.isEmpty || open.contains(d0.add(Duration(days: i)).weekday)) d0.add(Duration(days: i)),
    ];
  }

  List<VendorProduct> _choices(List<VendorProduct> menu) {
    final ids = widget.bundle.bundleChoices;
    return menu
        .where((p) => !p.isBundle && p.durationDays <= 1 && (ids.isEmpty || ids.contains(p.id)))
        .toList();
  }

  String _dayName(DateTime d) {
    const ar = ['', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    const en = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${L.isAr ? ar[d.weekday] : en[d.weekday]} ${d.day}/${d.month}';
  }

  Future<void> _place(List<VendorProduct> choices) async {
    final me = ref.read(_meProvider).asData?.value;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final need = widget.bundle.bundleMeals;
    if (uid == null || me == null) {
      return setState(() => _error = L.t('Please sign in again', 'سجّل دخولك مجدداً'));
    }
    if (_pick.length != need) {
      return setState(() => _error = L.t('Pick exactly $need days', 'اختار $need أيام بالضبط'));
    }
    final pickup = _fulfillment == 'pickup';
    if (!pickup && _address.text.trim().isEmpty) {
      return setState(() => _error = L.t('Delivery address is required', 'عنوان التوصيل مطلوب'));
    }
    final phone = (me.phone ?? '').trim();
    if (phone.isEmpty) {
      return setState(() => _error = L.t('Add a phone number to your profile first', 'ضيف رقم هاتف لحسابك أولاً'));
    }
    final byId = {for (final c in choices) c.id: c};
    final keys = _pick.keys.toList()..sort();
    final schedule = [
      for (final k in keys)
        MealBundleDay(date: k, productId: _pick[k]!, productName: byId[_pick[k]]?.name ?? ''),
    ];
    final picked = [for (final k in keys) if (byId[_pick[k]] != null) byId[_pick[k]]!];
    setState(() {
      _sending = true;
      _error = null;
    });
    final b = widget.bundle;
    final line = MealOrderLine(
      productId: b.id,
      productName: b.name,
      productImage: b.images.isNotEmpty ? b.images.first : '',
      kind: b.kind,
      durationDays: 7,
      calories: b.calories,
      unitPrice: b.price,
      quantity: 1,
    );
    final order = MealOrder(
      id: '',
      vendorId: b.vendorId,
      uid: uid,
      playerName: [me.firstName, me.lastName].where((s) => (s ?? '').trim().isNotEmpty).join(' ').trim(),
      phone: phone,
      address: pickup
          ? L.t('Pickup: ${widget.vendor.pickupAddress}', 'استلام: ${widget.vendor.pickupAddress}')
          : _address.text.trim(),
      note: _note.text.trim(),
      allergies: me.allergies.trim(),
      allergyMatches: mealAllergyMatches(me.allergies, picked),
      lines: [line],
      totalAmount: line.lineTotal,
      commission: line.lineTotal * widget.vendor.commissionPercent / 100,
      status: MealOrderStatus.placed,
      startDate: DateTime.parse(keys.first),
      fulfillment: _fulfillment,
      paymentMethod: 'cash',
      schedule: schedule,
    );
    try {
      await FirebaseFirestore.instance.collection('mealOrders').add(order.toMap());
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackbar.success(context, L.t('Bundle sent to the kitchen', 'وصلت الباقة للمطبخ'));
    } catch (_) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = L.t('Could not send the order', 'تعذّر إرسال الطلب');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final menu = ref.watch(vendorMenuProvider(widget.vendor.id)).asData?.value ?? const [];
    final choices = _choices(menu);
    final need = widget.bundle.bundleMeals;
    final me = ref.watch(_meProvider).asData?.value;
    final byId = {for (final c in choices) c.id: c};
    final matches = mealAllergyMatches(
      me?.allergies ?? '',
      [for (final id in _pick.values) if (byId[id] != null) byId[id]!],
    );
    final canSend = !_sending && widget.vendor.isLive && (matches.isEmpty || _allergyOk);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 90.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
          children: [
            Text(widget.bundle.name,
                style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
            Text(
              L.t('Pick $need days and a dish for each · ${widget.bundle.price.toStringAsFixed(2)} JD for the week, cash',
                  'اختار $need أيام ووجبة لكل يوم · ${widget.bundle.price.toStringAsFixed(2)} د.أ للأسبوع، نقداً'),
              style: TextStyle(fontSize: 13.5.sp, color: Hp.muted, height: 1.4),
            ),
            SizedBox(height: 1.4.h),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.event_rounded, color: Hp.orange, size: 19.sp),
              title: Text(L.t('Week starts', 'بتبلش الأسبوع'),
                  style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              trailing: Text(_dayName(_start),
                  style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: _start,
                  firstDate: now,
                  lastDate: now.add(const Duration(days: 30)),
                );
                if (d != null) {
                  setState(() {
                    _start = d;
                    _pick.clear();
                  });
                }
              },
            ),
            Text(L.t('${_pick.length} of $need picked', 'اخترت ${_pick.length} من $need'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: _pick.length == need ? Hp.goodText : Hp.orangeText,
                )),
            SizedBox(height: 0.8.h),
            for (final d in _days) _dayRow(d, choices, need),
            SizedBox(height: 1.4.h),
            if (widget.vendor.deliveryEnabled && widget.vendor.pickupEnabled)
              Wrap(spacing: 2.w, children: [
                for (final f in const ['delivery', 'pickup'])
                  ChoiceChip(
                    label: Text(f == 'delivery' ? L.t('Delivery', 'توصيل') : L.t('Pickup', 'استلام')),
                    selected: _fulfillment == f,
                    selectedColor: Hp.orangeBg,
                    onSelected: (_) => setState(() => _fulfillment = f),
                  ),
              ]),
            if (_fulfillment == 'delivery')
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: TextField(
                  controller: _address,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: L.t('Delivery address', 'عنوان التوصيل'),
                    filled: true,
                    fillColor: Hp.fill,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              )
            else
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Text(
                  L.t('Pick up from: ${widget.vendor.pickupAddress}', 'الاستلام من: ${widget.vendor.pickupAddress}'),
                  style: TextStyle(fontSize: 14.sp, color: Hp.inkSoft),
                ),
              ),
            if (matches.isNotEmpty)
              Container(
                margin: EdgeInsets.only(top: 1.4.h),
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Hp.dangerBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Hp.danger, width: 1.6),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    L.t('Allergy warning: ${matches.join('، ')} is in your picks',
                        'تنبيه حساسية: ${matches.join('، ')} موجود باختياراتك'),
                    style: TextStyle(fontSize: 14.sp, color: Hp.danger, fontWeight: FontWeight.w900),
                  ),
                  CheckboxListTile(
                    value: _allergyOk,
                    onChanged: (v) => setState(() => _allergyOk = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    activeColor: Hp.danger,
                    title: Text(L.t('I understand and want to continue', 'فاهم وبدي أكمل'),
                        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                  ),
                ]),
              ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Text(_error!, style: TextStyle(fontSize: 14.sp, color: Hp.danger, fontWeight: FontWeight.w800)),
              ),
            SizedBox(height: 2.h),
            SizedBox(
              height: 6.4.h,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Hp.orange,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                ),
                onPressed: canSend ? () => _place(choices) : null,
                child: Text(
                  _sending
                      ? L.t('Sending…', 'جاري الإرسال…')
                      : L.t('Order the week · ${widget.bundle.price.toStringAsFixed(2)} JD',
                          'اطلب الأسبوع · ${widget.bundle.price.toStringAsFixed(2)} د.أ'),
                  style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.onOrange),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayRow(DateTime d, List<VendorProduct> choices, int need) {
    final key = mealVendorDayKey(d);
    final picked = _pick[key];
    return Padding(
      padding: EdgeInsets.only(bottom: 0.8.h),
      child: Row(children: [
        SizedBox(
          width: 26.w,
          child: Text(_dayName(d),
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
        ),
        Expanded(
          child: DropdownButtonFormField<String>(
            // Keyed on the pick so a refused choice snaps back to what is
            // actually stored.
            key: ValueKey('$key-$picked'),
            initialValue: picked,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: picked == null ? Hp.fill : Hp.orangeBg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
            hint: Text(L.t('No meal', 'بدون'), style: TextStyle(fontSize: 13.5.sp, color: Hp.muted)),
            items: [
              DropdownMenuItem<String>(
                value: '',
                child: Text(L.t('No meal', 'بدون'), style: TextStyle(fontSize: 13.5.sp, color: Hp.muted)),
              ),
              for (final c in choices)
                DropdownMenuItem<String>(
                  value: c.id,
                  child: Text(c.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5.sp)),
                ),
            ],
            onChanged: (id) => setState(() {
              if (id == null || id.isEmpty) {
                _pick.remove(key);
              } else if (_pick.containsKey(key) || _pick.length < need) {
                _pick[key] = id;
              } else {
                _error = L.t('You already picked $need days — clear one first',
                    'اخترت $need أيام — شيل يوم أول');
              }
            }),
          ),
        ),
      ]),
    );
  }
}
