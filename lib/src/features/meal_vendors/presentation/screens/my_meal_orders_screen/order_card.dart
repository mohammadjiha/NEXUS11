part of '../my_meal_orders_screen.dart';

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});

  final MealOrder order;

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  order.summaryFor(isAr),
                  style: TextStyle(
                    fontSize: 15.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              _chip(order.status.labelFor(isAr), _statusColour(order.status)),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text(
            '${order.itemCount} ${isAr ? 'صنف' : 'items'} · '
            '${order.totalAmount.toStringAsFixed(2)} ${isAr ? 'د.أ' : 'JD'}',
            style: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
          ),

          // Ready for pickup — the one state the player has to act on.
          if (order.isPickup && order.status == MealOrderStatus.ready)
            _infoBlock(
              Icons.storefront_rounded,
              Hp.good,
              isAr ? 'طلبك جاهز — تفضّل استلمه من المطبخ' : 'Your order is ready — pick it up',
              order.address,
            )
          else if (order.isPickup &&
              order.status != MealOrderStatus.cancelled &&
              order.status != MealOrderStatus.delivered)
            _infoBlock(
              Icons.storefront_rounded,
              Hp.muted,
              isAr ? 'استلام من المطبخ · نقداً' : 'Pickup · cash',
              order.address,
            ),

          // Refused by the system (closed, full, sold out) or cancelled by
          // the kitchen with a reason — said, not left as a bare «ملغي».
          if (order.status == MealOrderStatus.cancelled &&
              order.cancelReason.trim().isNotEmpty)
            _infoBlock(
              Icons.info_outline_rounded,
              Hp.danger,
              isAr ? 'سبب الإلغاء' : 'Why it was cancelled',
              order.cancelReasonText(isAr),
            ),

          // The delivery hand-off, in whichever of its three states this
          // order happens to be.
          if (order.isBundle &&
              order.status != MealOrderStatus.cancelled &&
              order.status != MealOrderStatus.delivered)
            _BundleBlock(order: order),
          if (order.playerCanConfirm) _ConfirmBlock(order: order),
          if (order.receipt == MealReceipt.disputed) _disputeBlock(isAr),
          if (order.playerCanRate) _RateBlock(order: order),
          if (order.rating > 0) _ratedBlock(isAr),

          if (order.status.playerCanCancel) ...[
            SizedBox(height: 1.4.h),
            _CancelButton(order: order),
          ],
        ],
      ),
    );
  }

  Widget _disputeBlock(bool isAr) => Container(
    margin: EdgeInsets.only(top: 1.4.h),
    padding: EdgeInsets.all(3.w),
    decoration: BoxDecoration(
      color: Hp.danger.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(2.6.w),
    ),
    child: Row(
      children: [
        Icon(Icons.flag_rounded, size: 15.sp, color: Hp.danger),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(
            isAr
                ? 'بلّغت إنه ما وصل. المطبخ والإدارة شافوا البلاغ.'
                : 'You reported this as not delivered. The kitchen and '
                      'the admin have been notified.',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: Hp.danger,
              height: 1.4,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _ratedBlock(bool isAr) => Padding(
    padding: EdgeInsets.only(top: 1.4.h),
    child: Row(
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= order.rating ? Icons.star_rounded : Icons.star_outline_rounded,
            size: 15.sp,
            color: Hp.orange,
          ),
        SizedBox(width: 2.w),
        Text(
          isAr ? 'تقييمك' : 'Your rating',
          style: TextStyle(fontSize: 13.sp, color: Hp.muted),
        ),
      ],
    ),
  );

  static Widget _chip(String text, Color c) => Container(
    padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.4.h),
    decoration: BoxDecoration(
      color: c.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(10.w),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5.sp,
        fontWeight: FontWeight.w800,
        color: c,
      ),
    ),
  );

  Widget _infoBlock(IconData icon, Color colour, String title, String detail) =>
      Container(
        margin: EdgeInsets.only(top: 1.4.h),
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: colour.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16.sp, color: colour),
            SizedBox(width: 2.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
                  if (detail.trim().isNotEmpty)
                    Text(detail,
                        style: TextStyle(fontSize: 13.5.sp, color: Hp.muted, height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      );

  static Color _statusColour(MealOrderStatus s) => switch (s) {
    MealOrderStatus.placed => Hp.orange,
    MealOrderStatus.ready => Hp.good,
    MealOrderStatus.delivered => Hp.good,
    MealOrderStatus.cancelled => Hp.danger,
    _ => Hp.muted,
  };
}

// ── "Did it arrive?" ────────────────────────────────────────────────────────

/// The two buttons the notification exists to deliver the player to.
///
/// Both are deliberately the same size and weight. Making "yes" the large
/// filled button and "no" a small grey link would be a thumb on the scale in
/// favour of the kitchen, on the one question the whole hand-off exists to
/// ask honestly.
class _ConfirmBlock extends ConsumerStatefulWidget {
  const _ConfirmBlock({required this.order});

  final MealOrder order;

  @override
  ConsumerState<_ConfirmBlock> createState() => _ConfirmBlockState();
}

class _ConfirmBlockState extends ConsumerState<_ConfirmBlock> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    return Container(
      margin: EdgeInsets.only(top: 1.6.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Hp.orange.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(2.8.w),
        border: Border.all(color: Hp.orange.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAr
                ? 'المطبخ قال إنه وصّل طلبك'
                : 'The kitchen says this was delivered',
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            isAr
                ? 'إذا ما أكّدت خلال ٢٤ ساعة، رح نعتبره وصل.'
                : 'If you do not answer within 24 hours we will treat it as '
                      'delivered.',
            style: TextStyle(
              fontSize: 13.sp,
              color: Hp.muted,
              height: 1.4,
            ),
          ),
          SizedBox(height: 1.4.h),
          if (_busy)
            Center(
              child: SizedBox(
                width: 5.w,
                height: 5.w,
                child: const CircularProgressIndicator(strokeWidth: 2.4),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _btn(
                    label: isAr ? 'استلمته' : 'Received it',
                    bg: Hp.good,
                    fg: Colors.white,
                    onTap: _confirm,
                  ),
                ),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: _btn(
                    label: isAr ? 'ما وصلني' : 'Never arrived',
                    bg: Colors.white,
                    fg: Hp.danger,
                    border: Hp.danger,
                    onTap: _dispute,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _btn({
    required String label,
    required Color bg,
    required Color fg,
    Color? border,
    required VoidCallback onTap,
  }) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.symmetric(vertical: 1.3.h),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(2.6.w),
        border: border == null ? null : Border.all(color: border, width: 1.4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13.5.sp,
          fontWeight: FontWeight.w900,
          color: fg,
        ),
      ),
    ),
  );

  Future<void> _confirm() => _write({
    'receipt': MealReceipt.confirmed.id,
    'receiptAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  });

  /// A complaint with no sentence in it is a complaint nobody can act on, so
  /// the note is asked for before the write — but not required. Someone who
  /// wants to report and say nothing must still be able to report.
  Future<void> _dispute() async {
    final note = await showDialog<String>(
      context: context,
      builder: (_) => const _DisputeDialog(),
    );
    if (note == null) return; // cancelled — not the same as an empty note
    await _write({
      'receipt': MealReceipt.disputed.id,
      'receiptAt': FieldValue.serverTimestamp(),
      if (note.trim().isNotEmpty) 'disputeNote': note.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _write(Map<String, dynamic> data) async {
    setState(() => _busy = true);
    try {
      await ref.read(mealVendorRepositoryProvider).updateOrder(widget.order.id, data);
      // No setState on success: the stream rebuilds this card from the new
      // document, and this widget is gone by then.
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      AppSnackbar.error(
        context,
        L.t('Could not save your answer', 'تعذّر حفظ ردّك'),
      );
    }
  }
}

class _DisputeDialog extends StatefulWidget {
  const _DisputeDialog();

  @override
  State<_DisputeDialog> createState() => _DisputeDialogState();
}

class _DisputeDialogState extends State<_DisputeDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
      title: Text(
        isAr ? 'شو صار؟' : 'What happened?',
        style: TextStyle(
          fontSize: 16.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
        ),
      ),
      content: TextField(
        controller: _c,
        maxLines: 3,
        maxLength: 300,
        style: TextStyle(fontSize: 14.sp, color: Hp.ink),
        decoration: InputDecoration(
          hintText: isAr
              ? 'اختياري — وصف قصير يساعد الإدارة'
              : 'Optional — a short note helps the admin',
          hintStyle: TextStyle(fontSize: 13.5.sp, color: Hp.muted),
          filled: true,
          fillColor: Hp.fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(2.6.w),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            isAr ? 'رجوع' : 'Back',
            style: TextStyle(fontSize: 14.sp, color: Hp.muted),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _c.text),
          child: Text(
            isAr ? 'أرسل البلاغ' : 'Report',
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: Hp.danger,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Rating ──────────────────────────────────────────────────────────────────

/// Five stars for the KITCHEN, offered only once an order is confirmed.
///
/// A disputed order never reaches here — see MealOrder.playerCanRate. A
/// one-star review is a weaker signal than an open complaint, and letting the
/// dispute become a rating would let the kitchen average the complaint away.
class _RateBlock extends ConsumerStatefulWidget {
  const _RateBlock({required this.order});

  final MealOrder order;

  @override
  ConsumerState<_RateBlock> createState() => _RateBlockState();
}
