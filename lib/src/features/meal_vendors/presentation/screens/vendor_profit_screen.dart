import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../domain/models/meal_vendor_models.dart';
import 'vendor_menu_screen.dart' show vendorMenuProvider;

// ─────────────────────────────────────────────────────────────────────────────
// حاسبة ربح كل وجبة.
//
// The kitchen types what one portion costs it (ingredients, packaging, other)
// and sees, per dish: price − cost − NEXUS commission = what it really keeps.
// A price can be tried before it is published.
//
// Costs are private: vendors/{vid}/costs/{productId}, readable and writable by
// the kitchen (and the super admin) only — never on the public product, which
// every signed-in player can read.
// ─────────────────────────────────────────────────────────────────────────────

class DishCost {
  const DishCost({this.ingredients = 0, this.packaging = 0, this.other = 0});
  final double ingredients;
  final double packaging;
  final double other;
  double get total => ingredients + packaging + other;
  bool get isSet => total > 0;

  factory DishCost.fromMap(Map<String, dynamic> m) {
    double d(Object? v) => (v as num?)?.toDouble() ?? 0;
    return DishCost(ingredients: d(m['ingredients']), packaging: d(m['packaging']), other: d(m['other']));
  }
}

typedef DishProfit = ({double commission, double net, double margin});

DishProfit dishProfit(double price, DishCost cost, double commissionPercent) {
  final commission = price * commissionPercent / 100;
  final net = price - cost.total - commission;
  return (commission: commission, net: net, margin: price <= 0 ? 0 : net / price * 100);
}

final _costsProvider = StreamProvider.autoDispose.family<Map<String, DishCost>, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .collection('costs')
      .snapshots()
      .map((q) => {for (final d in q.docs) d.id: DishCost.fromMap(d.data())});
});

final _profitVendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .snapshots()
      .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
});

String _jd(double v) => v.toStringAsFixed(2);

class VendorProfitScreen extends ConsumerWidget {
  const VendorProfitScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(vendorMenuProvider(vendorId)).asData?.value ?? const [];
    final costs = ref.watch(_costsProvider(vendorId)).asData?.value ?? const {};
    final pct = ref.watch(_profitVendorProvider(vendorId)).asData?.value?.commissionPercent ?? 0;
    final dishes = menu.where((p) => !p.isBundle).toList();
    final withCost = dishes.where((p) => (costs[p.id] ?? const DishCost()).isSet).toList();
    final losing = withCost.where((p) => dishProfit(p.price, costs[p.id]!, pct).net <= 0).length;

    return Scaffold(
      backgroundColor: Ax.ground,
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
                Text(L.t('Profit per dish', 'ربح كل وجبة'),
                    style: TextStyle(color: Colors.white, fontSize: 21.sp, fontWeight: FontWeight.w900)),
                SizedBox(height: 0.5.h),
                Text(
                  L.t('Price − your cost − NEXUS ${pct.toStringAsFixed(0)}% = what you keep. Your costs stay private.',
                      'السعر − تكلفتك − عمولة NEXUS ${pct.toStringAsFixed(0)}% = يلي بيضلّك. تكاليفك ما بيشوفها حدا غيرك.'),
                  style: TextStyle(color: Ax.onHeroMuted, fontSize: 13.5.sp, height: 1.4),
                ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
            children: [
              if (withCost.length < dishes.length)
                _note(Icons.edit_note_rounded, Ax.orangeText, Ax.orangeBg,
                    L.t('${dishes.length - withCost.length} dishes have no cost yet — tap one to add it',
                        '${dishes.length - withCost.length} صنف بدون تكلفة — اضغط عليه وضيفها')),
              if (losing > 0)
                _note(Icons.trending_down_rounded, Ax.danger, Ax.dangerBg,
                    L.t('$losing dishes lose money at their current price',
                        '$losing صنف خسران بسعره الحالي')),
              for (final p in dishes)
                _row(context, p, costs[p.id] ?? const DishCost(), pct),
              if (dishes.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: 4.h),
                  child: Center(
                    child: Text(L.t('Add dishes to your menu first', 'ضيف أصناف لقائمتك أول'),
                        style: TextStyle(fontSize: 14.sp, color: Ax.muted)),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _row(BuildContext context, VendorProduct p, DishCost c, double pct) {
    final r = dishProfit(p.price, c, pct);
    final good = r.net > 0;
    return GestureDetector(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _CostSheet(vendorId: vendorId, product: p, cost: c, commissionPercent: pct),
      ),
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(4.w),
        decoration: Ax.card,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
              SizedBox(height: 0.3.h),
              Text(
                c.isSet
                    ? L.t('Price ${_jd(p.price)} · cost ${_jd(c.total)} · commission ${_jd(r.commission)}',
                        'السعر ${_jd(p.price)} · التكلفة ${_jd(c.total)} · العمولة ${_jd(r.commission)}')
                    : L.t('Price ${_jd(p.price)} · no cost entered', 'السعر ${_jd(p.price)} · ما في تكلفة'),
                style: TextStyle(fontSize: 13.sp, color: Ax.muted),
              ),
            ]),
          ),
          if (c.isSet)
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${_jd(r.net)} ${L.t('JD', 'د.أ')}',
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                      fontSize: 16.sp, fontWeight: FontWeight.w900, color: good ? Ax.goodText : Ax.danger)),
              Text('${r.margin.toStringAsFixed(0)}%',
                  style: TextStyle(fontSize: 13.sp, color: good ? Ax.goodText : Ax.danger, fontWeight: FontWeight.w800)),
            ])
          else
            Icon(Icons.add_circle_outline_rounded, color: Ax.orange, size: 20.sp),
        ]),
      ),
    );
  }

  Widget _note(IconData icon, Color fg, Color bg, String text) => Container(
        margin: EdgeInsets.only(bottom: 1.4.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(icon, color: fg, size: 18.sp),
          SizedBox(width: 2.5.w),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13.5.sp, color: fg, fontWeight: FontWeight.w800))),
        ]),
      );
}

class _CostSheet extends StatefulWidget {
  const _CostSheet({
    required this.vendorId,
    required this.product,
    required this.cost,
    required this.commissionPercent,
  });

  final String vendorId;
  final VendorProduct product;
  final DishCost cost;
  final double commissionPercent;

  @override
  State<_CostSheet> createState() => _CostSheetState();
}

class _CostSheetState extends State<_CostSheet> {
  late final _ing = TextEditingController(text: widget.cost.ingredients == 0 ? '' : _jd(widget.cost.ingredients));
  late final _pack = TextEditingController(text: widget.cost.packaging == 0 ? '' : _jd(widget.cost.packaging));
  late final _other = TextEditingController(text: widget.cost.other == 0 ? '' : _jd(widget.cost.other));
  late final _price = TextEditingController(text: _jd(widget.product.price));
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_ing, _pack, _other, _price]) {
      c.dispose();
    }
    super.dispose();
  }

  double _n(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll('٫', '.')) ?? 0;

  DishCost get _cost => DishCost(ingredients: _n(_ing), packaging: _n(_pack), other: _n(_other));

  Future<void> _save({required bool publishPrice}) async {
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance
          .collection('vendors')
          .doc(widget.vendorId)
          .collection('costs')
          .doc(widget.product.id)
          .set({
        'ingredients': _cost.ingredients,
        'packaging': _cost.packaging,
        'other': _cost.other,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      final newPrice = _n(_price);
      if (publishPrice && newPrice > 0 && newPrice != widget.product.price) {
        await FirebaseFirestore.instance
            .collection('vendorProducts')
            .doc(widget.product.id)
            .update({'price': newPrice});
      }
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      Navigator.pop(context);
      AppSnackbar.success(
        context,
        publishPrice ? L.t('Price published', 'انحفظ ونُشر السعر') : L.t('Costs saved', 'انحفظت التكاليف'),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        AppSnackbar.error(context, L.t('Could not save', 'تعذّر الحفظ'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pct = widget.commissionPercent;
    final now = dishProfit(widget.product.price, _cost, pct);
    final tryPrice = _n(_price);
    final changed = tryPrice > 0 && tryPrice != widget.product.price;
    final then = dishProfit(tryPrice, _cost, pct);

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
            Text(widget.product.name,
                style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w900, color: Ax.ink)),
            SizedBox(height: 0.4.h),
            Text(L.t('Cost of ONE portion', 'تكلفة الحصّة الوحدة'),
                style: TextStyle(fontSize: 13.5.sp, color: Ax.muted)),
            SizedBox(height: 1.6.h),
            _field(_ing, L.t('Ingredients (JD)', 'المكوّنات (د.أ)')),
            _field(_pack, L.t('Packaging (JD)', 'التغليف (د.أ)')),
            _field(_other, L.t('Other — gas, delivery… (JD)', 'غيره — غاز، توصيل… (د.أ)')),
            SizedBox(height: 1.h),
            _result(L.t('Now at ${_jd(widget.product.price)} JD', 'هلأ بسعر ${_jd(widget.product.price)} د.أ'), now),
            SizedBox(height: 2.h),
            _field(_price, L.t('Try a price (JD)', 'جرّب سعر (د.أ)')),
            if (changed) ...[
              _result(L.t('At ${_jd(tryPrice)} JD', 'بسعر ${_jd(tryPrice)} د.أ'), then),
              SizedBox(height: 0.6.h),
              Text(
                then.net >= now.net
                    ? L.t('+${_jd(then.net - now.net)} JD per portion', '+${_jd(then.net - now.net)} د.أ بكل حصّة')
                    : L.t('−${_jd(now.net - then.net)} JD per portion', '−${_jd(now.net - then.net)} د.أ بكل حصّة'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: then.net >= now.net ? Ax.goodText : Ax.danger,
                ),
              ),
            ],
            SizedBox(height: 2.4.h),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Ax.ink,
                    side: const BorderSide(color: Ax.line, width: 1.4),
                    padding: EdgeInsets.symmetric(vertical: 1.6.h),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _saving ? null : () => _save(publishPrice: false),
                  child: Text(L.t('Save costs', 'احفظ التكاليف'),
                      style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w800)),
                ),
              ),
              if (changed) ...[
                SizedBox(width: 3.w),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Ax.orange,
                      padding: EdgeInsets.symmetric(vertical: 1.6.h),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _saving ? null : () => _save(publishPrice: true),
                    child: Text(L.t('Publish price', 'انشر السعر'),
                        style: TextStyle(fontSize: 14.5.sp, fontWeight: FontWeight.w900)),
                  ),
                ),
              ],
            ]),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: EdgeInsets.only(bottom: 1.2.h),
        child: TextField(
          controller: c,
          onChanged: (_) => setState(() {}),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w700, color: Ax.ink),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: TextStyle(fontSize: 14.sp, color: Ax.muted),
            filled: true,
            fillColor: Ax.fill,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
      );

  Widget _result(String title, DishProfit r) => Container(
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: r.net > 0 ? Ax.goodBg : Ax.dangerBg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 13.5.sp, color: Ax.inkSoft, fontWeight: FontWeight.w700)),
              Text(
                L.t('Commission ${_jd(r.commission)} · you keep', 'العمولة ${_jd(r.commission)} · بيضلّك'),
                style: TextStyle(fontSize: 13.sp, color: Ax.muted),
              ),
            ]),
          ),
          Text('${_jd(r.net)} (${r.margin.toStringAsFixed(0)}%)',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: r.net > 0 ? Ax.goodText : Ax.danger,
              )),
        ]),
      );
}
