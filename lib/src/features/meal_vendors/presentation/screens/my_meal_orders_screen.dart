import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../domain/models/meal_vendor_models.dart';
import 'vendor_storefront_screen.dart' show vendorMenuProvider;

/// Everything this player has ordered, and the one screen where they answer
/// for it.
///
/// WHY THIS SCREEN HAD TO EXIST BEFORE THE REST OF THE FEATURE COULD
/// ─────────────────────────────────────────────────────────────────
/// Until now a player placed an order and it vanished. There was no list, no
/// status, and no cancel button — even though firestore.rules had allowed a
/// cancel from the start and MealOrderStatus.playerCanCancel existed to
/// describe when. Half the order lifecycle was implemented on the kitchen's
/// side and had no counterpart anywhere.
///
/// The delivery hand-off is what forced the issue: a notification that asks
/// "did your order arrive?" has to open something, and the answer has to be
/// two buttons the player can actually press.
class MyMealOrdersScreen extends ConsumerWidget {
  const MyMealOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(myMealOrdersProvider);

    return Scaffold(
      backgroundColor: NexusPalette.fill,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        title: Text(
          L.t('My orders', 'طلباتي'),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w900,
            color: NexusPalette.ink,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: orders.when(
        loading: () => const SkeletonListPage(count: 4),
        error: (_, _) => _empty(
          Icons.error_outline_rounded,
          L.t('Could not load your orders', 'تعذّر تحميل طلباتك'),
        ),
        data: (list) {
          if (list.isEmpty) {
            return _empty(
              Icons.receipt_long_rounded,
              L.t('You have not ordered anything yet', 'ما طلبت شي لحد الآن'),
            );
          }
          return ListView.builder(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 6.h),
            itemCount: list.length,
            itemBuilder: (_, i) => _OrderCard(order: list[i]),
          );
        },
      ),
    );
  }

  Widget _empty(IconData icon, String text) => Center(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 10.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 34.sp, color: NexusPalette.muted),
          SizedBox(height: 2.h),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: NexusPalette.muted,
            ),
          ),
        ],
      ),
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────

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
                    color: NexusPalette.ink,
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
            style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
          ),

          // Ready for pickup — the one state the player has to act on.
          if (order.isPickup && order.status == MealOrderStatus.ready)
            _infoBlock(
              Icons.storefront_rounded,
              NexusPalette.good,
              isAr ? 'طلبك جاهز — تفضّل استلمه من المطبخ' : 'Your order is ready — pick it up',
              order.address,
            )
          else if (order.isPickup &&
              order.status != MealOrderStatus.cancelled &&
              order.status != MealOrderStatus.delivered)
            _infoBlock(
              Icons.storefront_rounded,
              NexusPalette.muted,
              isAr ? 'استلام من المطبخ · نقداً' : 'Pickup · cash',
              order.address,
            ),

          // Refused by the system (closed, full, sold out) or cancelled by
          // the kitchen with a reason — said, not left as a bare «ملغي».
          if (order.status == MealOrderStatus.cancelled &&
              order.cancelReason.trim().isNotEmpty)
            _infoBlock(
              Icons.info_outline_rounded,
              NexusPalette.bad,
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
      color: NexusPalette.bad.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(2.6.w),
    ),
    child: Row(
      children: [
        Icon(Icons.flag_rounded, size: 15.sp, color: NexusPalette.bad),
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
              color: NexusPalette.bad,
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
            color: NexusPalette.brand,
          ),
        SizedBox(width: 2.w),
        Text(
          isAr ? 'تقييمك' : 'Your rating',
          style: TextStyle(fontSize: 13.sp, color: NexusPalette.muted),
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
                          fontSize: 14.sp, fontWeight: FontWeight.w900, color: NexusPalette.ink)),
                  if (detail.trim().isNotEmpty)
                    Text(detail,
                        style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted, height: 1.4)),
                ],
              ),
            ),
          ],
        ),
      );

  static Color _statusColour(MealOrderStatus s) => switch (s) {
    MealOrderStatus.placed => NexusPalette.brand,
    MealOrderStatus.ready => NexusPalette.good,
    MealOrderStatus.delivered => NexusPalette.good,
    MealOrderStatus.cancelled => NexusPalette.bad,
    _ => NexusPalette.muted,
  };
}

// ── "Did it arrive?" ────────────────────────────────────────────────────────

/// The two buttons the notification exists to deliver the player to.
///
/// Both are deliberately the same size and weight. Making "yes" the large
/// filled button and "no" a small grey link would be a thumb on the scale in
/// favour of the kitchen, on the one question the whole hand-off exists to
/// ask honestly.
class _ConfirmBlock extends StatefulWidget {
  const _ConfirmBlock({required this.order});

  final MealOrder order;

  @override
  State<_ConfirmBlock> createState() => _ConfirmBlockState();
}

class _ConfirmBlockState extends State<_ConfirmBlock> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final isAr = L.isAr;
    return Container(
      margin: EdgeInsets.only(top: 1.6.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: NexusPalette.brand.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(2.8.w),
        border: Border.all(color: NexusPalette.brand.withValues(alpha: 0.25)),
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
              color: NexusPalette.ink,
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
              color: NexusPalette.muted,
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
                    bg: NexusPalette.good,
                    fg: Colors.white,
                    onTap: _confirm,
                  ),
                ),
                SizedBox(width: 2.5.w),
                Expanded(
                  child: _btn(
                    label: isAr ? 'ما وصلني' : 'Never arrived',
                    bg: Colors.white,
                    fg: NexusPalette.bad,
                    border: NexusPalette.bad,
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
      await FirebaseFirestore.instance
          .collection('mealOrders')
          .doc(widget.order.id)
          .update(data);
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
          color: NexusPalette.ink,
        ),
      ),
      content: TextField(
        controller: _c,
        maxLines: 3,
        maxLength: 300,
        style: TextStyle(fontSize: 14.sp, color: NexusPalette.ink),
        decoration: InputDecoration(
          hintText: isAr
              ? 'اختياري — وصف قصير يساعد الإدارة'
              : 'Optional — a short note helps the admin',
          hintStyle: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
          filled: true,
          fillColor: NexusPalette.fill,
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
            style: TextStyle(fontSize: 14.sp, color: NexusPalette.muted),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _c.text),
          child: Text(
            isAr ? 'أرسل البلاغ' : 'Report',
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.bad,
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
class _RateBlock extends StatefulWidget {
  const _RateBlock({required this.order});

  final MealOrder order;

  @override
  State<_RateBlock> createState() => _RateBlockState();
}

class _RateBlockState extends State<_RateBlock> {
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
              color: NexusPalette.ink,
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
                          ? NexusPalette.brand
                          : NexusPalette.muted,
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
              style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.ink),
              decoration: InputDecoration(
                hintText: isAr ? 'تعليق (اختياري)' : 'Comment (optional)',
                hintStyle: TextStyle(
                  fontSize: 13.5.sp,
                  color: NexusPalette.muted,
                ),
                filled: true,
                fillColor: NexusPalette.fill,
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
                  color: NexusPalette.brand,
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
                          color: NexusPalette.ink,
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
      await FirebaseFirestore.instance
          .collection('mealOrders')
          .doc(widget.order.id)
          .update({
            'rating': _stars,
            if (_c.text.trim().isNotEmpty) 'ratingComment': _c.text.trim(),
            'ratedAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
      // The kitchen's average is NOT touched from here. onMealRated
      // (functions/index.js) increments ratingSum and ratingCount — a player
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
class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.order});

  final MealOrder order;

  @override
  Widget build(BuildContext context) {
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
                color: NexusPalette.ink,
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
                    color: NexusPalette.bad,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        );
        if (ok != true) return;
        try {
          await FirebaseFirestore.instance
              .collection('mealOrders')
              .doc(order.id)
              .update({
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
          border: Border.all(color: NexusPalette.line),
        ),
        child: Text(
          isAr ? 'إلغاء الطلب' : 'Cancel order',
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
            color: NexusPalette.bad,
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
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return Stream.value(const []);
  return FirebaseFirestore.instance
      .collection('mealOrders')
      .where('uid', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map(
        (s) => s.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList(),
      );
});


// ── Weekly bundle: the days, with swap and skip ─────────────────────────────

final _bundleVendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .snapshots()
      .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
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
      await FirebaseFirestore.instance.collection('mealOrders').doc(widget.order.id).update({
        'schedule': days.map((d) => d.toMap()).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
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
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(isAr ? 'أيام الباقة' : 'Bundle days',
            style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900, color: NexusPalette.ink)),
        SizedBox(height: 0.6.h),
        for (final (i, d) in widget.order.schedule.indexed)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 0.4.h),
            child: Row(children: [
              SizedBox(
                width: 20.w,
                child: Text(d.date.substring(5),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(fontSize: 13.5.sp, fontWeight: FontWeight.w800, color: NexusPalette.ink)),
              ),
              Expanded(
                child: Text(
                  widget.order.daysDone.contains(d.date)
                      ? '✓ ${d.productName}'
                      : (d.skipped ? (isAr ? 'موقوف' : 'Skipped') : d.productName),
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    color: d.skipped ? NexusPalette.muted : NexusPalette.ink,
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
                    style: TextStyle(fontSize: 13.sp, color: d.skipped ? NexusPalette.good : NexusPalette.bad),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );
  }
}
