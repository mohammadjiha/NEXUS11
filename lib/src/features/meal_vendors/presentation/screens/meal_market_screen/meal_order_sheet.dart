part of '../meal_market_screen.dart';

/// WHY THIS TAKES TWO MODELS AND NOT A _MarketRow
/// ──────────────────────────────────────────────
/// It used to take the row, which put a library-private type in a public
/// widget's API — the analyzer's `library_private_types_in_public_api`, and a
/// fair complaint: a caller outside this file could see the class and could
/// not name its argument. _MarketRow exists to pair a listing with its kitchen
/// for the LIST; the sheet only ever wanted the two halves.
class MealOrderSheet extends ConsumerStatefulWidget {
  const MealOrderSheet({
    super.key,
    required this.product,
    required this.vendor,
    this.options = const [],
    this.itemNote = '',
    this.offer,
  });

  final VendorProduct product;
  final MealVendor vendor;

  /// Ordering a limited closing offer: its price, its remaining portions and
  /// its own delivery / pickup choice. The server re-checks all of it.
  final VendorOffer? offer;

  /// Chosen on the detail screen, carried through so the sheet prices and the
  /// order records exactly what the player ticked.
  final List<ProductOption> options;

  /// "No onions" — about this dish, not about the order. Kept separate from
  /// the delivery note below, which is about finding the door.
  final String itemNote;

  /// Opens the sheet from anywhere — the market list, the kitchen's page, or
  /// the detail screen. One entry point, so the commission maths and the
  /// disclosure about what the kitchen receives are never reimplemented by a
  /// second caller.
  ///
  /// There was a second entry taking a _MarketRow, kept "for compatibility"
  /// with the one call site inside this file. It put a library-private type
  /// on a public class — the analyzer's last remaining complaint — in
  /// exchange for saving two lines at that call site. Deleted rather than
  /// hidden: an API whose only user is the file that declares it is not an
  /// API.
  static Future<void> showFor(
    BuildContext context, {
    required VendorProduct product,
    required MealVendor vendor,
    List<ProductOption> options = const [],
    String note = '',
    VendorOffer? offer,
  }) {
    // A weekly bundle picks a dish per day — its own sheet.
    if (product.isBundle && offer == null) {
      return showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => MealBundleSheet(bundle: product, vendor: vendor),
      );
    }
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MealOrderSheet(
        product: product,
        vendor: vendor,
        options: options,
        itemNote: note,
        offer: offer,
      ),
    );
  }

  @override
  ConsumerState<MealOrderSheet> createState() => MealOrderSheetState();
}

class MealOrderSheetState extends ConsumerState<MealOrderSheet> {
  final _address = TextEditingController();
  final _note = TextEditingController();
  int _qty = 1;
  DateTime _start = DateTime.now().add(const Duration(days: 1));
  bool _sending = false;
  String? _error;

  /// 'delivery' or 'pickup' — whichever the kitchen offers; delivery first.
  late String _fulfillment = _canDeliver || !_canPickup ? 'delivery' : 'pickup';

  bool get _canDeliver =>
      widget.vendor.deliveryEnabled && (widget.offer?.deliveryEnabled ?? true);
  bool get _canPickup =>
      widget.vendor.pickupEnabled && (widget.offer?.pickupEnabled ?? true);
  double get _unitPrice => widget.offer?.price ?? widget.product.price;

  /// One unit as it is billed: the price plus the extras ticked on the dish
  /// screen. The button used to show the price alone while the order was
  /// written with the extras — two different totals for one confirmation.
  double get _unitWithOptions =>
      _unitPrice + widget.options.fold<double>(0, (s, o) => s + o.price);
  int get _maxQty => widget.offer == null ? 50 : widget.offer!.remaining.clamp(1, 50);

  /// The player's own allergy words that appear in this dish. Shown in red
  /// before ordering; the order cannot be sent until they confirm.
  bool _allergyOk = false;
  List<String> _allergyMatches() {
    final me = ref.watch(_meProvider).asData?.value;
    return mealAllergyMatches(me?.allergies ?? '', [widget.product]);
  }

  /// Why this can't be ordered right now (closed, past cutoff, full, sold
  /// out) — or null. The server makes the same checks in onMealOrderCreated
  /// and cancels anything that slips past this (two phones at once).
  String? _blocked() {
    final now = DateTime.now();
    final offer = widget.offer;
    if (offer != null) {
      // An offer runs on its own clock — until endsAt, even past last-order.
      if (!widget.vendor.isLive) {
        return L.t('This kitchen is not taking orders', 'المطبخ مش مستقبل طلبات');
      }
      if (!offer.liveAt(now)) return L.t('This offer has ended', 'العرض انتهى');
      return null;
    }
    final gate = widget.vendor.canOrderAt(now);
    if (!gate.ok) return L.t(gate.en, gate.ar);
    if (widget.product.soldOutOn(mealVendorDayKey(now))) {
      return L.t('Sold out today', 'خلصت الكمية لليوم');
    }
    // The kitchen's minimum — the server refuses below it too.
    final min = widget.vendor.minOrderAmount;
    if (min > 0 && _unitWithOptions * _qty + 0.0005 < min) {
      return L.t('Minimum order is ${_sheetMoney(min)} JD — add more',
          'الحد الأدنى للطلب ${_sheetMoney(min)} د.أ — زيد الكمية');
    }
    return null;
  }

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final total = _unitWithOptions * _qty;
    final matches = _allergyMatches();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 88.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 3.h),
          children: [
            Text(
              p.name,
              style: TextStyle(
                fontSize: 19.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
                letterSpacing: -0.5,
              ),
            ),
            Text(
              widget.vendor.name,
              style: TextStyle(fontSize: 14.sp, color: Hp.muted),
            ),
            if (p.ingredients.trim().isNotEmpty) ...[
              SizedBox(height: 1.4.h),
              Text(
                p.ingredients,
                style: TextStyle(
                  fontSize: 14.sp,
                  color: Hp.ink,
                  height: 1.5,
                ),
              ),
            ],
            SizedBox(height: 2.h),

            Row(
              children: [
                Text(
                  L.t('Quantity', 'الكمية'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.ink,
                  ),
                ),
                const Spacer(),
                _step(
                  Icons.remove_rounded,
                  () => setState(() => _qty = (_qty - 1).clamp(1, _maxQty)),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4.w),
                  child: Text(
                    '$_qty',
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                    ),
                  ),
                ),
                _step(
                  Icons.add_rounded,
                  () => setState(() => _qty = (_qty + 1).clamp(1, _maxQty)),
                ),
              ],
            ),
            SizedBox(height: 1.6.h),

            if (p.durationDays > 1) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _pickStart,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 1.6.h,
                  ),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.event_rounded,
                        size: 17.sp,
                        color: Hp.muted,
                      ),
                      SizedBox(width: 3.w),
                      Text(
                        L.t('Starts ${_fmt(_start)}', 'يبدأ ${_fmt(_start)}'),
                        style: TextStyle(
                          fontSize: 15.sp,
                          color: Hp.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 1.6.h),
            ],

            if (_canDeliver && _canPickup) ...[
              Row(
                children: [
                  for (final f in const ['delivery', 'pickup']) ...[
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _fulfillment = f),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                          decoration: BoxDecoration(
                            color: _fulfillment == f ? Hp.orangeBg : Hp.fill,
                            borderRadius: BorderRadius.circular(3.w),
                            border: Border.all(
                              color: _fulfillment == f ? Hp.orange : Colors.transparent,
                              width: 1.6,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                f == 'delivery'
                                    ? Icons.delivery_dining_rounded
                                    : Icons.storefront_rounded,
                                size: 16.sp,
                                color: _fulfillment == f ? Hp.orangeText : Hp.muted,
                              ),
                              SizedBox(width: 2.w),
                              Text(
                                f == 'delivery'
                                    ? L.t('Delivery', 'توصيل')
                                    : L.t('Pickup', 'استلام'),
                                style: TextStyle(
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w800,
                                  color: _fulfillment == f ? Hp.orangeText : Hp.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (f == 'delivery') SizedBox(width: 3.w),
                  ],
                ],
              ),
              SizedBox(height: 1.6.h),
            ],
            if (_fulfillment == 'delivery')
              _field(
                _address,
                L.t('Delivery address', 'عنوان التوصيل'),
                lines: 2,
              )
            else
              Container(
                margin: EdgeInsets.only(bottom: 1.4.h),
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.place_rounded, size: 16.sp, color: Hp.orangeText),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        L.t('Pick up from: ${widget.vendor.pickupAddress}',
                            'الاستلام من: ${widget.vendor.pickupAddress}'),
                        style: TextStyle(fontSize: 14.sp, color: Hp.ink, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.vendor.prepMinutes > 0)
              Padding(
                padding: EdgeInsets.only(bottom: 1.4.h),
                child: Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 15.sp, color: Hp.muted),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Ready in about ${widget.vendor.prepMinutes} min',
                          'بيجهز خلال حوالي ${widget.vendor.prepMinutes} دقيقة'),
                      style: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
                    ),
                  ],
                ),
              ),
            _field(
              _note,
              L.t('Note for the kitchen (optional)', 'ملاحظة للمطبخ (اختياري)'),
            ),

            // Said before they confirm, not buried in terms. The kitchen is a
            // company outside the gym, and a member should know what reaches
            // it before their home address does.
            Container(
              padding: EdgeInsets.all(3.5.w),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 16.sp,
                    color: Hp.muted,
                  ),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text(
                      L.t(
                        'The kitchen sees your name, phone and address — '
                            'nothing else from your account.',
                        'المطبخ بيشوف اسمك ورقمك وعنوانك — ولا شي غير هيك من حسابك.',
                      ),
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        color: Hp.muted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),

            if (matches.isNotEmpty) ...[
              SizedBox(height: 1.2.h),
              Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Hp.dangerBg,
                  borderRadius: BorderRadius.circular(3.w),
                  border: Border.all(color: Hp.danger, width: 1.6),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, size: 18.sp, color: Hp.danger),
                        SizedBox(width: 2.w),
                        Expanded(
                          child: Text(
                            L.t('Allergy warning', 'تنبيه حساسية'),
                            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Hp.danger),
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      L.t('This dish contains or mentions: ${matches.join('، ')} — which is on your allergy list.',
                          'هالصنف فيه أو مذكور فيه: ${matches.join('، ')} — وهاد موجود بقائمة حساسيتك.'),
                      style: TextStyle(fontSize: 14.sp, color: Hp.danger, height: 1.45, fontWeight: FontWeight.w700),
                    ),
                    CheckboxListTile(
                      value: _allergyOk,
                      onChanged: (v) => setState(() => _allergyOk = v ?? false),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      activeColor: Hp.danger,
                      title: Text(
                        L.t('I understand and want to continue', 'فاهم وبدي أكمل'),
                        style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.ink),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_blocked() case final why?) ...[
              SizedBox(height: 1.2.h),
              Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: Hp.warnBg,
                  borderRadius: BorderRadius.circular(3.w),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 16.sp, color: Hp.warn),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        why,
                        style: TextStyle(fontSize: 14.sp, color: Hp.warn, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (_error != null) ...[
              SizedBox(height: 1.2.h),
              Text(
                _error!,
                style: TextStyle(fontSize: 14.sp, color: Hp.danger),
              ),
            ],

            SizedBox(height: 2.h),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _sending || _blocked() != null || (matches.isNotEmpty && !_allergyOk)
                  ? null
                  : _place,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 1.9.h),
                decoration: BoxDecoration(
                  color: _sending ? Hp.faint : Hp.orange,
                  borderRadius: BorderRadius.circular(99),
                ),
                alignment: Alignment.center,
                child: Text(
                  // Rounded to one place, not to a whole dinar: a 4.5 JD
                  // dish read "5 JD" on the button that confirms the price.
                  _sending
                      ? L.t('Sending…', 'جاري الإرسال…')
                      : L.t(
                          'Order · ${_sheetMoney(total)} JD',
                          'اطلب · ${_sheetMoney(total)} د.أ',
                        ),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    // White on indigo (6.3:1).
                    color: _sending ? Hp.inkSoft : Hp.onOrange,
                  ),
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              _fulfillment == 'pickup'
                  ? L.t('Cash on pickup', 'نقداً عند الاستلام')
                  : L.t('Cash on delivery', 'نقداً عند التوصيل'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
            ),
          ],
        ),
      ),
    );
  }

  static String _sheetMoney(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);

  Future<void> _pickStart() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _start,
      firstDate: now,
      lastDate: now.add(const Duration(days: 120)),
    );
    if (picked != null) setState(() => _start = picked);
  }

  Future<void> _place() async {
    final me = ref.read(_meProvider).asData?.value;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final address = _address.text.trim();

    if (uid == null || me == null) {
      setState(() => _error = L.t('Please sign in again', 'سجّل دخولك مجدداً'));
      return;
    }
    if (_blocked() case final why?) {
      setState(() => _error = why);
      return;
    }
    final pickup = _fulfillment == 'pickup';
    if (!pickup && address.isEmpty) {
      setState(
        () =>
            _error = L.t('Delivery address is required', 'عنوان التوصيل مطلوب'),
      );
      return;
    }
    // The kitchen cannot look a phone up — the order is all it gets — so an
    // order without one is an order nobody can deliver.
    final phone = (me.phone ?? '').trim();
    if (phone.isEmpty) {
      setState(
        () => _error = L.t(
          'Add a phone number to your profile first',
          'ضيف رقم هاتف لحسابك أولاً',
        ),
      );
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });

    final p = widget.product;
    // One line, because this sheet orders one listing directly. The cart
    // builds its own lines and calls the same writer — the order document
    // does not know or care which path filled it.
    final line = MealOrderLine(
      productId: p.id,
      productName: p.name,
      productImage: p.images.isNotEmpty ? p.images.first : '',
      kind: p.kind,
      durationDays: p.durationDays,
      calories: p.calories,
      unitPrice: _unitPrice,
      quantity: _qty,
      options: widget.options,
      note: widget.itemNote,
    );
    final total = line.lineTotal;
    final order = MealOrder(
      id: '',
      vendorId: p.vendorId,
      uid: uid,
      playerName: [
        me.firstName,
        me.lastName,
      ].where((s) => (s ?? '').trim().isNotEmpty).join(' ').trim(),
      phone: phone,
      address: pickup
          ? L.t('Pickup: ${widget.vendor.pickupAddress}',
              'استلام: ${widget.vendor.pickupAddress}')
          : address,
      fulfillment: _fulfillment,
      paymentMethod: 'cash',
      offerId: widget.offer?.id ?? '',
      allergyMatches: mealAllergyMatches(me.allergies, [widget.product]),
      note: _note.text.trim(),
      // Copied from the profile, not asked for again. An allergy re-typed per
      // order is an allergy that is right every time except the once somebody
      // is in a hurry — and that once is the whole point of asking.
      allergies: (me.allergies).trim(),
      lines: [line],
      totalAmount: total,
      // Frozen from the vendor's current rate. Read here, at the moment of
      // sale, so renegotiating it later cannot restate this order's books.
      commission: total * widget.vendor.commissionPercent / 100,
      status: MealOrderStatus.placed,
      startDate: p.durationDays > 1 ? _start : null,
    );

    try {
      await FirebaseFirestore.instance
          .collection('mealOrders')
          .add(order.toMap());
      if (mounted) {
        Navigator.pop(context);
        AppSnackbar.success(
          context,
          L.t('Order sent to the kitchen', 'وصل الطلب للمطبخ'),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _sending = false;
          _error = L.t('Could not send the order', 'تعذّر إرسال الطلب');
        });
      }
    }
  }

  Widget _step(IconData icon, VoidCallback onTap) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      width: 9.w,
      height: 9.w,
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(2.4.w),
      ),
      child: Icon(icon, size: 16.sp, color: Hp.ink),
    ),
  );

  Widget _field(TextEditingController c, String label, {int lines = 1}) =>
      Padding(
        padding: EdgeInsets.only(bottom: 1.6.h),
        child: TextField(
          controller: c,
          maxLines: lines,
          style: TextStyle(fontSize: 15.sp, color: Hp.ink),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: TextStyle(fontSize: 14.sp, color: Hp.muted),
            filled: true,
            fillColor: Hp.fill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(3.w),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      );

  static String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

// ── Data ────────────────────────────────────────────────────────────────────
