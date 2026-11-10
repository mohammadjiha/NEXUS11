part of '../meal_detail_screen.dart';

extension _MealDetailScreenStateNoteField on _MealDetailScreenState {
  /// "No onions." Attached to this dish, not to the order.
  ///
  /// An order can carry three dishes; a note at the bottom of the ticket does
  /// not say which one it is about. This one travels with the line — see
  /// MealOrderLine.note.
  ///
  /// Deliberately NOT where an allergy goes, and the hint says so: an allergy
  /// typed into a per-dish box is an allergy that gets missed on the dish it
  /// was not typed on. That lives on the profile and rides along with every
  /// order.
  Widget _noteField() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        L.t('Anything for the kitchen?', 'إشي للمطبخ؟'),
        style: TextStyle(
          fontSize: 15.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
        ),
      ),
      SizedBox(height: 1.h),
      TextField(
        controller: _note,
        maxLines: 2,
        cursorColor: Hp.orange,
        style: TextStyle(
          fontSize: 14.sp,
          fontWeight: FontWeight.w600,
          color: Hp.ink,
        ),
        decoration: InputDecoration(
          hintText: L.t(
            'e.g. no onions, extra spicy',
            'مثلاً: بدون بصل، زيادة حرّ',
          ),
          hintStyle: TextStyle(fontSize: 13.5.sp, color: Hp.faint),
          filled: true,
          fillColor: Hp.fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.5.w),
            borderSide: const BorderSide(color: Hp.orange, width: 1.5),
          ),
          contentPadding: EdgeInsets.all(3.w),
        ),
      ),
      SizedBox(height: 0.8.h),
      Row(
        children: [
          Icon(
            Icons.health_and_safety_outlined,
            size: 13.sp,
            color: Hp.muted,
          ),
          SizedBox(width: 1.5.w),
          Expanded(
            child: Text(
              L.t(
                'Allergies are saved on your profile and sent with '
                    'every order — you do not need to repeat them here.',
                'الحساسية محفوظة بحسابك وبتنبعت مع كل طلب — '
                    'ما بدّك تعيدها هون.',
              ),
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w500,
                color: Hp.muted,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _allergens() => _section(
    L.t('Allergens', 'مسبّبات الحساسية'),
    Container(
      width: double.infinity,
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Hp.dangerBg,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.danger.withValues(alpha: 0.2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 16.sp,
            color: Hp.danger,
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              product.allergens.join(L.t(', ', '، ')),
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w800,
                color: Hp.danger,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  // ── The kitchen ─────────────────────────────────────────────────────────

  Widget _kitchen(BuildContext context) => _section(
    L.t('The kitchen', 'المطبخ'),
    // No Container of its own: _card() already draws the white ground and
    // the border. Nesting one inside the other gave the kitchen a double
    // frame that nothing else on the screen had.
    SizedBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              VendorAvatar(
                name: vendor.name,
                vendorId: vendor.id,
                logoUrl: vendor.logoUrl,
                size: 14.w,
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      vendor.name,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                      ),
                    ),
                    if (vendor.description.trim().isNotEmpty) ...[
                      SizedBox(height: 0.3.h),
                      Text(
                        isolateLatinRuns(vendor.description),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w500,
                          color: Hp.muted,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (vendor.areas.isNotEmpty) ...[
            SizedBox(height: 1.6.h),
            _row(Icons.place_outlined, vendor.areas.join(L.t(', ', '، '))),
          ],
          if (vendor.minOrderAmount > 0)
            _row(
              Icons.shopping_bag_outlined,
              L.t(
                'Minimum order ${_MealDetailScreenState._money(vendor.minOrderAmount)} JD',
                'حد أدنى للطلب ${_MealDetailScreenState._money(vendor.minOrderAmount)} د.أ',
              ),
            ),
          if (normalizePhone(vendor.phone).length > 6) ...[
            SizedBox(height: 1.6.h),
            // Before ordering, not only after something goes wrong. A
            // question about an ingredient is cheaper to ask than a
            // cancelled order is to unwind.
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _call(context, vendor.phone),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.3.h),
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.phone_rounded,
                      size: 15.sp,
                      color: Hp.orangeText,
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      L.t('Call the kitchen', 'اتّصل بالمطبخ'),
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.orangeText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Future<void> _call(BuildContext context, String phone) async {
    final uri = Uri.parse('tel:${normalizePhone(phone)}');
    // Checked rather than assumed: a tablet with no dialler would otherwise
    // fail silently, leaving a tap that does nothing and says nothing.
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  // ── Order bar ───────────────────────────────────────────────────────────

  /// A lifted white sheet, like the workout screen's action bar: the order
  /// button on it, with the live total in its own navy capsule so the price
  /// reads as a number, not as the tail of a sentence.
  Widget _orderBar(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.vertical(top: Radius.circular(7.w)),
      boxShadow: [
        BoxShadow(
          color: Hp.ink.withValues(alpha: 0.10),
          blurRadius: 28,
          offset: const Offset(0, -8),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: 1.2.h),
      child: Padding(
        padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 0.4.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // A single meal can wait in the cart for the rest of the order;
            // a plan or a bundle is ordered on its own (see mealCartAccepts).
            if (mealCartAccepts(product)) ...[
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  final added = await addToMealCart(
                    context,
                    ref,
                    vendor: vendor,
                    product: product,
                    options: _chosen,
                    note: _note.text.trim(),
                  );
                  if (added && context.mounted) unawaited(Navigator.of(context).maybePop());
                },
                child: Container(
                  height: 6.h,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Hp.orange, width: 1.6),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_shopping_cart_rounded, size: 16.sp, color: Hp.orangeText),
                      SizedBox(width: 2.w),
                      Text(
                        L.t('Add to cart', 'أضف للسلة'),
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.orangeText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 1.h),
            ],
            GestureDetector(
          onTap: () => widget.onOrder(_chosen, _note.text.trim()),
          child: Container(
            height: 7.h,
            decoration: BoxDecoration(
              color: Hp.orange,
              borderRadius: BorderRadius.circular(99),
              boxShadow: Hp.orangeShadow,
            ),
            padding: EdgeInsetsDirectional.only(start: 6.w, end: 1.6.w),
            child: Row(
              children: [
                Icon(
                  Icons.shopping_bag_rounded,
                  size: 17.sp,
                  color: Hp.onOrange,
                ),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: Text(
                    L.t('Order now', 'اطلب الآن'),
                    style: TextStyle(
                      fontSize: 16.5.sp,
                      fontWeight: FontWeight.w900,
                      // Ink on brand: white on #F97316 is 2.80:1 and fails.
                      color: Hp.onOrange,
                    ),
                  ),
                ),
                Container(
                  height: 5.2.h,
                  padding: EdgeInsets.symmetric(horizontal: 4.w),
                  decoration: BoxDecoration(
                    color: Hp.ink,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${_MealDetailScreenState._money(_livePrice)} ${L.t('JD', 'د.أ')}',
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
          ],
        ),
      ),
    ),
  );

  // ── Shared bits ─────────────────────────────────────────────────────────

  Widget _section(String title, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: TextStyle(
          fontSize: 16.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
          letterSpacing: -0.3,
        ),
      ),
      SizedBox(height: 1.2.h),
      child,
    ],
  );

  Widget _row(IconData icon, String text) => Padding(
    padding: EdgeInsets.only(bottom: 1.h),
    child: Row(
      children: [
        Container(
          width: 8.w,
          height: 8.w,
          decoration: BoxDecoration(
            color: Hp.fill,
            borderRadius: BorderRadius.circular(2.5.w),
          ),
          child: Icon(icon, size: 14.sp, color: Hp.inkSoft),
        ),
        SizedBox(width: 2.8.w),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: Hp.ink,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}
