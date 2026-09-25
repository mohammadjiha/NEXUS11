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
class MealDetailScreen extends ConsumerStatefulWidget {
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
  /// screen and carries its commission maths. This screen decides WHEN, and
  /// hands over WHAT: the extras the player ticked and the note they wrote,
  /// which are choices made here and nowhere else.
  final void Function(List<ProductOption> options, String note) onOrder;

  @override
  ConsumerState<MealDetailScreen> createState() => _MealDetailScreenState();
}

class _MealDetailScreenState extends ConsumerState<MealDetailScreen> {
  final _note = TextEditingController();
  final _picked = <String>{};

  VendorProduct get product => widget.product;
  MealVendor get vendor => widget.vendor;
  int get targetCalories => widget.targetCalories;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  List<ProductOption> get _chosen =>
      product.options.where((o) => _picked.contains(o.name)).toList();

  /// Calories with the ticked extras counted in.
  ///
  /// This is the number the match line reads, not the listing's own. A player
  /// who adds 300 kcal of extras and still sees "matches your plan" has been
  /// told something false by the one feature that was supposed to be true.
  int get _liveCalories =>
      product.calories + _chosen.fold<int>(0, (s, o) => s + o.calories);

  double get _livePrice =>
      product.price + _chosen.fold<double>(0, (s, o) => s + o.price);

  @override
  Widget build(BuildContext context) {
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
                  SizedBox(height: 2.h),
                  _card(_macros()),
                  SizedBox(height: 1.6.h),
                  _card(_whatYouGet()),
                  if (product.description.trim().isNotEmpty ||
                      product.ingredients.trim().isNotEmpty) ...[
                    SizedBox(height: 1.6.h),
                    _card(_about()),
                  ],
                  if (product.allergens.isNotEmpty) ...[
                    SizedBox(height: 1.6.h),
                    _allergens(),
                  ],
                  if (product.options.isNotEmpty) ...[
                    SizedBox(height: 1.6.h),
                    _card(_options()),
                  ],
                  SizedBox(height: 1.6.h),
                  _card(_noteField()),
                  SizedBox(height: 1.6.h),
                  _card(_kitchen(context)),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _orderBar(context),
    );
  }

  /// White card on the grey ground.
  ///
  /// The first version laid every section straight onto the background as
  /// plain text, which gave the screen no rhythm: eight headings and eight
  /// paragraphs with nothing saying where one ended. Cards are what the
  /// reference design uses and what the rest of this app already does.
  Widget _card(Widget child) => Container(
        width: double.infinity,
        padding: EdgeInsets.all(4.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: NexusPalette.line),
        ),
        child: child,
      );

  // ── Header ──────────────────────────────────────────────────────────────

  /// WHY THE HEADER NEVER COLLAPSES TO NOTHING
  /// ─────────────────────────────────────────
  /// It used to set expandedHeight to 0 when a listing had no photo, which is
  /// the normal case for a kitchen on its first day. The result on a real
  /// device was a screen that began with a title hanging in white space,
  /// reading as a page that had failed to load rather than a menu item.
  ///
  /// A kitchen-coloured band with the dish's own initial is not a photo, but
  /// it is deliberate — it fills the space, it identifies the kitchen, and it
  /// never looks broken.
  Widget _appBar(BuildContext context) {
    final photo = product.images.isNotEmpty ? product.images.first : '';
    return SliverAppBar(
      pinned: true,
      expandedHeight: 26.h,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      elevation: 0,
      leading: Padding(
        padding: EdgeInsets.all(2.w),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            decoration: BoxDecoration(
              // Carries its own ground: it sits over a photograph on some
              // listings and a colour band on others.
              color: Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(Icons.arrow_back_rounded,
                color: Colors.white, size: 16.sp),
          ),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: photo.isEmpty
            ? _headerFallback()
            : CachedNetworkImage(
                imageUrl: photo,
                fit: BoxFit.cover,
                placeholder: (_, _) => _headerFallback(),
                errorWidget: (_, _, _) => _headerFallback(),
              ),
      ),
    );
  }

  Widget _headerFallback() => Container(
        color: VendorAvatar.colourFor(vendor.id).withValues(alpha: 0.85),
        alignment: Alignment.center,
        child: Icon(
          Icons.restaurant_menu_rounded,
          size: 34.sp,
          color: Colors.white.withValues(alpha: 0.35),
        ),
      );

  /// WHY THE PRICE IS ON ITS OWN LINE
  /// ────────────────────────────────
  /// It used to share a row with the name. In Arabic a dish called
  /// "صدر دجاج مشوي مع أرز" fills that row, and the price was pushed against
  /// it with nothing between them — the two read as one run-on string. The
  /// name gets the full width; the price gets its own weight underneath.
  Widget _titleAndPrice() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            product.name,
            style: TextStyle(
              fontSize: 21.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
              letterSpacing: -0.6,
              height: 1.25,
            ),
          ),
          SizedBox(height: 0.6.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${_money(_livePrice)} ${L.t('JD', 'د.أ')}',
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w900,
                  color: NexusPalette.brand,
                ),
              ),
              // A monthly box priced once is meaningless next to a single
              // meal until it is divided. The kitchen prices the whole thing;
              // the player compares per day.
              if (product.durationDays > 1) ...[
                SizedBox(width: 2.w),
                Padding(
                  padding: EdgeInsets.only(bottom: 0.3.h),
                  child: Text(
                    L.t('${_money(product.pricePerDay)} / day',
                        '${_money(product.pricePerDay)} / اليوم'),
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      color: NexusPalette.muted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      );

  Widget _matchLine() {
    // Reads _liveCalories, not the listing's own: ticking 300 kcal of extras
    // must move this line, or it is telling the player something false at the
    // exact moment they are changing the thing it describes.
    final calories = _liveCalories;
    if (targetCalories <= 0) {
      return Text(
        L.t('No coach plan yet — meals are not ranked',
            'ما في خطة كوتش بعد — الوجبات غير مرتّبة'),
        style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
      );
    }
    final diff = calories - targetCalories;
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
  /// WHY CALORIES ARE NOT ONE OF FOUR EQUAL BOXES
  /// ────────────────────────────────────────────
  /// They were, and on a real screen the number the whole feature is built
  /// around sat between carbs and fat at the same size, looking like an
  /// afterthought. Calories are what the coach's plan is written in and what
  /// the ranking sorts by; the other three are context for it.
  Widget _macros() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t('Per day', 'لكل يوم'),
            style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
          ),
          SizedBox(height: 0.8.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$_liveCalories',
                style: TextStyle(
                  fontSize: 30.sp,
                  fontWeight: FontWeight.w900,
                  color: NexusPalette.brand,
                  height: 1,
                  letterSpacing: -1,
                ),
              ),
              SizedBox(width: 1.5.w),
              Padding(
                padding: EdgeInsets.only(bottom: 0.4.h),
                child: Text(
                  L.t('kcal', 'سعرة'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: NexusPalette.muted,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          Row(
            children: [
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
        ],
      );

  Widget _macro(String value, String label, Color colour) => Expanded(
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.2.h),
          decoration: BoxDecoration(
            color: colour.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(2.6.w),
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
                style: TextStyle(fontSize: 12.5.sp, color: NexusPalette.muted),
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
  /// WHAT THE PRICE COVERS, SAID ONCE
  /// ────────────────────────────────
  /// The first version printed the kind label ("وجبة") and then "وجبة واحدة"
  /// underneath it — the same fact twice, which on screen read as a bug. A
  /// single meal now says so in one line; only a plan that actually spans
  /// days or repeats gets the breakdown, because only then is there anything
  /// the label does not already say.
  Widget _whatYouGet() {
    final days = product.durationDays;
    final meals = product.mealsPerDay;
    final simple = days == 1 && meals == 1;
    return _section(
      L.t('What you get', 'شو بتاخد'),
      Column(
        children: [
          _row(Icons.local_dining_rounded, product.kind.labelFor(L.isAr)),
          if (!simple) ...[
            if (days > 1)
              _row(Icons.event_rounded, L.t('$days days', '$days يوم')),
            _row(
              Icons.restaurant_rounded,
              L.t('$meals meals a day — ${days * meals} in total',
                  '$meals وجبات باليوم — ${days * meals} بالمجموع'),
            ),
          ],
        ],
      ),
    );
  }

  /// Description and ingredients in one card.
  ///
  /// They were two sections with two headings and two paragraphs, which is a
  /// lot of structure for what is usually one sentence each.
  Widget _about() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (product.description.trim().isNotEmpty) ...[
            Text(
              product.description,
              style: TextStyle(
                fontSize: 14.sp,
                height: 1.6,
                color: NexusPalette.ink,
              ),
            ),
            if (product.ingredients.trim().isNotEmpty) SizedBox(height: 1.2.h),
          ],
          if (product.ingredients.trim().isNotEmpty) ...[
            Text(
              L.t('Ingredients', 'المكوّنات'),
              style: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
            ),
            SizedBox(height: 0.3.h),
            Text(
              product.ingredients,
              style: TextStyle(
                fontSize: 14.sp,
                height: 1.6,
                color: NexusPalette.ink,
              ),
            ),
          ],
        ],
      );

  /// The kitchen's paid extras.
  ///
  /// Every tick moves the price AND the calorie figure above — which is why
  /// they were given calories in the model at all. An add-on that only moved
  /// the price would let a player build something well past their plan while
  /// the match line kept saying it fitted.
  Widget _options() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t('Add to it', 'ضيف عليها'),
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
            ),
          ),
          SizedBox(height: 0.6.h),
          ...product.options.map((o) {
            final on = _picked.contains(o.name);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(
                  () => on ? _picked.remove(o.name) : _picked.add(o.name)),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 0.9.h),
                child: Row(
                  children: [
                    Icon(
                      on
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 18.sp,
                      color: on ? NexusPalette.brand : NexusPalette.muted,
                    ),
                    SizedBox(width: 2.5.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            o.name,
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: NexusPalette.ink,
                            ),
                          ),
                          if (o.calories > 0)
                            Text(
                              L.t('+${o.calories} kcal',
                                  '+${o.calories} سعرة'),
                              style: TextStyle(
                                fontSize: 13.sp,
                                color: NexusPalette.muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      o.price > 0
                          ? '+${_money(o.price)} ${L.t('JD', 'د.أ')}'
                          : L.t('Free', 'مجاناً'),
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w800,
                        color: o.price > 0
                            ? NexusPalette.brand
                            : NexusPalette.good,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      );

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
              color: NexusPalette.ink,
            ),
          ),
          SizedBox(height: 1.h),
          TextField(
            controller: _note,
            maxLines: 2,
            style: TextStyle(fontSize: 14.sp, color: NexusPalette.ink),
            decoration: InputDecoration(
              hintText: L.t('e.g. no onions, extra spicy',
                  'مثلاً: بدون بصل، زيادة حرّ'),
              hintStyle: TextStyle(fontSize: 13.5.sp, color: NexusPalette.muted),
              filled: true,
              fillColor: NexusPalette.fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(2.6.w),
                borderSide: BorderSide.none,
              ),
              contentPadding: EdgeInsets.all(3.w),
            ),
          ),
          SizedBox(height: 0.8.h),
          Row(
            children: [
              Icon(Icons.health_and_safety_outlined,
                  size: 13.sp, color: NexusPalette.muted),
              SizedBox(width: 1.5.w),
              Expanded(
                child: Text(
                  L.t('Allergies are saved on your profile and sent with '
                      'every order — you do not need to repeat them here.',
                      'الحساسية محفوظة بحسابك وبتنبعت مع كل طلب — '
                      'ما بدّك تعيدها هون.'),
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: NexusPalette.muted,
                    height: 1.4,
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
                            color: NexusPalette.ink,
                          ),
                        ),
                        if (vendor.description.trim().isNotEmpty) ...[
                          SizedBox(height: 0.3.h),
                          Text(
                            vendor.description,
                            style: TextStyle(
                              fontSize: 13.5.sp,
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
              onPressed: () => widget.onOrder(_chosen, _note.text.trim()),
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
                L.t('Order — ${_money(_livePrice)} JD',
                    'اطلب — ${_money(_livePrice)} د.أ'),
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
