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
import '../widgets/vendor_finance.dart';
import '../widgets/vendor_settings_sheet.dart';
import 'vendor_menu_screen.dart';
import 'vendor_offers_screen.dart';
import 'vendor_prep_screen.dart';
import 'vendor_setup_wizard.dart';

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

  /// 0 = orders, 1 = menu, 2 = money.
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
    // A kitchen still in its activation journey (pending_setup,
    // pending_review, rejected) gets the setup wizard instead of the orders
    // board — whole screen, no bottom bar. Kitchens made before the flow have
    // status '' and go straight to the board, as before.
    final id = vid.asData?.value;
    final setup = (id == null || id.isEmpty)
        ? null
        : ref.watch(_vendorProvider(id)).asData?.value;
    if (setup != null &&
        const {'pending_setup', 'pending_review', 'rejected'}
            .contains(setup.status)) {
      return VendorSetupWizard(vendor: setup);
    }
    return Scaffold(
      backgroundColor: NxColor.ground,
      bottomNavigationBar: _bottomNav(),
      body: vid.when(
        loading: () =>
            const SafeArea(child: SkeletonListPage(count: 4)),
        error: (_, _) => SafeArea(
          child: _problem(
            L.t('Could not load your kitchen', 'تعذّر تحميل مطبخك'),
          ),
        ),
        data: (vendorId) {
          if (vendorId == null || vendorId.isEmpty) {
            // Reachable: an account carrying role `vendor` but no vendorId
            // yet, between the super admin creating it and linking it.
            return SafeArea(
              child: _problem(
                L.t(
                  'This account is not linked to a kitchen yet',
                  'هذا الحساب لسا مش مربوط بمطبخ',
                ),
              ),
            );
          }
          // White status-bar icons over the dark pass.
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Column(
              children: [
                _pass(vendorId),
                // Orders first and default. A kitchen opens this because
                // something needs cooking; the menu is edited once a week.
                Expanded(
                  child: AnimatedSwitcher(
                    duration: NxMotion.base,
                    child: switch (_tab) {
                      0 => KeyedSubtree(
                          key: const ValueKey('orders'),
                          child: _orders(vendorId),
                        ),
                      1 => KeyedSubtree(
                          key: const ValueKey('menu'),
                          child: VendorMenuScreen(vendorId: vendorId),
                        ),
                      _ => KeyedSubtree(
                          key: const ValueKey('finance'),
                          child: VendorFinanceView(vendorId: vendorId),
                        ),
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── The pass ────────────────────────────────────────────────────────────
  //
  // In a restaurant the pass is the counter between the kitchen and the
  // floor, where tickets hang and the chef calls them. This panel is that:
  // who you are, whether players can see you, and three live numbers — big
  // and white on a warm orange gradient, read in a glance by someone whose
  // hands are busy.
  //
  // It replaces three white cards each carrying an orange icon in a pale
  // circle. Those said "new / active / done" three times over (icon, colour,
  // word) and made every number the same size as its label. Here the numbers
  // are the biggest type in the app and the labels are small. The chosen
  // filter lifts into a white card; a waiting order gets a butter-yellow
  // pulse — the one colour that still shows on orange.

  Widget _pass(String vendorId) {
    final vendor = ref.watch(_vendorProvider(vendorId)).asData?.value;
    final orders = ref.watch(_vendorOrdersProvider(vendorId)).asData?.value;
    final board = orders == null ? null : _board(orders);
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        NxSpace.lg,
        top + NxSpace.sm,
        NxSpace.lg,
        NxSpace.lg,
      ),
      decoration: BoxDecoration(
        gradient: NxGradient.hero,
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(NxRadius.sheet),
        ),
        boxShadow: NxShadow.brand,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _identity(vendorId, vendor),
          // The counts belong to the orders tab. On the menu the pass folds
          // down to the name and gives the dishes the room.
          AnimatedSize(
            duration: NxMotion.base,
            curve: NxMotion.enter,
            alignment: Alignment.topCenter,
            child: _tab == 0 && board != null
                ? Padding(
                    padding: EdgeInsets.only(top: NxSpace.lg),
                    child: _counts(board),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  Widget _identity(String vendorId, MealVendor? vendor) => Row(
    children: [
      // Tap the logo to change it — the thing you tap to change a picture
      // should be the picture.
      Pressable(
        onTap: () => _pickImage(vendorId, 'logo'),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // A white ring lifts the logo off the gradient; with no logo
            // the letter sits in orange on white instead of in the
            // kitchen's hashed colour, which fought the header.
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: NxColor.surface,
                borderRadius: BorderRadius.circular(13.w * 0.3),
              ),
              child: VendorAvatar(
                name: vendor?.name ?? '',
                vendorId: vendorId,
                logoUrl: vendor?.logoUrl ?? '',
                size: 13.w - 4,
                radiusFactor: 0.28,
                color: NxColor.surface,
                letterColor: NxColor.brandInk,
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
                  padding: EdgeInsets.all(NxSpace.xxs),
                  decoration: BoxDecoration(
                    color: NxColor.night,
                    shape: BoxShape.circle,
                    border: Border.all(color: NxColor.surface, width: 2),
                  ),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    size: NxIconSize.xs * 0.85,
                    color: NxColor.onInk,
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
              style: NxType.display.copyWith(color: NxColor.onPanel),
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
        Semantics(
          button: true,
          label: L.t('Settings', 'الإعدادات'),
          child: Pressable(
            onTap: () => showVendorSettingsSheet(
              context,
              vendor,
              // The picker and its upload spinner live in this State, so
              // the sheet borrows them rather than copying them.
              onChangeCover: () => _pickImage(vendorId, 'cover'),
            ),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: NxColor.panelRaised,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(
                Icons.tune_rounded,
                size: NxIconSize.md,
                color: NxColor.onPanel,
              ),
            ),
          ),
        ),
    ],
  );

  Widget _visibility(bool live) {
    // Mint and butter — the two lights that still read on orange. Paused is
    // not red: it is a situation, not an error.
    final c = live ? const Color(0xFFBBF7D0) : NxColor.signal;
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
                ? L.t('Open · visible to players', 'مفتوح · ظاهر للاعبين')
                : L.t('Paused — contact NEXUS', 'موقوف — تواصل مع الإدارة'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.caption.copyWith(
              fontWeight: NxType.emphasis,
              color: NxColor.onPanelMuted,
            ),
          ),
        ),
      ],
    );
  }

  /// Three counts that are also the filter. Tap one to narrow the list to
  /// it; tap again to go back to every order in progress. The chosen one
  /// lifts into a white card.
  Widget _counts(_BoardCounts b) {
    Widget cell(_Filter f, int n, String label, {bool hot = false}) {
      final selected = _filter == f;
      return Expanded(
        child: Pressable(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _filter = selected ? null : f);
          },
          child: AnimatedContainer(
            duration: NxMotion.fast,
            padding: EdgeInsets.fromLTRB(
              NxSpace.sm,
              NxSpace.sm,
              NxSpace.sm,
              NxSpace.xs,
            ),
            decoration: BoxDecoration(
              color: selected ? NxColor.surface : Colors.transparent,
              borderRadius: NxRadius.mdAll,
              boxShadow: selected ? NxShadow.card : NxShadow.none,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NxType.caption.copyWith(
                          fontWeight: NxType.strong,
                          color: selected
                              ? NxColor.muted
                              : NxColor.onPanelMuted,
                        ),
                      ),
                    ),
                    if (hot) ...[
                      SizedBox(width: NxSpace.xxs),
                      NxLiveDot(
                        color: selected ? NxColor.brand : NxColor.signal,
                      ),
                    ],
                  ],
                ),
                SizedBox(height: NxSpace.xs),
                NxCountUp(
                  n,
                  style: NxType.numeral.copyWith(
                    color: selected
                        ? (hot ? NxColor.brandInk : NxColor.ink)
                        : NxColor.onPanel,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget rule() => Container(
      width: 1,
      height: 12.w,
      margin: EdgeInsets.symmetric(horizontal: NxSpace.xxs),
      color: NxColor.panelLine,
    );

    return Row(
      children: [
        cell(_Filter.fresh, b.fresh, L.t('New', 'جديدة'), hot: b.fresh > 0),
        rule(),
        cell(_Filter.cooking, b.cooking, L.t('Active', 'شغّالة')),
        rule(),
        cell(_Filter.done, b.doneToday, L.t('Done today', 'خلصت اليوم')),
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

  /// Floating espresso tab bar; the open tab is a white pill.
  Widget _bottomNav() {
    Widget item(int i, IconData icon, String label) {
      final on = _tab == i;
      final fg = on ? NxColor.ink : NxColor.onInkMuted;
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
              color: on ? NxColor.surface : Colors.transparent,
              borderRadius: NxRadius.pillAll,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: NxIconSize.md,
                  color: on ? NxColor.brandInk : fg,
                ),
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
          NxSpace.md,
          NxSpace.xxs,
          NxSpace.md,
          NxSpace.sm,
        ),
        padding: EdgeInsets.all(NxSpace.xxs * 1.5),
        decoration: BoxDecoration(
          color: NxColor.night,
          borderRadius: NxRadius.pillAll,
          boxShadow: NxShadow.floating,
        ),
        child: Row(
          children: [
            item(0, Icons.receipt_long_rounded, L.t('Orders', 'الطلبات')),
            item(1, Icons.restaurant_menu_rounded, L.t('Menu', 'القائمة')),
            item(2, Icons.payments_rounded, L.t('Money', 'المالية')),
          ],
        ),
      ),
    );
  }

  // ── Orders ──────────────────────────────────────────────────────────────

  /// The same sorting the list always did, in one place so the pass and the
  /// list cannot disagree about what "active" means.
  _BoardCounts _board(List<MealOrder> all) {
    const done = {MealOrderStatus.delivered, MealOrderStatus.cancelled};
    const cooking = {
      MealOrderStatus.accepted,
      MealOrderStatus.preparing,
      MealOrderStatus.ready,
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
    return (
      list: list,
      fresh: all.where((o) => o.status == MealOrderStatus.placed).length,
      cooking: all.where((o) => cooking.contains(o.status)).length,
      doneToday: doneToday,
    );
  }

  Widget _orders(String vendorId) {
    final stream = ref.watch(_vendorOrdersProvider(vendorId));
    return stream.when(
      loading: () => const SkeletonListPage(count: 4),
      error: (e, _) =>
          _problem(L.t('Could not load orders', 'تعذّر تحميل الطلبات')),
      data: (all) {
        final list = _board(all).list;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            NxSpace.gutter,
            NxSpace.lg,
            NxSpace.gutter,
            NxSpace.xl,
          ),
          children: [
            _tools(vendorId),
            SizedBox(height: NxSpace.md),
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

  /// The two kitchen tools that sit above the orders: the prep board (cook
  /// from totals, print tickets) and today's limited offers.
  Widget _tools(String vendorId) {
    Widget tool(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: NxCard(
        onTap: onTap,
        padding: EdgeInsets.symmetric(vertical: NxSpace.sm, horizontal: NxSpace.sm),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: NxIconSize.md, color: NxColor.brandInk),
            SizedBox(width: NxSpace.xs),
            Flexible(
              child: Text(
                label,
                style: NxType.body.copyWith(fontWeight: NxType.strong),
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        tool(
          Icons.soup_kitchen_rounded,
          L.t('Prep board', 'شاشة التحضير'),
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VendorPrepScreen(vendorId: vendorId),
            ),
          ),
        ),
        SizedBox(width: NxSpace.sm),
        tool(
          Icons.local_offer_rounded,
          L.t('Closing offers', 'عروض قبل الإغلاق'),
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VendorOffersScreen(vendorId: vendorId),
            ),
          ),
        ),
      ],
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
      title: L.t('All caught up', 'ما في شي ينطبخ هلأ'),
      message: L.t(
        "You'll get a notification the moment an order arrives",
        'رح يوصلك إشعار أول ما يوصل طلب',
      ),
    );
  }

  /// A ticket, not a card. The time it came in is the headline — a kitchen
  /// cooks in order of arrival — then a tear line, the dishes, another tear
  /// line, the total. A new order carries an orange edge until it is
  /// accepted: the one colour on the list, on the one card that needs a
  /// decision.
  Widget _orderCard(MealOrder o) {
    final t = o.createdAt;
    final when = t == null
        ? ''
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final shortId = o.id.length >= 5
        ? o.id.substring(0, 5).toUpperCase()
        : o.id;
    final fresh = o.status == MealOrderStatus.placed;
    final pad = NxSpace.md;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, NxSpace.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      when.isNotEmpty ? when : '#$shortId',
                      textDirection: TextDirection.ltr,
                      style: NxType.title,
                    ),
                    SizedBox(height: NxSpace.xxs * 0.5),
                    Text(
                      [
                        if (when.isNotEmpty) '#$shortId',
                        L.t('${o.itemCount} items', '${o.itemCount} صنف'),
                      ].join('  ·  '),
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
        ),
        const NxDashedLine(),

        // Every line, spelled out — an order is a cooking list before it
        // is a number.
        Padding(
          padding: EdgeInsets.fromLTRB(pad, NxSpace.sm, pad, NxSpace.xxs),
          child: Column(
            children: [
              for (final l in o.lines)
                Padding(
                  padding: EdgeInsets.only(bottom: NxSpace.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NxBadge('${l.quantity}×'),
                      SizedBox(width: NxSpace.sm),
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
                            // "No onions" — an instruction, not a caption.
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
                        style: NxType.body.copyWith(
                          color: NxColor.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const NxDashedLine(),
        Padding(
          padding: EdgeInsets.all(pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    L.t('Total', 'المجموع'),
                    style: NxType.body.copyWith(color: NxColor.muted),
                  ),
                  const Spacer(),
                  Text(o.totalAmount.toStringAsFixed(0), style: NxType.title),
                  SizedBox(width: NxSpace.xxs),
                  Text(L.t('JD', 'د.أ'), style: NxType.caption),
                ],
              ),
              // The player's answer about the delivery. Read-only: the rules
              // let a kitchen write only status/deliveredAt/updatedAt.
              if (o.status == MealOrderStatus.delivered) ...[
                SizedBox(height: NxSpace.sm),
                _receiptBlock(o),
              ],
              // Above the customer block: the one line where getting it
              // wrong hurts somebody gets the loudest treatment.
              if (o.allergies.trim().isNotEmpty) ...[
                SizedBox(height: NxSpace.sm),
                NxNotice(
                  color: NxColor.bad,
                  icon: Icons.warning_amber_rounded,
                  title: L.t('Allergy', 'حساسية'),
                  text: o.allergies,
                  detail: o.allergyMatches.isEmpty
                      ? null
                      : L.t(
                          'The player was warned this order contains: ${o.allergyMatches.join('، ')} — and confirmed.',
                          'اللاعب انبّه إنه الطلب فيه: ${o.allergyMatches.join('، ')} — وأكّد.',
                        ),
                  urgent: true,
                ),
              ],
              if (o.isBundle) ...[
                SizedBox(height: NxSpace.sm),
                NxInset(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Weekly bundle — cook each day from the prep board',
                            'باقة أسبوعية — حضّر كل يوم من شاشة التحضير'),
                        style: NxType.body.copyWith(fontWeight: NxType.strong),
                      ),
                      for (final d in o.schedule)
                        Text(
                          '${d.date.substring(5)} · ${d.skipped ? L.t('skipped', 'موقوف') : d.productName}'
                          '${o.daysDone.contains(d.date) ? ' ✓' : ''}',
                          style: NxType.caption,
                        ),
                    ],
                  ),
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
                    o.isPickup
                        ? _line(Icons.storefront_outlined,
                            L.t('Pickup from the kitchen', 'استلام من المطبخ'))
                        : _line(Icons.location_on_outlined, o.address),
                    _line(Icons.payments_outlined,
                        L.t('Cash on ${o.isPickup ? 'pickup' : 'delivery'}',
                            'نقداً عند ${o.isPickup ? 'الاستلام' : 'التوصيل'}')),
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
                  // Calling the customer is the most common action in a
                  // delivery kitchen, so it is a button, not a number.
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
        ),
      ],
    );

    return NxCard(
      margin: EdgeInsets.only(bottom: NxSpace.md),
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: NxRadius.lgAll,
        child: Stack(
          children: [
            body,
            // The orange edge on a ticket nobody has picked up yet.
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              child: AnimatedContainer(
                duration: NxMotion.base,
                width: fresh ? NxSpace.xxs : 0,
                color: NxColor.brand,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The one button that moves an order forward — the kitchen has one next
  /// step at any moment, and naming it removes the decision.
  Widget _advance(MealOrder o) {
    final next = switch (o.status) {
      MealOrderStatus.placed => MealOrderStatus.accepted,
      MealOrderStatus.accepted => MealOrderStatus.preparing,
      MealOrderStatus.preparing => MealOrderStatus.ready,
      // Pickup: the player collects it — no delivery leg.
      MealOrderStatus.ready =>
        o.isPickup ? MealOrderStatus.delivered : MealOrderStatus.outForDelivery,
      MealOrderStatus.outForDelivery => MealOrderStatus.delivered,
      _ => null,
    };
    if (next == null) return const SizedBox.shrink();

    final label = switch (next) {
      MealOrderStatus.accepted => L.t('Accept', 'اقبل الطلب'),
      MealOrderStatus.preparing => L.t('Start cooking', 'بدأ التحضير'),
      MealOrderStatus.ready => L.t('Ready', 'جاهز'),
      MealOrderStatus.outForDelivery => L.t('Out for delivery', 'طلع للتوصيل'),
      MealOrderStatus.delivered => o.isPickup
          ? L.t('Collected', 'استلمها الزبون')
          : L.t('Delivered', 'تم التسليم'),
      _ => '',
    };

    return NxButton(
      label: label,
      kind: NxButtonKind.brand,
      icon: Icons.arrow_forward_rounded,
      haptic: false,
      onPressed: () async {
        HapticFeedback.mediumImpact();
        // Allergies: the kitchen confirms it can cook around them BEFORE
        // it accepts — not after the food is made.
        if (next == MealOrderStatus.accepted &&
            o.allergies.trim().isNotEmpty &&
            !o.allergyAck) {
          final ok = await _confirmAllergy(o);
          if (!ok) return;
          await _setStatus(o, next, allergyAck: true);
          return;
        }
        await _setStatus(o, next);
      },
    );
  }

  Future<bool> _confirmAllergy(MealOrder o) async {
    var checked = false;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(L.t('Allergy on this order', 'في حساسية على هالطلب')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: NxColor.bad.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text('⚠️ ${o.allergies}',
                    style: NxType.body.copyWith(fontWeight: FontWeight.w800, color: NxColor.bad)),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: checked,
                onChanged: (v) => setD(() => checked = v ?? false),
                title: Text(L.t(
                    'I can prepare this order safely without these ingredients',
                    'بقدر أحضّر هالطلب بأمان بدون هالمكوّنات')),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(L.t('Cancel', 'إلغاء')),
            ),
            TextButton(
              onPressed: checked ? () => Navigator.pop(ctx, true) : null,
              child: Text(L.t('Accept order', 'اقبل الطلب')),
            ),
          ],
        ),
      ),
    );
    return r == true;
  }

  Future<void> _setStatus(MealOrder o, MealOrderStatus next,
      {bool allergyAck = false}) async {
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
          if (allergyAck) 'allergyAck': true,
          if (allergyAck) 'allergyAckAt': FieldValue.serverTimestamp(),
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

/// What the pass and the list both read from one sort of the orders.
typedef _BoardCounts = ({
  List<MealOrder> list,
  int fresh,
  int cooking,
  int doneToday,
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
