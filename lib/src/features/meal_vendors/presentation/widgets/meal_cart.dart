import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/data/user_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/meal_vendor_repository.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../providers/meal_cart_provider.dart';

/// The cart, as the player meets it: «أضف للسلة» on a dish, a badge in the
/// market's header, a bar along the bottom while something is in it, and one
/// checkout for everything — one order, one delivery, one kitchen.
///
/// Only single meals go in. A weekly or monthly plan starts on a date and a
/// bundle picks a dish per day; both keep their own order sheet, where those
/// questions are asked. A cart of "three lunches and a month" has no single
/// start date to ask for.
bool mealCartAccepts(VendorProduct p) =>
    !p.isBundle && p.kind == MealPlanKind.singleMeal;

String _money(double v) =>
    v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');

/// Adds a dish, asking first when the cart holds another kitchen's food (an
/// order belongs to ONE kitchen — see MealCart). Returns whether it was added.
Future<bool> addToMealCart(
  BuildContext context,
  WidgetRef ref, {
  required MealVendor vendor,
  required VendorProduct product,
  List<ProductOption> options = const [],
  String note = '',
  int quantity = 1,
}) async {
  if (!mealCartAccepts(product)) return false;
  final cart = ref.read(mealCartProvider.notifier);
  if (cart.wouldReplace(vendor.id)) {
    final from = ref.read(mealCartProvider).vendor?.name ?? '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Start a new cart?', 'نبدأ سلة جديدة؟')),
        content: Text(
          L.t(
            'Your cart has food from $from. An order goes to one kitchen — '
                'empty it and add from ${vendor.name}?',
            'سلتك فيها أكل من $from. الطلب بروح لمطبخ واحد — '
                'نفضّيها ونضيف من ${vendor.name}؟',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Keep my cart', 'خلّي سلتي')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Start new', 'سلة جديدة')),
          ),
        ],
      ),
    );
    if (ok != true) return false;
  }
  cart.add(
    vendor: vendor,
    product: product,
    quantity: quantity,
    options: options,
    note: note,
  );
  if (context.mounted) {
    AppSnackbar.success(context, L.t('Added to your cart', 'انضاف للسلة'));
  }
  return true;
}

/// The header icon with a count. Nothing at all while the cart is empty — an
/// empty basket in a header is one more thing to read that says nothing.
class MealCartButton extends ConsumerWidget {
  const MealCartButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(mealCartProvider);
    if (cart.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 2.w),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => MealCartSheet.show(context),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: Hp.cardShadow,
              ),
              child: Icon(Icons.shopping_basket_rounded, size: 16.sp, color: Hp.ink),
            ),
            PositionedDirectional(
              top: -0.4.h,
              end: -1.w,
              child: Container(
                constraints: BoxConstraints(minWidth: 5.w),
                padding: EdgeInsets.symmetric(horizontal: 1.2.w, vertical: 0.2.h),
                decoration: BoxDecoration(
                  color: Hp.orange,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${cart.itemCount}',
                  style: TextStyle(
                    fontSize: 10.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.onOrange,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Along the bottom of the market and a kitchen's page while the cart holds
/// something: how much, from where, and the way to the checkout.
class MealCartBar extends ConsumerWidget {
  const MealCartBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(mealCartProvider);
    if (cart.isEmpty) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      minimum: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.2.h),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => MealCartSheet.show(context),
        child: Container(
          height: 7.h,
          padding: EdgeInsetsDirectional.only(start: 5.w, end: 1.6.w),
          decoration: BoxDecoration(
            color: Hp.orange,
            borderRadius: BorderRadius.circular(99),
            boxShadow: Hp.orangeShadow,
          ),
          child: Row(
            children: [
              Icon(Icons.shopping_basket_rounded, size: 17.sp, color: Hp.onOrange),
              SizedBox(width: 2.5.w),
              Expanded(
                child: Text(
                  L.t(
                    'Cart · ${cart.itemCount} from ${cart.vendor?.name ?? ''}',
                    'السلة · ${cart.itemCount} من ${cart.vendor?.name ?? ''}',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w900,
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
                  '${_money(cart.total)} ${L.t('JD', 'د.أ')}',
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
    );
  }
}

final _cartMeProvider = StreamProvider.autoDispose<UserModel?>((ref) {
  final uid = ref.read(authRepositoryProvider).currentUser?.uid;
  if (uid == null) return Stream.value(null);
  return ref.watch(userRepositoryProvider).watchUser(uid);
});

/// The checkout for the whole cart. The same questions and the same checks as
/// the single-dish sheet — kitchen hours, sold out, minimum, allergies, the
/// disclosure of what the kitchen sees — over every line at once, written as
/// ONE order. The server re-prices it (onMealOrderCreated) and refuses
/// anything that does not add up.
class MealCartSheet extends ConsumerStatefulWidget {
  const MealCartSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const MealCartSheet(),
  );

  @override
  ConsumerState<MealCartSheet> createState() => _MealCartSheetState();
}

class _MealCartSheetState extends ConsumerState<MealCartSheet> {
  final _address = TextEditingController();
  final _note = TextEditingController();
  bool _sending = false;
  bool _allergyOk = false;
  String? _error;
  String? _fulfillment;

  /// Set once this sheet is on its way out, so the empty-cart close below
  /// can never fire twice — a second pop would take the screen beneath it.
  bool _closing = false;

  @override
  void dispose() {
    _address.dispose();
    _note.dispose();
    super.dispose();
  }

  String? _blocked(MealCart cart) {
    final v = cart.vendor;
    if (v == null) return null;
    final now = DateTime.now();
    final gate = v.canOrderAt(now);
    if (!gate.ok) return L.t(gate.en, gate.ar);
    final today = mealVendorDayKey(now);
    final gone = cart.products.values.where((p) => p.soldOutOn(today)).map((p) => p.name).toList();
    if (gone.isNotEmpty) {
      return L.t('Sold out today: ${gone.join(', ')}', 'خلص لليوم: ${gone.join('، ')}');
    }
    if (cart.belowMinimum) {
      return L.t(
        'Minimum order is ${_money(v.minOrderAmount)} JD — add more',
        'الحد الأدنى للطلب ${_money(v.minOrderAmount)} د.أ — ضيف كمان',
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cart = ref.watch(mealCartProvider);
    final me = ref.watch(_cartMeProvider).asData?.value;
    final v = cart.vendor;

    // Emptied from inside the sheet (last line removed): nothing to check out.
    if (cart.isEmpty || v == null) {
      if (!_closing) {
        _closing = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
            Navigator.of(context).pop();
          }
        });
      }
      return const SizedBox.shrink();
    }

    final canDeliver = v.deliveryEnabled;
    final canPickup = v.pickupEnabled;
    final fulfillment = _fulfillment ?? (canDeliver || !canPickup ? 'delivery' : 'pickup');
    final matches = mealAllergyMatches(me?.allergies ?? '', cart.products.values);
    final blocked = _blocked(cart);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: 90.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 3.h),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Your cart', 'سلتك'),
                        style: TextStyle(
                          fontSize: 19.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          letterSpacing: -0.5,
                        ),
                      ),
                      Text(v.name, style: TextStyle(fontSize: 14.sp, color: Hp.muted)),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _sending ? null : () => ref.read(mealCartProvider.notifier).clear(),
                  child: Text(
                    L.t('Empty', 'فضّي السلة'),
                    style: TextStyle(color: Hp.danger, fontWeight: FontWeight.w800, fontSize: 13.5.sp),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.6.h),
            for (var i = 0; i < cart.lines.length; i++) _line(i, cart.lines[i]),
            Padding(
              padding: EdgeInsets.only(top: 0.4.h, bottom: 1.8.h),
              child: Text(
                L.t('${cart.calories} kcal in total', 'المجموع ${cart.calories} سعرة'),
                style: TextStyle(fontSize: 13.5.sp, color: Hp.muted, fontWeight: FontWeight.w700),
              ),
            ),

            if (canDeliver && canPickup) ...[
              Row(
                children: [
                  for (final f in const ['delivery', 'pickup']) ...[
                    Expanded(child: _fulfillmentChip(f, fulfillment == f)),
                    if (f == 'delivery') SizedBox(width: 3.w),
                  ],
                ],
              ),
              SizedBox(height: 1.6.h),
            ],
            if (fulfillment == 'delivery')
              _field(_address, L.t('Delivery address', 'عنوان التوصيل'), lines: 2)
            else
              _infoBox(
                Icons.place_rounded,
                L.t('Pick up from: ${v.pickupAddress}', 'الاستلام من: ${v.pickupAddress}'),
              ),
            _field(_note, L.t('Note for the kitchen (optional)', 'ملاحظة للمطبخ (اختياري)')),
            _infoBox(
              Icons.lock_outline_rounded,
              L.t(
                'The kitchen sees your name, phone and address — nothing else from your account.',
                'المطبخ بيشوف اسمك ورقمك وعنوانك — ولا شي غير هيك من حسابك.',
              ),
            ),

            if (matches.isNotEmpty) ...[
              SizedBox(height: 0.4.h),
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
                    Text(
                      L.t('Allergy warning', 'تنبيه حساسية'),
                      style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Hp.danger),
                    ),
                    SizedBox(height: 0.6.h),
                    Text(
                      L.t(
                        'Your cart contains or mentions: ${matches.join(', ')} — which is on your allergy list.',
                        'سلتك فيها أو مذكور فيها: ${matches.join('، ')} — وهاد موجود بقائمة حساسيتك.',
                      ),
                      style: TextStyle(fontSize: 14.sp, color: Hp.danger, height: 1.45, fontWeight: FontWeight.w700),
                    ),
                    CheckboxListTile(
                      value: _allergyOk,
                      onChanged: (x) => setState(() => _allergyOk = x ?? false),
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

            if (blocked != null) ...[
              SizedBox(height: 1.2.h),
              Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(color: Hp.warnBg, borderRadius: BorderRadius.circular(3.w)),
                child: Row(
                  children: [
                    Icon(Icons.schedule_rounded, size: 16.sp, color: Hp.warn),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Text(
                        blocked,
                        style: TextStyle(fontSize: 14.sp, color: Hp.warn, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              SizedBox(height: 1.2.h),
              Text(_error!, style: TextStyle(fontSize: 14.sp, color: Hp.danger)),
            ],

            SizedBox(height: 2.h),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _sending || blocked != null || (matches.isNotEmpty && !_allergyOk)
                  ? null
                  : () => _place(cart, me, fulfillment, matches),
              child: Container(
                padding: EdgeInsets.symmetric(vertical: 1.9.h),
                decoration: BoxDecoration(
                  color: _sending || blocked != null || (matches.isNotEmpty && !_allergyOk)
                      ? Hp.fill
                      : Hp.orange,
                  borderRadius: BorderRadius.circular(99),
                ),
                alignment: Alignment.center,
                child: Text(
                  _sending
                      ? L.t('Sending…', 'جاري الإرسال…')
                      : L.t('Order · ${_money(cart.total)} JD', 'اطلب · ${_money(cart.total)} د.أ'),
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    // White on indigo; muted on the grey "can't order" fill.
                    color: _sending || blocked != null || (matches.isNotEmpty && !_allergyOk)
                        ? Hp.muted
                        : Hp.onOrange,
                  ),
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Text(
              fulfillment == 'pickup'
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

  Widget _line(int index, MealOrderLine l) {
    final extras = l.options.map((o) => o.name).join(L.t(', ', '، '));
    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(4.w)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.productName,
                  style: TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w900, color: Hp.ink),
                ),
                if (extras.isNotEmpty)
                  Text('+ $extras', style: TextStyle(fontSize: 13.sp, color: Hp.inkSoft)),
                if (l.note.isNotEmpty)
                  Text('«${l.note}»', style: TextStyle(fontSize: 13.sp, color: Hp.muted)),
                SizedBox(height: 0.4.h),
                Text(
                  '${_money(l.lineTotal)} ${L.t('JD', 'د.أ')}',
                  style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900, color: Hp.orangeText),
                ),
              ],
            ),
          ),
          _step(Icons.remove_rounded, () => ref.read(mealCartProvider.notifier).setQuantity(index, l.quantity - 1)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 3.w),
            child: Text(
              '${l.quantity}',
              style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink),
            ),
          ),
          _step(Icons.add_rounded, () => ref.read(mealCartProvider.notifier).setQuantity(index, l.quantity + 1)),
        ],
      ),
    );
  }

  Widget _step(IconData icon, VoidCallback onTap) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _sending ? null : onTap,
    child: Container(
      width: 8.5.w,
      height: 8.5.w,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2.4.w)),
      child: Icon(icon, size: 15.sp, color: Hp.ink),
    ),
  );

  Widget _fulfillmentChip(String f, bool on) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => _fulfillment = f),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: EdgeInsets.symmetric(vertical: 1.4.h),
      decoration: BoxDecoration(
        color: on ? Hp.orangeBg : Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: on ? Hp.orange : Colors.transparent, width: 1.6),
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            f == 'delivery' ? Icons.delivery_dining_rounded : Icons.storefront_rounded,
            size: 16.sp,
            color: on ? Hp.orangeText : Hp.muted,
          ),
          SizedBox(width: 2.w),
          Text(
            f == 'delivery' ? L.t('Delivery', 'توصيل') : L.t('Pickup', 'استلام'),
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: on ? Hp.orangeText : Hp.ink,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _infoBox(IconData icon, String text) => Container(
    margin: EdgeInsets.only(bottom: 1.4.h),
    padding: EdgeInsets.all(3.5.w),
    decoration: BoxDecoration(color: Hp.fill, borderRadius: BorderRadius.circular(3.w)),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16.sp, color: Hp.muted),
        SizedBox(width: 2.5.w),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 13.5.sp, color: Hp.inkSoft, height: 1.5)),
        ),
      ],
    ),
  );

  Widget _field(TextEditingController c, String label, {int lines = 1}) => Padding(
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

  Future<void> _place(
    MealCart cart,
    UserModel? me,
    String fulfillment,
    List<String> matches,
  ) async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    final v = cart.vendor;
    if (uid == null || me == null || v == null) {
      setState(() => _error = L.t('Please sign in again', 'سجّل دخولك مجدداً'));
      return;
    }
    final pickup = fulfillment == 'pickup';
    final address = _address.text.trim();
    if (!pickup && address.isEmpty) {
      setState(() => _error = L.t('Delivery address is required', 'عنوان التوصيل مطلوب'));
      return;
    }
    final phone = (me.phone ?? '').trim();
    if (phone.isEmpty) {
      setState(() => _error = L.t('Add a phone number to your profile first', 'ضيف رقم هاتف لحسابك أولاً'));
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final total = cart.total;
    final order = MealOrder(
      id: '',
      vendorId: v.id,
      uid: uid,
      playerName: [me.firstName, me.lastName]
          .where((s) => (s ?? '').trim().isNotEmpty)
          .join(' ')
          .trim(),
      phone: phone,
      address: pickup
          ? L.t('Pickup: ${v.pickupAddress}', 'استلام: ${v.pickupAddress}')
          : address,
      fulfillment: fulfillment,
      allergyMatches: matches,
      note: _note.text.trim(),
      allergies: me.allergies.trim(),
      lines: cart.lines,
      totalAmount: total,
      // The server recomputes this from the kitchen's rate; written here so
      // the document reads right from the first moment.
      commission: total * v.commissionPercent / 100,
      status: MealOrderStatus.placed,
    );
    try {
      await ref.read(mealVendorRepositoryProvider).placeOrder(order);
      if (!mounted) {
        ref.read(mealCartProvider.notifier).clear();
        return;
      }
      _closing = true;
      Navigator.of(context).pop();
      AppSnackbar.success(context, L.t('Order sent to the kitchen', 'وصل الطلب للمطبخ'));
      ref.read(mealCartProvider.notifier).clear();
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.meal_cart');
      if (mounted) {
        setState(() {
          _sending = false;
          _error = L.t('Could not send the order', 'تعذّر إرسال الطلب');
        });
      }
    }
  }
}
