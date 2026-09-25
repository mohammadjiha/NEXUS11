import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';

/// Everything known about one listing, and who is cooking it.
///
/// WHY A SCREEN AND NOT A BIGGER CARD
/// ──────────────────────────────────
/// The market card carries four facts — name, price, calories, protein — and
/// that is deliberate: a list where every row is a paragraph is a list nobody
/// scans. But a person about to hand their home address to a company they
/// have never heard of needs more than four facts, and the model already
/// holds them: full macros, how many days and meals the price covers, the
/// ingredients, what a person allergic to nuts needs to know, and on the
/// kitchen's side a logo, a description, the areas it delivers to and a
/// phone number.
///
/// None of it was reachable before this screen. It was written, stored, and
/// shown to nobody.
///
/// WHY THE KITCHEN GETS ITS OWN BLOCK
/// ──────────────────────────────────
/// The order sheet already tells the player their name, phone and address
/// will reach the kitchen. That disclosure is worth little while the kitchen
/// is a name in grey text — "who are they" is the question it raises. So the
/// kitchen appears here as an identity: logo, description, delivery areas,
/// minimum order, and a number the player can call BEFORE ordering rather
/// than only after something goes wrong.
class MealDetailScreen extends ConsumerWidget {
  const MealDetailScreen({
    super.key,
    required this.product,
    required this.vendor,
    required this.targetCalories,
    required this.onOrder,
  });

  final VendorProduct product;
  final MealVendor vendor;

  /// The player's daily target, or 0 when no coach plan exists. Passed in
  /// rather than read here: the caller already watched it to sort the list,
  /// and a second listener would show a different number for a frame.
  final int targetCalories;

  /// Opening the order sheet is the caller's job — it lives with the market
  /// screen and carries its commission maths. This screen decides WHEN, not
  /// HOW.
  final VoidCallback onOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: NexusPalette.fill,
      body: CustomScrollView(
        slivers: [
          _appBar(context),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 14.h),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _titleAndPrice(),
                  SizedBox(height: 1.6.h),
                  _matchLine(),
                  SizedBox(height: 2.4.h),
                  _macros(),
                  SizedBox(height: 2.4.h),
                  _whatYouGet(),
                  if (product.description.trim().isNotEmpty) ...[
                    SizedBox(height: 2.4.h),
                    _section(
                      L.t('About this meal', 'عن الوجبة'),
                      Text(
                        product.description,
                        style: TextStyle(
                          fontSize: 14.sp,
                          height: 1.6,
                          color: NexusPalette.ink,
                        ),
                      ),
                    ),
                  ],
                  if (product.ingredients.trim().isNotEmpty) ...[
                    SizedBox(height: 2.4.h),
                    _section(
                      L.t('Ingredients', 'المكوّنات'),
                      Text(
                        product.ingredients,
                        style: TextStyle(
                          fontSize: 14.sp,
                          height: 1.6,
                          color: NexusPalette.ink,
                        ),
                      ),
                    ),
                  ],
                  if (product.allergens.isNotEmpty) ...[
                    SizedBox(height: 2.4.h),
                    _allergens(),
                  ],
                  SizedBox(height: 2.4.h),
                  _kitchen(context),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _orderBar(context),
    );
  }

  // ── Header ──────────────────────────────────────────────────────────────

  /// A photo when there is one, the kitchen's letter tile when there is not.
  ///
  /// Deliberately not a grey placeholder box: a kitchen that has not uploaded
  /// a photo is the normal case on day one, and an empty rectangle at the top
  /// of the screen reads as a broken page rather than a menu.
  Widget _appBar(BuildContext context) {
    final photo = product.images.isNotEmpty ? product.images.first : '';
    return SliverAppBar(
      pinned: true,
      expandedHeight: photo.isEmpty ? 0 : 30.h,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 0,
      leading: IconButton(
        // matchTextDirection — mirrors in Arabic on its own.
        icon: Icon(Icons.arrow_back_rounded, color: NexusPalette.ink, size: 17.sp),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      flexibleSpace: photo.isEmpty
          ? null
          : FlexibleSpaceBar(
              background: CachedNetworkImage(
                imageUrl: photo,
                fit: BoxFit.cover,
                placeholder: (_, _) => Container(color: NexusPalette.fill),
                errorWidget: (_, _, _) => Container(color: NexusPalette.fill),
              ),
            ),
    );
  }

  Widget _titleAndPrice() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              product.name,
              style: TextStyle(
                fontSize: 21.sp,
                fontWeight: FontWeight.w900,
                color: NexusPalette.ink,
                letterSpacing: -0.6,
                height: 1.25,
              ),
            ),
          ),
          SizedBox(width: 3.w),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${_money(product.price)} ${L.t('JD', 'د.أ')}',
                style: TextStyle(
                  fontSize: 19.sp,
                  fontWeight: FontWeight.w900,
                  color: NexusPalette.brand,
                ),
              ),
              // A monthly box priced once is meaningless next to a single
              // meal until it is divided. The kitchen prices the whole thing;
              // the player compares per day.
              if (product.durationDays > 1)
                Text(
                  L.t('${_money(product.pricePerDay)} / day',
                      '${_money(product.pricePerDay)} / اليوم'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    color: NexusPalette.muted,
                  ),
                ),
            ],
          ),
        ],
      );

  Widget _matchLine() {
    if (targetCalories <= 0) {
      return Text(
        L.t('No coach plan yet — meals are not ranked',
            'ما في خطة كوتش بعد — الوجبات غير مرتّبة'),
        style: TextStyle(fontSize: 13.sp, color: NexusPalette.muted),
      );
    }
    final diff = product.calories - targetCalories;
    final close = diff.abs() <= 50;
    final colour = close ? NexusPalette.good : NexusPalette.muted;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(2.w),
      ),
      child: Row(
        children: [
          Icon(
            close ? Icons.check_circle_rounded : Icons.info_outline_rounded,
            size: 15.sp,
            color: colour,
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              close
                  ? L.t('Matches your plan — $targetCalories kcal a day',
                      'مطابقة لخطّتك — $targetCalories سعرة باليوم')
                  : diff > 0
                      ? L.t('$diff kcal over your $targetCalories kcal plan',
                          'أعلى من خطّتك ($targetCalories) بـ$diff سعرة')
                      : L.t('${-diff} kcal under your $targetCalories kcal plan',
                          'أقل من خطّتك ($targetCalories) بـ${-diff} سعرة'),
              style: TextStyle(
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w700,
                color: NexusPalette.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Macros ──────────────────────────────────────────────────────────────

  /// All four, per day.
  ///
  /// The card shows calories and protein because those are what a list is
  /// scanned for. Carbs and fat exist in the model and matter to anyone
  /// eating to a plan — leaving them out of the detail screen too would mean
  /// the kitchen types numbers nobody ever sees.
  Widget _macros() => _section(
        L.t('Per day', 'لكل يوم'),
        Row(
          children: [
            _macro('${product.calories}', L.t('kcal', 'سعرة'),
                NexusPalette.brand),
            SizedBox(width: 2.w),
            _macro('${_money(product.protein)}g', L.t('protein', 'بروتين'),
                NexusPalette.protein),
            SizedBox(width: 2.w),
            _macro('${_money(product.carbs)}g', L.t('carbs', 'كربوهيدرات'),
                NexusPalette.carbs),
            SizedBox(width: 2.w),
            _macro('${_money(product.fat)}g', L.t('fat', 'دهون'),
                NexusPalette.fat),
          ],
        ),
      );

  Widget _macro(String value, String label, Color colour) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.4.h),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(2.6.w),
            border: Border.all(color: NexusPalette.line),
          ),
          child: Column(
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w900,
                  color: colour,
                ),
              ),
              SizedBox(height: 0.2.h),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.sp, color: NexusPalette.muted),
              ),
            ],
          ),
        ),
      );

  // ── What the price covers ───────────────────────────────────────────────

  /// Spelled out, because "weekly" alone does not say how many meals.
  ///
  /// A kitchen may sell a "weekly" box that runs five working days with two
  /// meals a day — the model allows exactly that — and a player who reads
  /// only the label would count on fourteen.
  Widget _whatYouGet() {
    final days = product.durationDays;
    final meals = product.mealsPerDay;
    final total = days * meals;
    return _section(
      L.t('What you get', 'شو بتاخد'),
      Column(
        children: [
          _row(Icons.local_dining_rounded, product.kind.labelFor(L.isAr)),
          if (days > 1)
            _row(Icons.event_rounded, L.t('$days days', '$days يوم')),
          _row(
            Icons.restaurant_rounded,
            meals == 1 && days == 1
                ? L.t('1 meal', 'وجبة واحدة')
                : L.t('$meals meals a day — $total in total',
                    '$meals وجبات باليوم — $total بالمجموع'),
          ),
        ],
      ),
    );
  }

  Widget _allergens() => _section(
        L.t('Allergens', 'مسبّبات الحساسية'),
        Container(
          width: double.infinity,
          padding: EdgeInsets.all(3.w),
          decoration: BoxDecoration(
            color: NexusPalette.bad.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(2.6.w),
            border: Border.all(color: NexusPalette.bad.withValues(alpha: 0.25)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: 16.sp, color: NexusPalette.bad),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  product.allergens.join('، '),
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: NexusPalette.ink,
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
        Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(color: NexusPalette.line),
          ),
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
                            color: NexusPalette.ink,
                          ),
                        ),
                        if (vendor.description.trim().isNotEmpty) ...[
                          SizedBox(height: 0.3.h),
                          Text(
                            vendor.description,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              color: NexusPalette.muted,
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
                _row(Icons.place_outlined, vendor.areas.join('، ')),
              ],
              if (vendor.minOrderAmount > 0)
                _row(
                  Icons.shopping_bag_outlined,
                  L.t('Minimum order ${_money(vendor.minOrderAmount)} JD',
                      'حد أدنى للطلب ${_money(vendor.minOrderAmount)} د.أ'),
                ),
              if (normalizePhone(vendor.phone).length > 6) ...[
                SizedBox(height: 1.6.h),
                // Before ordering, not only after something goes wrong. A
                // question about an ingredient is cheaper to ask than a
                // cancelled order is to unwind.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _call(context, vendor.phone),
                  child: Row(
                    children: [
                      Icon(Icons.phone_rounded,
                          size: 15.sp, color: NexusPalette.brand),
                      SizedBox(width: 2.w),
                      Text(
                        L.t('Call the kitchen', 'اتّصل بالمطبخ'),
                        style: TextStyle(
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w800,
                          color: NexusPalette.brand,
                        ),
                      ),
                    ],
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

  Widget _orderBar(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 1.h),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onOrder,
              style: ElevatedButton.styleFrom(
                backgroundColor: NexusPalette.brand,
                // Ink on brand: white on #F97316 is 2.80:1 and fails.
                foregroundColor: NexusPalette.ink,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 2.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                L.t('Order — ${_money(product.price)} JD',
                    'اطلب — ${_money(product.price)} د.أ'),
                style: TextStyle(fontSize: 15.5.sp, fontWeight: FontWeight.w900),
              ),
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
              fontSize: 15.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
              letterSpacing: -0.3,
            ),
          ),
          SizedBox(height: 1.h),
          child,
        ],
      );

  Widget _row(IconData icon, String text) => Padding(
        padding: EdgeInsets.only(bottom: 0.8.h),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 15.sp, color: NexusPalette.muted),
            SizedBox(width: 2.w),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  color: NexusPalette.ink,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ),
      );

  /// Trims a trailing .0 — "4 JD" rather than "4.0 JD", and "4.5" kept.
  static String _money(double v) =>
      v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
}
