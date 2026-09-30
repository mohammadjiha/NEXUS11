import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../domain/models/meal_vendor_models.dart';
import 'vendor_menu_screen.dart' show vendorMenuProvider;

// ─────────────────────────────────────────────────────────────────────────────
// عروض الكمية المحدودة قبل الإغلاق.
//
// N fresh portions of one dish at a special price until a clear time. The
// offer stops by itself: onMealOrderCreated lowers `remaining` for every
// admitted order and switches the offer off at 0; players never see it after
// `endsAt`. The kitchen can stop it early here.
// ─────────────────────────────────────────────────────────────────────────────

final vendorOffersProvider = StreamProvider.autoDispose.family<List<VendorOffer>, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendorOffers')
      .where('vendorId', isEqualTo: vid)
      .snapshots()
      .map((q) {
        final l = q.docs.map((d) => VendorOffer.fromMap(d.id, d.data())).toList()
          ..sort((a, b) => (b.endsAt ?? DateTime(0)).compareTo(a.endsAt ?? DateTime(0)));
        return l;
      });
});

final _offerVendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .snapshots()
      .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
});

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

class VendorOffersScreen extends ConsumerWidget {
  const VendorOffersScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(vendorOffersProvider(vendorId)).asData?.value ?? const [];
    final vendor = ref.watch(_offerVendorProvider(vendorId)).asData?.value;
    final now = DateTime.now();
    final live = offers.where((o) => o.liveAt(now)).toList();
    final past = offers.where((o) => !o.liveAt(now)).take(10).toList();

    return Scaffold(
      backgroundColor: Ax.ground,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: Ax.orange,
        foregroundColor: Colors.white,
        onPressed: vendor == null
            ? null
            : () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => _NewOfferSheet(vendor: vendor),
                ),
        icon: const Icon(Icons.add_rounded),
        label: Text(L.t('New offer', 'عرض جديد'),
            style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900)),
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          color: Ax.hero,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 2.2.h),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20.sp),
                ),
                Text(L.t('Closing offers', 'عروض قبل الإغلاق'),
                    style: TextStyle(color: Colors.white, fontSize: 21.sp, fontWeight: FontWeight.w900)),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('Fresh portions left? Sell them at a special price until a set time. The offer stops by itself when they run out or time is up.',
                      'عندك وجبات طازجة زايدة؟ بيعها بسعر خاص لوقت محدد. العرض بيوقف لحاله لما تخلص الكمية أو يخلص الوقت.'),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.5.sp, height: 1.45),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 12.h),
            children: [
              if (live.isEmpty)
                Container(
                  padding: EdgeInsets.all(4.w),
                  decoration: Ax.card,
                  child: Text(L.t('No offer running now', 'ما في عرض شغّال هلأ'),
                      style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
                ),
              for (final o in live) _card(context, o, live: true),
              if (past.isNotEmpty) ...[
                SizedBox(height: 2.h),
                Text(L.t('Ended', 'انتهت'),
                    style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.inkSoft)),
                SizedBox(height: 1.h),
                for (final o in past) _card(context, o, live: false),
              ],
            ],
          ),
        ),
      ]),
    );
  }

  Widget _card(BuildContext context, VendorOffer o, {required bool live}) {
    final sold = o.quantity - o.remaining;
    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(o.productName, style: TextStyle(fontSize: 15.5.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 0.3.h),
            Text(
              L.t(
                '${o.price.toStringAsFixed(2)} JD (was ${o.originalPrice.toStringAsFixed(2)}) · $sold/${o.quantity} sold · until ${o.endsAt == null ? '—' : _hm(o.endsAt!)}',
                '${o.price.toStringAsFixed(2)} د.أ (بدل ${o.originalPrice.toStringAsFixed(2)}) · انباع $sold من ${o.quantity} · لحد ${o.endsAt == null ? '—' : _hm(o.endsAt!)}',
              ),
              style: TextStyle(fontSize: 13.sp, color: Ax.muted),
            ),
          ]),
        ),
        if (live)
          TextButton(
            onPressed: () async {
              try {
                await FirebaseFirestore.instance.collection('vendorOffers').doc(o.id).update({
                  'active': false,
                  'updatedAt': FieldValue.serverTimestamp(),
                });
              } catch (_) {
                if (context.mounted) AppSnackbar.error(context, L.t('Could not stop', 'ما وقف'));
              }
            },
            child: Text(L.t('Stop', 'أوقف'),
                style: TextStyle(color: Ax.danger, fontSize: 14.sp, fontWeight: FontWeight.w900)),
          )
        else
          Text(
            o.remaining <= 0 ? L.t('Sold out', 'خلص') : L.t('Ended', 'انتهى'),
            style: TextStyle(fontSize: 13.sp, color: Ax.muted, fontWeight: FontWeight.w800),
          ),
      ]),
    );
  }
}

class _NewOfferSheet extends ConsumerStatefulWidget {
  const _NewOfferSheet({required this.vendor});
  final MealVendor vendor;

  @override
  ConsumerState<_NewOfferSheet> createState() => _NewOfferSheetState();
}

class _NewOfferSheetState extends ConsumerState<_NewOfferSheet> {
  VendorProduct? _dish;
  final _price = TextEditingController();
  final _qty = TextEditingController(text: '5');
  late DateTime _ends = _defaultEnd();
  late bool _delivery = widget.vendor.deliveryEnabled;
  late bool _pickup = widget.vendor.pickupEnabled;
  bool _saving = false;
  String? _error;

  DateTime _defaultEnd() {
    final now = DateTime.now();
    final close = mealVendorMinutes(widget.vendor.closeTime);
    if (close != null && close > now.hour * 60 + now.minute) {
      return DateTime(now.year, now.month, now.day, close ~/ 60, close % 60);
    }
    return now.add(const Duration(hours: 2));
  }

  @override
  void dispose() {
    _price.dispose();
    _qty.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final d = _dish;
    final price = double.tryParse(_price.text.trim().replaceAll('٫', '.')) ?? 0;
    final qty = int.tryParse(_qty.text.trim()) ?? 0;
    if (d == null) return setState(() => _error = L.t('Pick a dish', 'اختار صنف'));
    if (price <= 0) return setState(() => _error = L.t('Enter the offer price', 'اكتب سعر العرض'));
    if (qty <= 0 || qty > 500) return setState(() => _error = L.t('Quantity 1–500', 'الكمية من ١ لـ ٥٠٠'));
    if (!_ends.isAfter(DateTime.now())) {
      return setState(() => _error = L.t('The end time has passed', 'وقت الانتهاء فات'));
    }
    if (!_delivery && !_pickup) {
      return setState(() => _error = L.t('Allow delivery or pickup', 'اسمح بالتوصيل أو الاستلام'));
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FirebaseFirestore.instance.collection('vendorOffers').add({
        'vendorId': widget.vendor.id,
        'productId': d.id,
        'productName': d.name,
        'productImage': d.images.isNotEmpty ? d.images.first : '',
        'price': price,
        'originalPrice': d.price,
        'quantity': qty,
        'remaining': qty,
        'endsAt': Timestamp.fromDate(_ends),
        'active': true,
        'deliveryEnabled': _delivery,
        'pickupEnabled': _pickup,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      Navigator.pop(context);
      AppSnackbar.success(context, L.t('Offer is live', 'العرض صار شغّال'));
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = L.t('Could not create the offer', 'ما انعمل العرض');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final menu = (ref.watch(vendorMenuProvider(widget.vendor.id)).asData?.value ?? const [])
        .where((p) => p.isActive && !p.isBundle && p.durationDays <= 1)
        .toList();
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
            Text(L.t('New closing offer', 'عرض قبل الإغلاق'),
                style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 1.6.h),
            // Keyed by id: the menu stream rebuilds VendorProduct objects, and
            // a dropdown compares values by ==.
            DropdownButtonFormField<String>(
              initialValue: menu.any((p) => p.id == _dish?.id) ? _dish?.id : null,
              isExpanded: true,
              decoration: _dec(L.t('Dish', 'الصنف')),
              items: [
                for (final p in menu)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text('${p.name} · ${p.price.toStringAsFixed(2)}',
                        overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) => setState(() {
                final p = menu.where((m) => m.id == id).firstOrNull;
                _dish = p;
                if (p != null && _price.text.isEmpty) {
                  _price.text = (p.price * 0.7).toStringAsFixed(2);
                }
              }),
            ),
            SizedBox(height: 1.2.h),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: _dec(L.t('Offer price (JD)', 'سعر العرض (د.أ)')),
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: TextField(
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  decoration: _dec(L.t('Portions', 'عدد الوجبات')),
                ),
              ),
            ]),
            SizedBox(height: 1.2.h),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.timer_rounded, color: Ax.orange, size: 20.sp),
              title: Text(L.t('Ends at', 'بينتهي الساعة'),
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
              trailing: Text(_hm(_ends),
                  style: TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              onTap: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay.fromDateTime(_ends),
                );
                if (t == null) return;
                final n = DateTime.now();
                setState(() => _ends = DateTime(n.year, n.month, n.day, t.hour, t.minute));
              },
            ),
            if (widget.vendor.deliveryEnabled)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _delivery,
                activeTrackColor: Ax.orange,
                onChanged: (v) => setState(() => _delivery = v),
                title: Text(L.t('Delivery available', 'التوصيل متاح'),
                    style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
              ),
            if (widget.vendor.pickupEnabled)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _pickup,
                activeTrackColor: Ax.orange,
                onChanged: (v) => setState(() => _pickup = v),
                title: Text(L.t('Pickup available', 'الاستلام متاح'),
                    style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w800, color: Ax.ink)),
              ),
            if (_error != null)
              Padding(
                padding: EdgeInsets.only(top: 1.h),
                child: Text(_error!,
                    style: TextStyle(fontSize: 14.sp, color: Ax.danger, fontWeight: FontWeight.w800)),
              ),
            SizedBox(height: 2.h),
            SizedBox(
              height: 6.4.h,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Ax.orange,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _saving ? null : _create,
                child: Text(L.t('Start the offer', 'شغّل العرض'),
                    style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        labelStyle: TextStyle(fontSize: 14.sp, color: Ax.muted),
        filled: true,
        fillColor: Ax.fill,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
      );
}
