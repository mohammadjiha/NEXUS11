import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_design.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/app_snackbar.dart';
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
/// DESIGN SYSTEM PILOT
/// ───────────────────
/// The first screen built only from core/design (tokens + components). No
/// font size, radius, colour, shadow or duration is typed in this file; if
/// one is needed it goes into nexus_tokens.dart with a name. Handlers,
/// providers and order content are unchanged from the previous version.
class VendorDashboardScreen extends ConsumerStatefulWidget {
  const VendorDashboardScreen({super.key});

  @override
  ConsumerState<VendorDashboardScreen> createState() =>
      _VendorDashboardScreenState();
}

class _VendorDashboardScreenState extends ConsumerState<VendorDashboardScreen> {
  /// Which statuses the list is showing. Null = the ones that need a human —
  /// a kitchen opening this at 07:00 wants today's work, not an archive.
  _Filter? _filter;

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
    return Scaffold(
      backgroundColor: NxColor.ground,
      bottomNavigationBar: _bottomNav(),
      body: SafeArea(
        bottom: false,
        child: vid.when(
          loading: () => const SkeletonListPage(count: 4),
          error: (_, _) =>
              _problem(L.t('Could not load your kitchen', 'تعذّر تحميل مطبخك')),
          data: (vendorId) {
            if (vendorId == null || vendorId.isEmpty) {
              // Reachable: an account carrying role `vendor` but no vendorId
              // yet, between the super admin creating it and linking it.
              return _problem(
                L.t(
                  'This account is not linked to a kitchen yet',
                  'هذا الحساب لسا مش مربوط بمطبخ',
                ),
              );
            }
            return Column(
              children: [
                _header(vendorId),
                // Orders first and default. A kitchen opens this because
                // something needs cooking; the menu is edited once a week.
                Expanded(
                  child: AnimatedSwitcher(
                    duration: NxMotion.base,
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
    return Padding(
      padding: EdgeInsets.fromLTRB(
        NxSpace.lg,
        NxSpace.md,
        NxSpace.lg,
        NxSpace.sm,
      ),
      child: Row(
        children: [
          // Tap the logo to change it — the thing you tap to change a
          // picture should be the picture.
          Pressable(
            onTap: () => _pickImage(vendorId, 'logo'),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  decoration: BoxDecoration(
                    borderRadius: NxRadius.mdAll,
                    boxShadow: NxShadow.card,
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
                        borderRadius: NxRadius.mdAll,
                      ),
                      alignment: Alignment.center,
                      child: SizedBox.square(
                        dimension: NxSpace.md,
                        child: const CircularProgressIndicator(
                          strokeWidth: 2,
                          color: NxColor.onInk,
                        ),
                      ),
                    ),
                  )
                else
                  PositionedDirectional(
                    bottom: -NxSpace.xxs,
                    end: -NxSpace.xxs,
                    child: Container(
                      padding: EdgeInsets.all(NxSpace.xxs * 1.5),
                      decoration: BoxDecoration(
                        color: NxColor.brand,
                        shape: BoxShape.circle,
                        border: Border.all(color: NxColor.ground, width: 2),
                      ),
                      child: Icon(
                        Icons.edit_rounded,
                        size: NxIconSize.xs,
                        color: NxColor.onBrand,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: NxSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  vendor?.name ?? L.t('Kitchen', 'المطبخ'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NxType.display,
                ),
                // Whether players can see this kitchen right now — a paused
                // kitchen used to see a dashboard identical to a live one.
                if (vendor != null) ...[
                  SizedBox(height: NxSpace.xxs),
                  _visibility(vendor.isActive),
                ],
              ],
            ),
          ),
          // Only once the document has loaded: the sheets pre-fill from it.
          if (vendor != null)
            NxIconButton(
              icon: Icons.settings_rounded,
              circle: true,
              size: 11.w,
              semanticLabel: L.t('Settings', 'الإعدادات'),
              onTap: () => showVendorSettingsSheet(
                context,
                vendor,
                // The picker and its upload spinner live in this State, so
                // the sheet borrows them rather than copying them.
                onChangeCover: () => _pickImage(vendorId, 'cover'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _visibility(bool live) {
    final c = live ? NxColor.good : NxColor.bad;
    return Row(
      children: [
        Container(
          width: NxSpace.xs,
          height: NxSpace.xs,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        SizedBox(width: NxSpace.xs),
        Flexible(
          child: Text(
            live
                ? L.t('Visible to players', 'ظاهر للاعبين')
                : L.t('Paused — contact NEXUS', 'موقوف — تواصل مع الإدارة'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.caption.copyWith(fontWeight: NxType.strong, color: c),
          ),
        ),
      ],
    );
  }

  /// Three counts that are also the filter. Tap a card to narrow the list to
  /// it; tap again to go back to every order in progress. One control for one
  /// decision (Hick's law) — the old pill row that duplicated it is gone.
  Widget _stats(int fresh, int cooking, int doneToday) {
    Widget card(
      _Filter f,
      int n,
      String label,
      IconData icon, {
      bool hot = false,
    }) {
      final selected = _filter == f;
      return Expanded(
        child: NxPulse(
          active: hot,
          child: NxCard(
            color: hot ? NxColor.brand : null,
            selected: selected,
            padding: EdgeInsets.all(NxSpace.sm),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _filter = selected ? null : f);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NxIconTile(icon, circle: true, onFill: hot),
                SizedBox(height: NxSpace.sm),
                NxCountUp(n),
                SizedBox(height: NxSpace.xxs),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NxType.caption.copyWith(
                    fontWeight: NxType.strong,
                    color: hot ? NxColor.onBrand : NxColor.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        card(
          _Filter.fresh,
          fresh,
          L.t('New', 'جديدة'),
          Icons.notifications_active_rounded,
          hot: fresh > 0,
        ),
        SizedBox(width: NxSpace.xs),
        card(
          _Filter.cooking,
          cooking,
          L.t('Active', 'شغّالة'),
          Icons.local_fire_department_rounded,
        ),
        SizedBox(width: NxSpace.xs),
        card(
          _Filter.done,
          doneToday,
          L.t('Done today', 'خلصت اليوم'),
          Icons.check_circle_rounded,
        ),
      ],
    );
  }

  /// Says what the list is showing — a filter you cannot see is one you
  /// forget you set.
  Widget _listTitle(int count) => NxSectionHeader(
    switch (_filter) {
      null => L.t('In progress', 'الطلبات الشغّالة'),
      _Filter.fresh => L.t('New orders', 'الطلبات الجديدة'),
      _Filter.cooking => L.t('Being prepared', 'قيد التجهيز والتوصيل'),
      _Filter.done => L.t('Finished', 'المنتهية'),
    },
    count: count,
    actionLabel: _filter == null ? null : L.t('Show all', 'عرض الكل'),
    onAction: () => setState(() => _filter = null),
  );

  /// Floating dark tab bar.
  Widget _bottomNav() {
    Widget item(int i, IconData icon, String label) {
      final on = _tab == i;
      final fg = on ? NxColor.onBrand : NxColor.onInkMuted;
      return Expanded(
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _tab = i);
          },
          child: AnimatedContainer(
            duration: NxMotion.fast,
            padding: EdgeInsets.symmetric(vertical: NxSpace.sm),
            decoration: BoxDecoration(
              color: on ? NxColor.brand : Colors.transparent,
              borderRadius: NxRadius.pillAll,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: NxIconSize.md, color: fg),
                SizedBox(width: NxSpace.xs),
                Text(
                  label,
                  style: NxType.body.copyWith(
                    fontWeight: NxType.strong,
                    color: fg,
                    height: 1.2,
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
        margin: EdgeInsets.fromLTRB(
          NxSpace.xl,
          NxSpace.xxs,
          NxSpace.xl,
          NxSpace.sm,
        ),
        padding: EdgeInsets.all(NxSpace.xxs * 1.5),
        decoration: BoxDecoration(
          color: NxColor.ink,
          borderRadius: NxRadius.pillAll,
          boxShadow: NxShadow.floating,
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

  // ── Orders ──────────────────────────────────────────────────────────────

  Widget _orders(String vendorId) {
    final stream = ref.watch(_vendorOrdersProvider(vendorId));
    return stream.when(
      loading: () => const SkeletonListPage(count: 4),
      error: (e, _) =>
          _problem(L.t('Could not load orders', 'تعذّر تحميل الطلبات')),
      data: (all) {
        const done = {MealOrderStatus.delivered, MealOrderStatus.cancelled};
        const cooking = {
          MealOrderStatus.accepted,
          MealOrderStatus.preparing,
          MealOrderStatus.outForDelivery,
        };
        final list = all
            .where(
              (o) => switch (_filter) {
                null => !done.contains(o.status),
                _Filter.fresh => o.status == MealOrderStatus.placed,
                _Filter.cooking => cooking.contains(o.status),
                _Filter.done => done.contains(o.status),
              },
            )
            .toList();
        final now = DateTime.now();
        bool today(DateTime? d) =>
            d != null &&
            d.year == now.year &&
            d.month == now.month &&
            d.day == now.day;
        final doneToday = all
            .where(
              (o) =>
                  o.status == MealOrderStatus.delivered &&
                  today(o.deliveredAt ?? o.updatedAt),
            )
            .length;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            NxSpace.gutter,
            NxSpace.xxs,
            NxSpace.gutter,
            NxSpace.xl,
          ),
          children: [
            _stats(
              all.where((o) => o.status == MealOrderStatus.placed).length,
              all.where((o) => cooking.contains(o.status)).length,
              doneToday,
            ),
            SizedBox(height: NxSpace.lg),
            _listTitle(list.length),
            SizedBox(height: NxSpace.sm),
            if (list.isEmpty)
              _emptyState(vendorId)
            else
              // Keyed by order id: a card already on screen keeps its
              // element and does not re-animate when the stream updates; a
              // new order slides in, and that movement is the news.
              for (final (i, o) in list.indexed)
                NxEnter(
                  key: ValueKey('order-${o.id}'),
                  index: i,
                  child: _orderCard(o),
                ),
          ],
        );
      },
    );
  }

  /// Not a dead end. A kitchen with nothing on its menu can never receive an
  /// order, so it is told what to do, with the button to do it.
  Widget _emptyState(String vendorId) {
    final dishes = ref.watch(_activeDishCountProvider(vendorId)).asData?.value;
    if (_filter == _Filter.done) {
      return NxEmptyState(
        icon: Icons.receipt_long_outlined,
        message: L.t('Nothing finished yet', 'ما في طلبات منتهية'),
      );
    }
    if (dishes == 0) {
      return NxEmptyState(
        accent: true,
        icon: Icons.restaurant_menu_rounded,
        title: L.t('Add your first dish', 'أضف أول صنف'),
        message: L.t(
          'Players can only order what is on your menu',
          'اللاعبين ما بيقدروا يطلبوا إلا الأصناف يلي بقائمتك',
        ),
        actionLabel: L.t('Open the menu', 'افتح القائمة'),
        actionIcon: Icons.add_rounded,
        onAction: () => setState(() => _tab = 1),
      );
    }
    return NxEmptyState(
      icon: Icons.notifications_none_rounded,
      message: L.t(
        "No orders right now — you'll get a notification when one arrives",
        'ما في طلبات هلأ — رح يوصلك إشعار أول ما حدا يطلب',
      ),
    );
  }

  Widget _orderCard(MealOrder o) {
    final t = o.createdAt;
    final when = t == null
        ? ''
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final shortId = o.id.length >= 5
        ? o.id.substring(0, 5).toUpperCase()
        : o.id;
    return NxCard(
      margin: EdgeInsets.only(bottom: NxSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const NxIconTile(Icons.receipt_long_rounded),
              SizedBox(width: NxSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('#$shortId', style: NxType.heading),
                    Text(
                      [
                        L.t('${o.itemCount} items', '${o.itemCount} صنف'),
                        if (when.isNotEmpty) when,
                      ].join(' · '),
                      style: NxType.caption,
                    ),
                  ],
                ),
              ),
              AnimatedSwitcher(
                duration: NxMotion.base,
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
          SizedBox(height: NxSpace.md),

          // Every line, spelled out — an order is a cooking list before it
          // is a number.
          ...o.lines.map(
            (l) => Padding(
              padding: EdgeInsets.only(bottom: NxSpace.xs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NxBadge('${l.quantity}×'),
                  SizedBox(width: NxSpace.xs),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.productName,
                          style: NxType.body.copyWith(
                            fontWeight: NxType.emphasis,
                          ),
                        ),
                        // The extras are part of the instruction.
                        if (l.options.isNotEmpty)
                          Text(
                            '+ ${l.options.map((x) => x.name).join('، ')}',
                            style: NxType.caption,
                          ),
                        // "No onions" — brandInk, not grey: an instruction,
                        // not a caption. (Was brand orange, 2.8:1 on white.)
                        if (l.note.trim().isNotEmpty)
                          Text(
                            '« ${l.note} »',
                            style: NxType.caption.copyWith(
                              fontWeight: NxType.strong,
                              color: NxColor.brandInk,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    l.lineTotal.toStringAsFixed(0),
                    style: NxType.body.copyWith(color: NxColor.muted),
                  ),
                ],
              ),
            ),
          ),
          Divider(height: NxSpace.md, thickness: 1, color: NxColor.ground),
          Row(
            children: [
              Text(
                L.t('Total', 'المجموع'),
                style: NxType.body.copyWith(
                  fontWeight: NxType.emphasis,
                  color: NxColor.muted,
                ),
              ),
              const Spacer(),
              Text(
                '${o.totalAmount.toStringAsFixed(0)} ${L.t('JD', 'د.أ')}',
                style: NxType.title,
              ),
            ],
          ),
          // The player's answer about the delivery. Read-only: the rules let
          // a kitchen write only status/deliveredAt/updatedAt.
          if (o.status == MealOrderStatus.delivered) ...[
            SizedBox(height: NxSpace.sm),
            _receiptBlock(o),
          ],
          // Above the customer block: the one line where getting it wrong
          // hurts somebody gets the loudest treatment on the screen.
          if (o.allergies.trim().isNotEmpty) ...[
            SizedBox(height: NxSpace.sm),
            NxNotice(
              color: NxColor.bad,
              icon: Icons.warning_amber_rounded,
              title: L.t('Allergy', 'حساسية'),
              text: o.allergies,
              urgent: true,
            ),
          ],

          SizedBox(height: NxSpace.sm),

          // The four fields, and only these four.
          NxInset(
            padding: EdgeInsets.fromLTRB(
              NxSpace.sm,
              NxSpace.sm,
              NxSpace.sm,
              NxSpace.xxs,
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
                    L.t(
                      'Starts ${_d(o.startDate!)}',
                      'يبدأ ${_d(o.startDate!)}',
                    ),
                  ),
              ],
            ),
          ),

          SizedBox(height: NxSpace.md),
          Row(
            children: [
              // Calling the customer is the most common action in a delivery
              // kitchen, so it is a button, not a number to copy.
              NxIconButton(
                icon: Icons.phone_rounded,
                color: NxColor.good,
                tinted: true,
                semanticLabel: L.t('Call customer', 'اتصل بالزبون'),
                onTap: () {
                  HapticFeedback.lightImpact();
                  _call(o.phone);
                },
              ),
              SizedBox(width: NxSpace.xs),
              Expanded(child: _advance(o)),
            ],
          ),
        ],
      ),
    );
  }

  /// The one button that moves an order forward — the kitchen has one next
  /// step at any moment, and naming it removes the decision.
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

    return NxButton(
      label: label,
      icon: Icons.arrow_forward_rounded,
      haptic: false,
      onPressed: () {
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
      await FirebaseFirestore.instance.collection('mealOrders').doc(o.id).update(
        {
          'status': next.id,
          // Written once, by the kitchen, and never touched again. This is what
          // the 24-hour auto-confirm counts from — not `updatedAt`, which moves
          // on every write and would let any later edit quietly restart the
          // player's window to object.
          if (isDelivery) 'deliveredAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );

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

  /// What the customer said about a delivery this kitchen marked done:
  ///   pending   — nothing yet; said plainly rather than implying agreement
  ///   confirmed — closed, no action
  ///   disputed  — a complaint, in the customer's own words, outlined
  Widget _receiptBlock(MealOrder o) {
    final isAr = L.isAr;
    final (Color c, IconData icon, String text) = switch (o.receipt) {
      MealReceipt.pending => (
        NxColor.muted,
        Icons.hourglass_empty_rounded,
        isAr
            ? 'بانتظار تأكيد العميل — يتأكّد تلقائياً بعد ٢٤ ساعة'
            : 'Awaiting the customer — auto-confirms after 24 hours',
      ),
      MealReceipt.confirmed => (
        NxColor.good,
        Icons.check_circle_rounded,
        isAr ? 'العميل أكّد الاستلام' : 'Customer confirmed receipt',
      ),
      MealReceipt.disputed => (
        NxColor.bad,
        Icons.flag_rounded,
        isAr ? 'العميل بلّغ إنه ما وصله' : 'Customer reports it never arrived',
      ),
    };
    return NxNotice(
      color: c,
      icon: icon,
      text: text,
      // Verbatim, never summarised — the customer's account.
      detail: o.disputeNote,
      urgent: o.receipt == MealReceipt.disputed,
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
    padding: EdgeInsets.only(bottom: NxSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: NxIconSize.sm, color: NxColor.muted),
        SizedBox(width: NxSpace.xs),
        Expanded(child: Text(text, style: NxType.body)),
      ],
    ),
  );

  Widget _statusChip(MealOrderStatus s) => NxChip(
    s.labelFor(L.isAr),
    color: switch (s) {
      // brandInk, not brand: this is text on a pale tint.
      MealOrderStatus.placed => NxColor.brandInk,
      MealOrderStatus.delivered => NxColor.good,
      MealOrderStatus.cancelled => NxColor.bad,
      _ => NxColor.neutral,
    },
  );

  Widget _problem(String text, {IconData icon = Icons.error_outline_rounded}) =>
      Center(
        child: NxEmptyState(icon: icon, message: text),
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
  final snap = await FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .get();
  return snap.data()?['vendorId'] as String?;
});

final _vendorProvider = StreamProvider.autoDispose.family<MealVendor?, String>((
  ref,
  vid,
) {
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
final _vendorOrdersProvider = StreamProvider.autoDispose
    .family<List<MealOrder>, String>((ref, vid) {
      return FirebaseFirestore.instance
          .collection('mealOrders')
          .where('vendorId', isEqualTo: vid)
          .orderBy('createdAt', descending: true)
          .limit(200)
          .snapshots()
          .map(
            (q) =>
                q.docs.map((d) => MealOrder.fromMap(d.id, d.data())).toList(),
          );
    });

/// Which slice of the orders the list shows. Null means every order still
/// in progress (new + active).
enum _Filter { fresh, cooking, done }

/// Dishes this kitchen has switched on — the empty state's question is
/// "can anyone order from you at all?".
final _activeDishCountProvider = StreamProvider.autoDispose.family<int, String>(
  (ref, vid) {
    return FirebaseFirestore.instance
        .collection('vendorProducts')
        .where('vendorId', isEqualTo: vid)
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map((q) => q.size);
  },
);
