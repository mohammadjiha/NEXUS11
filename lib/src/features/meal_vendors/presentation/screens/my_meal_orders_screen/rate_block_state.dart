part of '../my_meal_orders_screen.dart';

class _RateBlockState extends ConsumerState<_RateBlock> {
  int _stars = 0;
  bool _busy = false;
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    return Padding(
      padding: EdgeInsets.only(top: 1.6.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr ? 'كيف كان المطبخ؟' : 'How was the kitchen?',
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.8.h),
          Row(
            children: [
              for (var i = 1; i <= 5; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _busy ? null : () => setState(() => _stars = i),
                  child: Padding(
                    padding: EdgeInsets.only(right: 1.2.w),
                    child: Icon(
                      i <= _stars
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 24.sp,
                      color: i <= _stars
                          ? Hp.orange
                          : Hp.muted,
                    ),
                  ),
                ),
            ],
          ),
          // The comment box and the send button appear only once a star is
          // picked. Showing an empty text field next to zero stars invites
          // somebody to write a paragraph and then find they cannot send it.
          if (_stars > 0) ...[
            SizedBox(height: 1.2.h),
            TextField(
              controller: _c,
              maxLines: 2,
              maxLength: 300,
              style: TextStyle(fontSize: 13.5.sp, color: Hp.ink),
              decoration: InputDecoration(
                hintText: isAr ? 'تعليق (اختياري)' : 'Comment (optional)',
                hintStyle: TextStyle(
                  fontSize: 13.5.sp,
                  color: Hp.muted,
                ),
                filled: true,
                fillColor: Hp.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.6.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 0.6.h),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _busy ? null : _send,
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 1.3.h),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Hp.orange,
                  borderRadius: BorderRadius.circular(2.6.w),
                ),
                child: _busy
                    ? SizedBox(
                        width: 4.w,
                        height: 4.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.2,
                          valueColor: AlwaysStoppedAnimation(Colors.white),
                        ),
                      )
                    : Text(
                        isAr ? 'أرسل التقييم' : 'Submit rating',
                        style: TextStyle(
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w900,
                          // Ink on brand, not white: white on #F97316 is
                          // 2.80:1 and fails; ink on it is 6.93:1.
                          color: Hp.ink,
                        ),
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _send() async {
    if (_stars < 1 || _stars > 5) return;
    setState(() => _busy = true);
    try {
      await ref.read(mealVendorRepositoryProvider).updateOrder(widget.order.id, {
            'rating': _stars,
            if (_c.text.trim().isNotEmpty) 'ratingComment': _c.text.trim(),
            'ratedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
      // The kitchen's average is NOT touched from here. onMealRated
      // (functions/meal_orders.js) increments ratingSum and ratingCount — a player
      // has no write access to a vendor document, and granting one so the app
      // could bump a counter would let any signed-in user rewrite any
      // kitchen's name and commission rate.
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.error(
        context,
        L.t('Could not send your rating', 'تعذّر إرسال التقييم'),
      );
    }
  }
}

// ── Cancel ──────────────────────────────────────────────────────────────────

/// Offered only while the order is still 'placed'.
///
/// This button is the reason to notice that the screen was missing: the rule
/// permitting it, and MealOrderStatus.playerCanCancel describing when, both
/// shipped long before anywhere existed to press it.
class _CancelButton extends ConsumerWidget {
  const _CancelButton({required this.order});

  final MealOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAr = L.isAr;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4.w),
            ),
            title: Text(
              isAr ? 'إلغاء الطلب؟' : 'Cancel this order?',
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(isAr ? 'تراجع' : 'Keep it'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(
                  isAr ? 'ألغِ' : 'Cancel it',
                  style: const TextStyle(
                    color: Hp.danger,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        );
        if (ok != true) return;
        try {
          await ref.read(mealVendorRepositoryProvider).updateOrder(order.id, {
                // Exactly the two keys the rule allows — see firestore.rules,
                // where the player's cancel clause is now an allowlist.
                'status': MealOrderStatus.cancelled.id,
                'updatedAt': FieldValue.serverTimestamp(),
              });
        } catch (e) {
          if (!context.mounted) return;
          AppSnackbar.error(context, L.t('Could not cancel', 'تعذّر الإلغاء'));
        }
      },
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.2.h),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2.6.w),
          border: Border.all(color: Hp.line),
        ),
        child: Text(
          isAr ? 'إلغاء الطلب' : 'Cancel order',
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
            color: Hp.danger,
          ),
        ),
      ),
    );
  }
}

// ── Data ────────────────────────────────────────────────────────────────────

/// This player's orders, newest first.
///
/// uid + createdAt is an index that already exists in firestore.indexes.json —
/// checked rather than assumed, because a missing composite index fails the
/// query outright and this screen would show its error state forever.
final myMealOrdersProvider = StreamProvider.autoDispose<List<MealOrder>>((ref) {
  final uid = ref.read(authRepositoryProvider).currentUser?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(mealVendorRepositoryProvider).watchPlayerOrders(uid);
});


// ── Weekly bundle: the days, with swap and skip ─────────────────────────────

final _bundleVendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return ref.watch(mealVendorRepositoryProvider).watchVendor(vid);
});

/// Each day of the bundle: its dish, handed over / skipped / coming. A coming
/// day can be swapped for another dish or skipped (and un-skipped) until that
/// day's last-order time. The rules allow the player exactly this: the same
/// days, only `schedule` changed.
class _BundleBlock extends ConsumerStatefulWidget {
  const _BundleBlock({required this.order});
  final MealOrder order;

  @override
  ConsumerState<_BundleBlock> createState() => _BundleBlockState();
}

class _BundleBlockState extends ConsumerState<_BundleBlock> {
  bool _busy = false;

  bool _editable(MealBundleDay d, MealVendor? v) {
    if (widget.order.daysDone.contains(d.date)) return false;
    final today = mealVendorDayKey(DateTime.now());
    if (d.date.compareTo(today) > 0) return true;
    if (d.date != today) return false;
    final last = v == null
        ? null
        : mealVendorMinutes(v.cutoffTime.isNotEmpty ? v.cutoffTime : v.closeTime);
    final now = DateTime.now();
    return last == null || now.hour * 60 + now.minute < last;
  }

  Future<void> _write(List<MealBundleDay> days) async {
    setState(() => _busy = true);
    try {
      await ref.read(mealVendorRepositoryProvider).updateOrder(widget.order.id, {
        'schedule': days.map((d) => d.toMap()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.my_meal_orders_screen');
      if (mounted) AppSnackbar.error(context, L.isAr ? 'ما انحفظ التعديل' : 'Could not save');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _swap(int i, List<VendorProduct> choices) async {
    final picked = await showModalBottomSheet<VendorProduct>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final c in choices)
            ListTile(
              title: Text(c.name, style: TextStyle(fontSize: 15.sp)),
              subtitle: Text('${c.calories} ${L.isAr ? 'سعرة' : 'kcal'}'),
              onTap: () => Navigator.pop(ctx, c),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    final days = [...widget.order.schedule];
    days[i] = days[i].copyWith(productId: picked.id, productName: picked.name, skipped: false);
    await _write(days);
  }

  Future<void> _toggleSkip(int i) async {
    final days = [...widget.order.schedule];
    days[i] = days[i].copyWith(skipped: !days[i].skipped);
    await _write(days);
  }

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    final v = ref.watch(_bundleVendorProvider(widget.order.vendorId)).asData?.value;
    final menu = ref.watch(vendorMenuProvider(widget.order.vendorId)).asData?.value ?? const [];
    final choices = menu.where((p) => !p.isBundle && p.durationDays <= 1).toList();
    return Container(
      margin: EdgeInsets.only(top: 1.4.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(isAr ? 'أيام الباقة' : 'Bundle days',
            style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
        SizedBox(height: 0.6.h),
        for (final (i, d) in widget.order.schedule.indexed)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 0.4.h),
            child: Row(children: [
              SizedBox(
                width: 20.w,
                child: Text(d.date.substring(5),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
              ),
              Expanded(
                child: Text(
                  widget.order.daysDone.contains(d.date)
                      ? '✓ ${d.productName}'
                      : (d.skipped ? (isAr ? 'موقوف' : 'Skipped') : d.productName),
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    color: d.skipped ? Hp.muted : Hp.ink,
                    decoration: d.skipped ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (_editable(d, v)) ...[
                if (!d.skipped)
                  TextButton(
                    onPressed: _busy || choices.isEmpty ? null : () => _swap(i, choices),
                    child: Text(isAr ? 'بدّل' : 'Swap', style: TextStyle(fontSize: 13.sp)),
                  ),
                TextButton(
                  onPressed: _busy ? null : () => _toggleSkip(i),
                  child: Text(
                    d.skipped ? (isAr ? 'رجّعه' : 'Resume') : (isAr ? 'أوقف' : 'Skip'),
                    style: TextStyle(fontSize: 13.sp, color: d.skipped ? Hp.good : Hp.danger),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );
  }
}
