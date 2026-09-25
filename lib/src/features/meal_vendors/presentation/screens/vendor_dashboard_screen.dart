import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../data/vendor_image_service.dart';
import '../../domain/models/meal_vendor_models.dart';
import '../widgets/vendor_avatar.dart';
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

    final bytes = await VendorImageService.pickAndShrink();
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

    return Scaffold(
      backgroundColor: Colors.white,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        backgroundColor: Colors.white,
        indicatorColor: NexusPalette.brand.withValues(alpha: 0.15),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.receipt_long_outlined),
            selectedIcon:
                const Icon(Icons.receipt_long_rounded, color: NexusPalette.brand),
            label: L.t('Orders', 'الطلبات'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.restaurant_menu_outlined),
            selectedIcon: const Icon(Icons.restaurant_menu_rounded,
                color: NexusPalette.brand),
            label: L.t('Menu', 'القائمة'),
          ),
        ],
      ),
      body: SafeArea(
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
                if (_tab == 0) ...[
                  _filterBar(),
                  Expanded(child: _orders(vendorId)),
                ] else
                  Expanded(child: VendorMenuScreen(vendorId: vendorId)),
              ],
            );
          },
        ),
      ),
    );
  }

  // ── Header ──────────────────────────────────────────────────────────────

  Widget _header(String vendorId) {
    final vendor = ref.watch(_vendorProvider(vendorId));
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 2.h),
      color: NexusPalette.ink,
      child: Row(
        children: [
          // Tap to change the logo. No separate settings screen for it: this
          // is the only picture a kitchen owns about itself, it is already on
          // screen, and the thing you tap to change a picture should be the
          // picture.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _pickImage(vendorId, 'logo'),
            child: Stack(
              alignment: Alignment.bottomLeft,
              children: [
                VendorAvatar(
                  name: vendor.asData?.value?.name ?? '',
                  vendorId: vendorId,
                  logoUrl: vendor.asData?.value?.logoUrl ?? '',
                  size: 12.w,
                  radiusFactor: 0.25,
                ),
                if (_logoUploading)
                  Container(
                    width: 12.w,
                    height: 12.w,
                    color: Colors.black54,
                    alignment: Alignment.center,
                    child: SizedBox(
                      width: 4.w,
                      height: 4.w,
                      child: const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  Container(
                    padding: EdgeInsets.all(0.6.w),
                    decoration: const BoxDecoration(
                      color: NexusPalette.brand,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.edit_rounded,
                        size: 9.sp, color: NexusPalette.ink),
                  ),
              ],
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vendor.asData?.value?.name ?? L.t('Kitchen', 'المطبخ'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
                // Was the static word "Orders". Replaced with the one action
                // a kitchen cannot find anywhere else on this screen: the
                // banner players see at the top of its page. A label that
                // never changes was not worth the line.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _pickImage(vendorId, 'cover'),
                  child: Row(
                    children: [
                      Icon(
                        _coverUploading
                            ? Icons.hourglass_top_rounded
                            : (vendor.asData?.value?.coverUrl ?? '').isEmpty
                                ? Icons.add_photo_alternate_outlined
                                : Icons.image_rounded,
                        size: 12.sp,
                        color: NexusPalette.brand,
                      ),
                      SizedBox(width: 1.5.w),
                      Text(
                        _coverUploading
                            ? L.t('Uploading…', 'جارٍ الرفع…')
                            : (vendor.asData?.value?.coverUrl ?? '').isEmpty
                                ? L.t('Add a banner', 'أضف صورة غلاف')
                                : L.t('Change banner', 'غيّر صورة الغلاف'),
                        style: TextStyle(
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.w700,
                          color: NexusPalette.brand,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterBar() {
    Widget tab(String label, bool selected, VoidCallback onTap) => Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.4.h),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: selected ? NexusPalette.brand : Colors.transparent,
                    width: 2.5,
                  ),
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5.sp,
                  fontWeight: FontWeight.w800,
                  // Same contrast rule as the community tabs: the unselected
                  // side is a choice, not a caption, so it does not get
                  // caption grey.
                  color: selected ? NexusPalette.ink : const Color(0xFF3A3A3C),
                ),
              ),
            ),
          ),
        );

    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: NexusPalette.line)),
      ),
      child: Row(
        children: [
          tab(L.t('Active', 'قيد التنفيذ'), !_showDone,
              () => setState(() => _showDone = false)),
          tab(L.t('Finished', 'منتهية'), _showDone,
              () => setState(() => _showDone = true)),
        ],
      ),
    );
  }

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
        if (list.isEmpty) {
          return _problem(
            _showDone
                ? L.t('Nothing finished yet', 'ما في طلبات منتهية')
                : L.t('No orders right now', 'ما في طلبات حالياً'),
            icon: Icons.receipt_long_outlined,
          );
        }
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 10.h),
          itemCount: list.length,
          itemBuilder: (_, i) => _orderCard(list[i]),
        );
      },
    );
  }

  Widget _orderCard(MealOrder o) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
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
              Expanded(
                child: Text(
                  L.t('${o.itemCount} items', '${o.itemCount} صنف'),
                  style: TextStyle(
                    fontSize: 15.5.sp,
                    fontWeight: FontWeight.w900,
                    color: NexusPalette.ink,
                  ),
                ),
              ),
              _statusChip(o.status),
            ],
          ),
          SizedBox(height: 0.8.h),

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
                  Text(
                    '${l.quantity}×',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w900,
                      color: NexusPalette.brand,
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.productName,
                          style: TextStyle(
                            fontSize: 13.5.sp,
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
                              fontSize: 13.sp,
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
                              fontSize: 13.sp,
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
                      fontSize: 13.5.sp,
                      color: NexusPalette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            '${L.t('Total', 'المجموع')} ${o.totalAmount.toStringAsFixed(0)} ${L.t('JD', 'د.أ')}',
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w900,
              color: NexusPalette.ink,
            ),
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
                      size: 16.sp, color: NexusPalette.bad),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L.t('Allergy', 'حساسية'),
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w900,
                            color: NexusPalette.bad,
                          ),
                        ),
                        Text(
                          o.allergies,
                          style: TextStyle(
                            fontSize: 13.5.sp,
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

          Divider(height: 3.h, color: NexusPalette.line),

          // The four fields, and only these four.
          _line(Icons.person_outline_rounded, o.playerName),
          _line(Icons.location_on_outlined, o.address),
          if (o.note.trim().isNotEmpty)
            _line(Icons.sticky_note_2_outlined, o.note),
          if (o.startDate != null)
            _line(
              Icons.event_outlined,
              L.t('Starts ${_d(o.startDate!)}', 'يبدأ ${_d(o.startDate!)}'),
            ),

          SizedBox(height: 1.4.h),
          Row(
            children: [
              // Calling the customer is the single most common action in a
              // delivery kitchen, so it is a button, not a number to copy.
              _pill(
                icon: Icons.phone_rounded,
                label: L.t('Call', 'اتصال'),
                color: NexusPalette.good,
                onTap: () => _call(o.phone),
              ),
              SizedBox(width: 2.w),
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

    return _pill(
      icon: Icons.arrow_forward_rounded,
      label: label,
      color: NexusPalette.brand,
      filled: true,
      onTap: () => _setStatus(o, next),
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
              Icon(icon, size: 15.sp, color: c),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 13.5.sp,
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
                fontSize: 13.5.sp,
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
            Icon(icon, size: 15.sp, color: NexusPalette.muted),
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
          fontSize: 13.sp,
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
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
          decoration: BoxDecoration(
            color: filled ? color : color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(2.6.w),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 15.sp, color: filled ? Colors.white : color),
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
              Icon(icon, size: 30.sp, color: NexusPalette.line),
              SizedBox(height: 1.5.h),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15.sp, color: NexusPalette.muted),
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
