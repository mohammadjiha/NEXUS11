part of '../vendor_dashboard_screen.dart';

extension _VendorDashboardScreenStatePickImage on _VendorDashboardScreenState {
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

    void setBusy(bool v) => _rebuild(() {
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
      await ref
          .read(mealVendorRepositoryProvider)
          .updateVendor(vendorId, {slot == 'logo' ? 'logoUrl' : 'coverUrl': url});
    } catch (caught) {
      logIgnoredError(caught, 'meal_vendors.pick_image');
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
            _rebuild(() => _filter = selected ? null : f);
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
    onAction: () => _rebuild(() => _filter = null),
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
            _rebuild(() => _tab = i);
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
        onAction: () => _rebuild(() => _tab = 1),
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
}
