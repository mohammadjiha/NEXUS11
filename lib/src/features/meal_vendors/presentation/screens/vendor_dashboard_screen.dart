import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/vendor_image_service.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';
import '../widgets/vendor_image_guide.dart';
import '../widgets/vendor_settings_sheet.dart';
import 'vendor_menu_screen.dart';

/// What a meal kitchen sees when it opens NEXUS.
///
/// WHY THIS IS A SCREEN IN THE APP AND NOT A WEB PAGE
/// ──────────────────────────────────────────────────
/// A web page was the obvious build — no install, works on the kitchen's
/// laptop. It was rejected on request, and the request is defensible: orders
/// arrive while nobody is watching a browser tab. An account inside the app
/// gets push notifications on the phone in someone's apron, which is the only
/// way a lunch order placed at 11:40 gets cooked by 12:30.
///
/// WHAT THIS SCREEN DELIBERATELY CANNOT DO
/// ───────────────────────────────────────
/// It reads `mealOrders` filtered to this vendor and nothing else. It never
/// touches `users` or `gyms`, and the Firestore rules refuse it if it tries.
/// The order carries the four things a kitchen needs — name, phone, address,
/// note — copied into the document, so there is nothing to look up and no
/// door to leave ajar.
///
/// The gym's roster, its finances and every member who has not ordered food
/// are not hidden from this screen; they are unreachable from it.
class VendorDashboardScreen extends ConsumerStatefulWidget {
  const VendorDashboardScreen({super.key});

  @override
  ConsumerState<VendorDashboardScreen> createState() =>
      _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends ConsumerState<VendorDashboardScreen> {
  /// Which statuses the list is showing. Defaults to the ones that need a
  /// human — a kitchen opening this at 07:00 wants today's work, not an
  /// archive of everything it has ever cooked.
  bool _showDone = false;

  /// 0 = orders, 1 = menu.
  int _tab = 0;

  bool _logoUploading = false;
  bool _coverUploading = false;

  /// Picks a picture, uploads it, and points the kitchen's document at it.
  ///
  /// One method for both slots rather than two near-identical ones: the only
  /// difference between a logo and a cover here is which field takes the URL
  /// and which flag drives the spinner. Two copies would be two places to fix
  /// the day the error handling changes.
  ///
  /// [slot] is also the file name, so re-uploading REPLACES rather than piling
  /// up orphans — see VendorImageService.upload.
  Future<void> _pickImage(String vendorId, String slot) async {
    final busy = slot == 'logo' ? _logoUploading : _coverUploading;
    if (busy) return;

    final bytes = await pickVendorImage(
      context,
      slot == 'logo' ? VendorImageKind.logo : VendorImageKind.cover,
    );
    if (bytes == null || !mounted) return;

    void setBusy(bool v) => setState(() {
          if (slot == 'logo') {
            _logoUploading = v;
          } else {
            _coverUploading = v;
          }
        });

    setBusy(true);
    final url = await VendorImageService.upload(
      vendorId: vendorId,
      slot: slot,
      bytes: bytes,
    );
    if (!mounted) return;

    if (url == null) {
      setBusy(false);
      AppSnackbar.error(
        context,
        L.t('Could not upload the picture', 'تعذّر رفع الصورة'),
      );
      return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('vendors')
          .doc(vendorId)
          .update({slot == 'logo' ? 'logoUrl' : 'coverUrl': url});
    } catch (_) {
      // The file is up but the document did not take the URL — so the picture
      // exists and nothing points at it. Said out loud rather than left as a
      // picture that silently never changed.
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t('Uploaded, but could not save it', 'انرفعت، بس ما انحفظت'),
        );
      }
    }
    if (mounted) setBusy(false);
  }

  @override
  Widget build(BuildContext context) {
    final vid = ref.watch(_myVendorIdProvider);

    // REDESIGN — visual only. Every handler below (_pickImage, _setStatus,
    // _call), every provider and every piece of order content is unchanged.
    // What moved: light grey ground with white floating cards, a light header
    // instead of the black bar, pill filters, a stats strip, black primary
    // buttons and a floating tab bar — after the restaurant-app reference.
    return Scaffold(
      backgroundColor: NexusPalette.fill,
      bottomNavigationBar: _bottomNav(),
      body: SafeArea(
        bottom: false,
        child: vid.when(
          loading: () => const SkeletonListPage(count: 4),
          error: (_, _) => _problem(
            L.t('Could not load your kitchen', 'تعذّر تحميل مطبخك'),
          ),
          data: (vendorId) {
            if (vendorId == null || vendorId.isEmpty) {
              // Reachable: an account carrying role `vendor` but no vendorId
              // yet, between the super admin creating it and linking it.
              return _problem(
                L.t('This account is not linked to a kitchen yet',
                    'هذا الحساب لسا مش مربوط بمطبخ'),
              );
            }
            return Column(
              children: [
                _header(vendorId),
                // Orders first and default. A kitchen opens this because
                // something needs cooking; the menu is edited once a week at
                // most, so it does not get the landing spot.
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: _tab == 0
                        ? KeyedSubtree(
                            key: const ValueKey('orders'),
                            child: _orders(vendorId),
                          )
                        : KeyedSubtree(
                            key: const ValueKey('menu'),
                            child: VendorMenuScreen(vendorId: vendorId),
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ── Header ──────────────────────────────────────────────────────────────

  Widget _header(String vendorId) {
    final vendor = ref.watch(_vendorProvider(vendorId)).asData?.value;
    final hasCover = (vendor?.coverUrl ?? '').isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(5.w, 1.8.h, 5.w, 1.2.h),
      child: Row(
        children: [
          // Tap to change the logo. No separate settings screen for it: this
          // is the only picture a kitchen owns about itself, it is already on
          // screen, and the thing you tap to change a picture should be the
          // picture.
          Pressable(
            onTap: () => _pickImage(vendorId, 'logo'),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3.5.w),
                    boxShadow: _softShadow,
                  ),
                  child: VendorAvatar(
                    name: vendor?.name ?? '',
                    vendorId: vendorId,
                    logoUrl: vendor?.logoUrl ?? '',
                    size: 14.w,
                    radiusFactor: 0.25,
                  ),
                ),
                if (_logoUploading)
                  Positioned.fill(
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.black54,
                        borderRadius: BorderRadius.circular(3.5.w),
                      ),
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: 4.w,
                        height: 4.w,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  )
                else
                  PositionedDirectional(
                    bottom: -1.2.w,
                    end: -1.2.w,
                    child: Container(
                      padding: EdgeInsets.all(1.5.w),
                      decoration: BoxDecoration(
                        color: NexusPalette.brand,
                        shape: BoxShape.circle,
                        border: Border.all(color: NexusPalette.fill, width: 2),
                      ),
                      child: Icon(Icons.edit_rounded,
                          size: 15.sp, color: NexusPalette.ink),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: 3.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  L.t('Your kitchen', 'مطبخك'),
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    color: NexusPalette.muted,
                  ),
                ),
                Text(
                  vendor?.name ?? L.t('Kitchen', 'المطبخ'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800,
                    color: NexusPalette.ink,
                    letterSpacing: -0.6,
                  ),
                ),
              ],
            ),
          ),
          // Edit the kitchen's own details. Only once the document has loaded:
          // the sheet pre-fills from it, and an empty form saved by accident
          // would wipe the description.
          if (vendor != null) ...[
            Pressable(
              onTap: () => showVendorSettingsSheet(context, vendor),
              child: Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: _softShadow,
                ),
                alignment: Alignment.center,
                child: Icon(Icons.settings_rounded,
                    size: 19.sp, color: NexusPalette.ink),
              ),
            ),
            SizedBox(width: 2.w),
          ],
          // The banner players see at the top of this kitchen's page. Kept
          // as a labelled pill rather than a bare icon: it is the one action
          // on this screen a kitchen would not otherwise find.
          Pressable(
            onTap: () => _pickImage(vendorId, 'cover'),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(99),
                boxShadow: _softShadow,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _coverUploading
                        ? Icons.hourglass_top_rounded
                        : hasCover
                            ? Icons.image_rounded
                            : Icons.add_photo_alternate_outlined,
                    size: 19.sp,
                    color: NexusPalette.brand,
                  ),
                  SizedBox(width: 1.5.w),
                  Text(
                    _coverUploading
                        ? L.t('Uploading…', 'جارٍ الرفع…')
                        : L.t('Banner', 'الغلاف'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: NexusPalette.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Two pills in the style of the reference's category chips. Selected is
  /// solid ink with white text; the other is a white card — a choice, not a
  /// caption, so it keeps full-strength text.
  Widget _filterBar() {
    Widget pill(String label, bool selected, VoidCallback onTap) => Expanded(
          child: Pressable(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
              decoration: BoxDecoration(
                color: selected ? NexusPalette.ink : Colors.white,
                borderRadius: BorderRadius.circular(99),
                boxShadow: selected ? null : _softShadow,
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : NexusPalette.ink,
                ),
              ),
            ),
          ),
        );

    return Row(
      children: [
        pill(L.t('Active', 'قيد التنفيذ'), !_showDone,
            () => setState(() => _showDone = false)),
        SizedBox(width: 2.5.w),
        pill(L.t('Finished', 'منتهية'), _showDone,
            () => setState(() => _showDone = true)),
      ],
    );
  }

  /// Three counts across the top: what is waiting, what is on the stove,
  /// what went out. Counted from the same stream the list below reads —
  /// nothing extra is fetched.
  Widget _stats(int fresh, int cooking, int delivered) {
    // Each card is also a shortcut: tapping "new" or "in progress" shows the
    // active list, "delivered" shows the finished one. A number that invites
    // a tap and does nothing is a dead end.
    Widget card(int n, String label, IconData icon,
        {bool hot = false, required bool showDone}) {
      final body = Container(
        padding: EdgeInsets.fromLTRB(3.5.w, 1.6.h, 3.5.w, 1.6.h),
        decoration: BoxDecoration(
          color: hot ? NexusPalette.brand : Colors.white,
          borderRadius: BorderRadius.circular(4.5.w),
          boxShadow: hot ? null : _softShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Ink on brand, not white: white on #F97316 is 2.80:1.
            Container(
              width: 10.w,
              height: 10.w,
              decoration: BoxDecoration(
                color: hot
                    ? Colors.white.withValues(alpha: 0.35)
                    : NexusPalette.brand.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(icon,
                  size: 20.sp,
                  color: hot ? NexusPalette.ink : NexusPalette.brand),
            ),
            SizedBox(height: 1.2.h),
            _CountUp(
              n,
              style: TextStyle(
                fontSize: 20.sp,
                fontWeight: FontWeight.w800,
                color: NexusPalette.ink,
                height: 1,
              ),
            ),
            SizedBox(height: 0.4.h),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: hot ? NexusPalette.ink : NexusPalette.muted,
              ),
            ),
          ],
        ),
      );
      return Expanded(
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _showDone = showDone);
          },
          // Breathes while there is new work waiting — the one number on this
          // screen that means "stop what you are doing".
          child: _Pulse(active: hot, child: body),
        ),
      );
    }

    return Row(
      children: [
        card(fresh, L.t('New', 'جديدة'), Icons.notifications_active_rounded,
            hot: fresh > 0, showDone: false),
        SizedBox(width: 2.5.w),
        card(cooking, L.t('In progress', 'قيد التحضير'),
            Icons.local_fire_department_rounded,
            showDone: false),
        SizedBox(width: 2.5.w),
        card(delivered, L.t('Delivered', 'تم تسليمها'),
            Icons.check_circle_rounded,
            showDone: true),
      ],
    );
  }

  /// Floating dark tab bar, after the reference's bottom sheet style.
  Widget _bottomNav() {
    Widget item(int i, IconData icon, String label) {
      final on = _tab == i;
      return Expanded(
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _tab = i);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: EdgeInsets.symmetric(vertical: 1.4.h),
            decoration: BoxDecoration(
              color: on ? NexusPalette.brand : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon,
                    size: 20.sp,
                    color: on ? NexusPalette.ink : Colors.white70),
                SizedBox(width: 2.w),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: on ? NexusPalette.ink : Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SafeArea(
      top: false,
      child: Container(
        margin: EdgeInsets.fromLTRB(6.w, 0.6.h, 6.w, 1.4.h),
        padding: EdgeInsets.all(1.4.w),
        decoration: BoxDecoration(
          color: NexusPalette.ink,
          borderRadius: BorderRadius.circular(99),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          children: [
            item(0, Icons.receipt_long_rounded, L.t('Orders', 'الطلبات')),
            item(1, Icons.restaurant_menu_rounded, L.t('Menu', 'القائمة')),
          ],
        ),
      ),
    );
  }

  static final _softShadow = [
    BoxShadow(
      color: Colors.black.withValues(alpha: 0.05),
      blurRadius: 14,
      offset: const Offset(0, 4),
    ),
  ];

  // ── Orders ──────────────────────────────────────────────────────────────

  Widget _orders(String vendorId) {
    final stream = ref.watch(_vendorOrdersProvider(vendorId));
    return stream.when(
      loading: () => const SkeletonListPage(count: 4),
      error: (e, _) => _problem(
        L.t('Could not load orders', 'تعذّر تحميل الطلبات'),
      ),
      data: (all) {
        const done = {MealOrderStatus.delivered, MealOrderStatus.cancelled};
        final list = all
            .where((o) => done.contains(o.status) == _showDone)
            .toList();
        const cooking = {
          MealOrderStatus.accepted,
          MealOrderStatus.preparing,
          MealOrderStatus.outForDelivery,
        };
        return ListView(
          padding: EdgeInsets.fromLTRB(4.w, 0.6.h, 4.w, 3.h),
          children: [
            _stats(
              all.where((o) => o.status == MealOrderStatus.placed).length,
              all.where((o) => cooking.contains(o.status)).length,
              all.where((o) => o.status == MealOrderStatus.delivered).length,
            ),
            SizedBox(height: 2.h),
            _filterBar(),
            SizedBox(height: 1.8.h),
            if (list.isEmpty)
              Padding(
                padding: EdgeInsets.only(top: 5.h),
                child: _problem(
                  _showDone
                      ? L.t('Nothing finished yet', 'ما في طلبات منتهية')
                      : L.t('No orders right now', 'ما في طلبات حالياً'),
                  icon: Icons.receipt_long_outlined,
                ),
              )
            else
              // Keyed by order id: a card already on screen keeps its
              // element and does not re-animate when the stream updates; a
              // new order slides in, and that movement is the news.
              for (final (i, o) in list.indexed)
                _EnterAnimation(
                  key: ValueKey('order-${o.id}'),
                  index: i,
                  child: _orderCard(o),
                ),
          ],
        );
      },
    );
  }

  Widget _orderCard(MealOrder o) {
    final t = o.createdAt;
    final when = t == null
        ? ''
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final shortId = o.id.length >= 5 ? o.id.substring(0, 5).toUpperCase() : o.id;
    return Container(
      margin: EdgeInsets.only(bottom: 1.8.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: _softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 11.w,
                height: 11.w,
                decoration: BoxDecoration(
                  color: NexusPalette.brand.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(3.w),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.receipt_long_rounded,
                    size: 20.sp, color: NexusPalette.brand),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '#$shortId',
                      style: TextStyle(
                        fontSize: 15.5.sp,
                        fontWeight: FontWeight.w800,
                        color: NexusPalette.ink,
                      ),
                    ),
                    Text(
                      [
                        L.t('${o.itemCount} items', '${o.itemCount} صنف'),
                        if (when.isNotEmpty) when,
                      ].join(' · '),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        color: NexusPalette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                transitionBuilder: (c, a) => ScaleTransition(
                  scale: a,
                  child: FadeTransition(opacity: a, child: c),
                ),
                child: KeyedSubtree(
                  key: ValueKey(o.status),
                  child: _statusChip(o.status),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.6.h),

          // Every line, spelled out. An order is a cooking list before it is
          // a number — a kitchen reading "3 items · 26 JD" would have to open
          // something else to find out what to cook, and there is nothing
          // else to open.
          ...o.lines.map(
            (l) => Padding(
              padding: EdgeInsets.only(bottom: 0.5.h),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    constraints: BoxConstraints(minWidth: 8.w),
                    padding: EdgeInsets.symmetric(
                        horizontal: 1.6.w, vertical: 0.4.h),
                    decoration: BoxDecoration(
                      color: NexusPalette.ink,
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${l.quantity}×',
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.productName,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                            color: NexusPalette.ink,
                          ),
                        ),
                        // The extras are part of the instruction, not a price
                        // detail: a bowl with garlic bread is made
                        // differently from one without.
                        if (l.options.isNotEmpty)
                          Text(
                            '+ ${l.options.map((x) => x.name).join('، ')}',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              color: NexusPalette.muted,
                            ),
                          ),
                        // "No onions", attached to the dish it is about.
                        // Brand-coloured, not grey: it is an instruction, and
                        // a kitchen skimming a ticket must not read it as a
                        // caption.
                        if (l.note.trim().isNotEmpty)
                          Text(
                            '« ${l.note} »',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: NexusPalette.brand,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    l.lineTotal.toStringAsFixed(0),
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: NexusPalette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 0.6.h),
          Row(
            children: [
              Text(
                L.t('Total', 'المجموع'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                  color: NexusPalette.muted,
                ),
              ),
              const Spacer(),
              Text(
                '${o.totalAmount.toStringAsFixed(0)} ${L.t('JD', 'د.أ')}',
                style: TextStyle(
                  fontSize: 17.sp,
                  fontWeight: FontWeight.w800,
                  color: NexusPalette.ink,
                ),
              ),
            ],
          ),
          // ── The player's answer about the delivery ──────────────────────
          //
          // Read-only here, and that is the point: firestore.rules allows a
          // kitchen to write only ['status','deliveredAt','updatedAt'], so
          // `receipt` is a field this screen can show and cannot touch. The
          // kitchen learns what the customer said; it does not get to edit it.
          if (o.status == MealOrderStatus.delivered) ...[
            SizedBox(height: 1.2.h),
            _receiptBlock(o),
          ],
          // Above the customer block, not buried under it. This is the one
          // line on the ticket where getting it wrong hurts somebody, so it
          // is given the loudest treatment on the screen and placed where a
          // kitchen reads before it starts cooking rather than after.
          if (o.allergies.trim().isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: NexusPalette.bad.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(2.6.w),
                border: Border.all(
                  color: NexusPalette.bad.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded,
                      size: 19.sp, color: NexusPalette.bad),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L.t('Allergy', 'حساسية'),
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: NexusPalette.bad,
                          ),
                        ),
                        Text(
                          o.allergies,
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w800,
                            color: NexusPalette.ink,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          SizedBox(height: 1.4.h),

          // The four fields, and only these four — in an inset, like the
          // address card in the reference's checkout.
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(3.5.w, 1.4.h, 3.5.w, 0.6.h),
            decoration: BoxDecoration(
              color: NexusPalette.fill,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Column(
              children: [
                _line(Icons.person_outline_rounded, o.playerName),
                _line(Icons.location_on_outlined, o.address),
                if (o.note.trim().isNotEmpty)
                  _line(Icons.sticky_note_2_outlined, o.note),
                if (o.startDate != null)
                  _line(
                    Icons.event_outlined,
                    L.t('Starts ${_d(o.startDate!)}',
                        'يبدأ ${_d(o.startDate!)}'),
                  ),
              ],
            ),
          ),

          SizedBox(height: 1.6.h),
          Row(
            children: [
              // Calling the customer is the single most common action in a
              // delivery kitchen, so it is a button, not a number to copy.
              // Square icon button, after the reference's call button.
              Pressable(
                onTap: () {
                  HapticFeedback.lightImpact();
                  _call(o.phone);
                },
                child: Container(
                  width: 13.w,
                  height: 13.w,
                  decoration: BoxDecoration(
                    color: NexusPalette.good.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.phone_rounded,
                      size: 21.sp, color: NexusPalette.good),
                ),
              ),
              SizedBox(width: 2.5.w),
              Expanded(child: _advance(o)),
            ],
          ),
        ],
      ),
    );
  }

  /// The one button that moves an order forward.
  ///
  /// A kitchen should never be asked to pick a status from a list — it has
  /// one next step at any moment, and naming it removes the decision. The
  /// terminal states get no button at all.
  Widget _advance(MealOrder o) {
    final next = switch (o.status) {
      MealOrderStatus.placed => MealOrderStatus.accepted,
      MealOrderStatus.accepted => MealOrderStatus.preparing,
      MealOrderStatus.preparing => MealOrderStatus.outForDelivery,
      MealOrderStatus.outForDelivery => MealOrderStatus.delivered,
      _ => null,
    };
    if (next == null) return const SizedBox.shrink();

    final label = switch (next) {
      MealOrderStatus.accepted => L.t('Accept', 'اقبل الطلب'),
      MealOrderStatus.preparing => L.t('Start cooking', 'بدأ التحضير'),
      MealOrderStatus.outForDelivery => L.t('Out for delivery', 'طلع للتوصيل'),
      MealOrderStatus.delivered => L.t('Delivered', 'تم التسليم'),
      _ => '',
    };

    // Solid black, the reference's primary button. The previous solid brand
    // orange carried WHITE text — 2.80:1, below the 4.5:1 floor. White on
    // ink is 19:1.
    return _pill(
      icon: Icons.arrow_forward_rounded,
      label: label,
      color: NexusPalette.ink,
      filled: true,
      onTap: () {
        HapticFeedback.mediumImpact();
        _setStatus(o, next);
      },
    );
  }

  Future<void> _setStatus(MealOrder o, MealOrderStatus next) async {
    final isDelivery = next == MealOrderStatus.delivered;
    try {
      // status, updatedAt, and on the last step deliveredAt. The rules hold
      // the kitchen to exactly these three keys — deliberately NOT `receipt`,
      // which is the player's word and not the kitchen's.
      await FirebaseFirestore.instance
          .collection('mealOrders')
          .doc(o.id)
          .update({
        'status': next.id,
        // Written once, by the kitchen, and never touched again. This is what
        // the 24-hour auto-confirm counts from — not `updatedAt`, which moves
        // on every write and would let any later edit quietly restart the
        // player's window to object.
        if (isDelivery) 'deliveredAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // No notification is written from here.
      //
      // The player's "did it arrive?" prompt is raised by onMealDelivered in
      // functions/index.js, watching for exactly this status transition.
      //
      // Not a preference. firestore.rules has no clause that lets a kitchen
      // create a document under users/{uid}/notifications — every create
      // branch requires canManageGym() (same gym, and a kitchen has no
      // gymId), a chat thread, or a player writing to their own coach. A
      // write attempted here would be REFUSED, and refused inside a catch
      // that swallows it: no notification, no error, nothing to find later.
    } catch (e) {
      if (mounted) {
        AppSnackbar.error(
          context,
          L.t('Could not update the order', 'تعذّر تحديث الطلب'),
        );
      }
    }
  }

  /// What the customer said about a delivery this kitchen marked done.
  ///
  /// Three states, three different things a kitchen needs to do:
  ///   pending   — nothing yet; say so plainly rather than implying agreement
  ///   confirmed — closed, no action
  ///   disputed  — a complaint, with the customer's own words if they wrote
  ///               any, and loud enough to be acted on
  Widget _receiptBlock(MealOrder o) {
    final isAr = L.isAr;
    final (Color c, IconData icon, String text) = switch (o.receipt) {
      MealReceipt.pending => (
          NexusPalette.muted,
          Icons.hourglass_empty_rounded,
          isAr
              ? 'بانتظار تأكيد العميل — يتأكّد تلقائياً بعد ٢٤ ساعة'
              : 'Awaiting the customer — auto-confirms after 24 hours',
        ),
      MealReceipt.confirmed => (
          NexusPalette.good,
          Icons.check_circle_rounded,
          isAr ? 'العميل أكّد الاستلام' : 'Customer confirmed receipt',
        ),
      MealReceipt.disputed => (
          NexusPalette.bad,
          Icons.flag_rounded,
          isAr ? 'العميل بلّغ إنه ما وصله' : 'Customer reports it never arrived',
        ),
    };

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(2.6.w),
        border: o.receipt == MealReceipt.disputed
            ? Border.all(color: c.withValues(alpha: 0.45), width: 1.4)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18.sp, color: c),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: c,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          // Verbatim, never summarised. This is the customer's account of
          // what happened, and it is the only part of the ticket the kitchen
          // did not write itself.
          if (o.disputeNote.trim().isNotEmpty) ...[
            SizedBox(height: 0.8.h),
            Text(
              '«${o.disputeNote}»',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
                color: NexusPalette.ink,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _call(String phone) async {
    final e164 = normalizePhone(phone);
    if (!isUsablePhone(e164)) {
      AppSnackbar.error(
        context,
        L.t('No phone number on this order', 'ما في رقم على هذا الطلب'),
      );
      return;
    }
    final uri = Uri.parse('tel:$e164');
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        AppSnackbar.error(context, L.t('Could not dial', 'تعذّر الاتصال'));
      }
    } catch (_) {
      if (mounted) {
        AppSnackbar.error(context, L.t('Could not dial', 'تعذّر الاتصال'));
      }
    }
  }

  // ── Pieces ──────────────────────────────────────────────────────────────

  Widget _line(IconData icon, String text) => Padding(
        padding: EdgeInsets.only(bottom: 0.8.h),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 17.sp, color: NexusPalette.muted),
            SizedBox(width: 2.w),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 14.sp, color: NexusPalette.ink),
              ),
            ),
          ],
        ),
      );

  Widget _statusChip(MealOrderStatus s) {
    final color = switch (s) {
      MealOrderStatus.placed => NexusPalette.brand,
      MealOrderStatus.delivered => NexusPalette.good,
      MealOrderStatus.cancelled => NexusPalette.bad,
      _ => const Color(0xFF3A3A3C),
    };
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        s.labelFor(L.isAr),
        style: TextStyle(
          fontSize: 12.5.sp,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    bool filled = false,
  }) =>
      Pressable(
        onTap: onTap,
        child: Container(
          height: 13.w,
          padding: EdgeInsets.symmetric(horizontal: 4.w),
          decoration: BoxDecoration(
            color: filled ? color : color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(3.5.w),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 18.sp, color: filled ? Colors.white : color),
              SizedBox(width: 1.5.w),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: filled ? Colors.white : color,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _problem(String text, {IconData icon = Icons.error_outline_rounded}) =>
      Center(
        child: Padding(
          padding: EdgeInsets.all(8.w),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 46.sp, color: NexusPalette.line),
              SizedBox(height: 1.5.h),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15.5.sp, color: NexusPalette.muted),
              ),
            ],
          ),
        ),
      );

  static String _d(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

// ── Data ────────────────────────────────────────────────────────────────────

/// This account's vendorId, read from its own user document.
///
/// Not cached in the auth notifier: it is read once per session by one screen,
/// and putting it in global auth state would mean every other screen carries a
/// field that only a kitchen ever uses.
final _myVendorIdProvider = FutureProvider.autoDispose<String?>((ref) async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return null;
  final snap =
      await FirebaseFirestore.instance.collection('users').doc(uid).get();
  return snap.data()?['vendorId'] as String?;
});

final _vendorProvider =
    StreamProvider.autoDispose.family<MealVendor?, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('vendors')
      .doc(vid)
      .snapshots()
      .map((d) => d.exists ? MealVendor.fromMap(d.id, d.data()!) : null);
});

/// Every order for THIS kitchen.
///
/// The `where` is not a filter for convenience — it is what makes the query
/// legal. Firestore evaluates the rules against every document a query would
/// return, so an unconstrained read of `mealOrders` is refused outright
/// rather than quietly trimmed.
final _vendorOrdersProvider =
    StreamProvider.autoDispose.family<List<MealOrder>, String>((ref, vid) {
  return FirebaseFirestore.instance
      .collection('mealOrders')
      .where('vendorId', isEqualTo: vid)
      .orderBy('createdAt', descending: true)
      .limit(200)
      .snapshots()
      .map((q) =>
          q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList());
});


// ── Motion ──────────────────────────────────────────────────────────────────

/// Fades and slides a card up the first time it is built.
///
/// TweenAnimationBuilder runs once per element, so with a stable key a card
/// animates when it first appears and never again — the stream rebuilding
/// the list every few seconds does not set everything bouncing.
class _EnterAnimation extends StatelessWidget {
  const _EnterAnimation({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        // A short stagger for the first screenful; capped so a long list
        // does not make the last card wait.
        duration: Duration(milliseconds: 360 + index.clamp(0, 5) * 70),
        curve: Curves.easeOutCubic,
        builder: (_, t, c) => Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, (1 - t) * 24), child: c),
        ),
        child: child,
      );
}

/// A number that counts to its value, and from its old value to a new one.
///
/// With only `end` changing, TweenAnimationBuilder starts from wherever it
/// currently is — so 2 → 3 ticks up by one instead of restarting from zero.
class _CountUp extends StatelessWidget {
  const _CountUp(this.value, {required this.style});

  final int value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.toDouble()),
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text('${v.round()}', style: style),
      );
}

/// A slow, small breath while [active]. Stops completely when it is not, so
/// an idle screen is not burning frames on a card that means nothing.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    if (widget.active && !_c.isAnimating) {
      _c.repeat(reverse: true);
    } else if (!widget.active && _c.isAnimating) {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: Tween(begin: 1.0, end: 1.035)
            .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
        child: widget.child,
      );
}
