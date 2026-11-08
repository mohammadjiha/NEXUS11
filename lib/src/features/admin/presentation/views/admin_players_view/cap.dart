part of '../admin_players_view.dart';

extension _AdminPlayersViewStateCap on _AdminPlayersViewState {
  int _cap(String key) => _shown[key] ?? _AdminPlayersViewState._step;

  /// The first [_cap] rows of [list], remembering its full length.
  Iterable<T> _page<T>(String key, List<T> list) {
    _totals[key] = list.length;
    return list.take(_cap(key));
  }

  void _more(String key) => _rebuild(() => _shown[key] = _cap(key) + _AdminPlayersViewState._step);

  /// Near the end of a tab: five more in the first of [keys] that has more.
  void _growFirst(List<String> keys) {
    if (_growing) return;
    for (final k in keys) {
      if (_cap(k) < (_totals[k] ?? 0)) {
        _growing = true;
        _more(k);
        WidgetsBinding.instance.addPostFrameCallback((_) => _growing = false);
        return;
      }
    }
  }

  Widget _paged(List<String> keys, Widget list) => NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) {
          if (n.metrics.extentAfter < 300) _growFirst(keys);
          return false;
        },
        child: list,
      );

  Widget _moreRow(String key) {
    final total = _totals[key] ?? 0;
    final shown = _cap(key);
    if (shown >= total) return const SizedBox.shrink();
    final left = total - shown;
    return InkWell(
      onTap: () => _more(key),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.6.h),
        child: Center(
          child: Text(
            L.t('Show ${left < _AdminPlayersViewState._step ? left : _AdminPlayersViewState._step} more · $left left',
                'عرض ${left < _AdminPlayersViewState._step ? left : _AdminPlayersViewState._step} كمان · باقي $left'),
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.blueText),
          ),
        ),
      ),
    );
  }

  List<UserModel> _applyFilter(List<UserModel> players, String filter) {
    final now = DateTime.now();
    // Plan filter: prefix "plan:"
    if (filter.startsWith('plan:')) {
      final planName = filter.substring(5);
      return players
          .where((p) => (p.subscriptionPlan ?? '').trim() == planName)
          .toList();
    }
    switch (filter) {
      case 'active':
        return players.where((p) {
          if (p.isActive != true) return false;
          if (p.subscriptionEnd == null) return true;
          return p.subscriptionEnd!.difference(now).inDays > 7;
        }).toList();
      case 'suspended':
        return players.where((p) => p.isActive != true).toList();
      case 'expired':
        // Subscription ran out — these players are auto-blocked by the router
        // (subscription_expired screen) and the rules regardless of isActive.
        return players.where((p) => p.isSubscriptionExpired).toList();
      case 'expiring':
        return players.where((p) {
          if (p.subscriptionEnd == null) return false;
          final days = p.subscriptionEnd!.difference(now).inDays;
          return days >= 0 && days <= 7;
        }).toList();
      case 'all':
      default:
        return players;
    }
  }

  // ── Top bar ───────────────────────────────────────────────────────────────────

  /// Title and count, then every action as a labelled button.
  ///
  /// The old bar held a back arrow (in a tab — it only jumped to the
  /// overview), two labelled pills that scrolled off the edge, and three
  /// bare icons (receipt, person+, magnifier). Now: «إضافة لاعب» is the one
  /// orange button, search sits beside it, and import / archive / invoices
  /// are a row of named pills underneath. Same five destinations.
  Widget _buildTopbar(
    BuildContext context,
    WidgetRef ref,
    int totalPlayers,
    String gymId,
  ) {
    Widget pill(DuoIcon icon, String label, VoidCallback onTap) => Pressable(
          onTap: onTap,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: Hp.line),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AppGlyph(icon, color: Hp.ink, size: 14.sp),
              SizedBox(width: 1.5.w),
              Text(label, style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.ink)),
            ]),
          ),
        );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(4.w, MediaQuery.paddingOf(context).top + 1.h, 4.w, 1.6.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadiusDirectional.only(
          bottomStart: Radius.circular(6.w),
          bottomEnd: Radius.circular(6.w),
        ),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(L.t('Players', 'اللاعبين'),
                        style: TextStyle(fontSize: 22.sp, fontWeight: FontWeight.w800, color: Hp.ink, letterSpacing: -0.4)),
                    Text(L.t('$totalPlayers in the gym · tap one to open', '$totalPlayers بالنادي · اكبس على أي واحد لتفتحه'),
                        style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
                  ],
                ),
              ),
              _buildTopBtn(
                icon: _searchOpen ? PhosphorIconsDuotone.x : PhosphorIconsDuotone.magnifyingGlass,
                onTap: () {
                  _rebuild(() {
                    _searchOpen = !_searchOpen;
                    if (!_searchOpen) {
                      _searchQuery = '';
                      _searchCtrl.clear();
                    }
                  });
                },
              ),
              SizedBox(width: 2.w),
              Pressable(
                onTap: () => _showAddPlayerSheet(context, ref, gymId),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 3.5.w, vertical: 1.1.h),
                  decoration: BoxDecoration(
                    color: Hp.orange,
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: Hp.orangeShadow,
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AppGlyph(PhosphorIconsDuotone.userPlus, color: Hp.ink, size: 15.sp),
                    SizedBox(width: 1.5.w),
                    Text(L.t('Add player', 'إضافة لاعب'),
                        style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
                  ]),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                pill(PhosphorIconsDuotone.fileArrowUp, L.t('Import', 'استيراد'), () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => const ImportPlayersScreen()),
                    )),
                SizedBox(width: 2.w),
                pill(PhosphorIconsDuotone.archive, L.t('Archive', 'الأرشيف'), () {
                  final user = ref.read(currentUserModelProvider).asData?.value;
                  Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => ArchivedPlayersScreen(
                        gymId: gymId,
                        gymName: user?.gymId ?? L.t('Gym', 'النادي'),
                      ),
                    ),
                  );
                }),
                SizedBox(width: 2.w),
                pill(PhosphorIconsDuotone.receipt, L.t('Invoices', 'الفواتير'), () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => const CommissionHistoryScreen()),
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBtn({
    required DuoIcon icon,
    required VoidCallback onTap,
    Color? color,
  }) {
    final iconColor = color ?? Hp.ink;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: color != null
              ? color.withValues(alpha: 0.12)
              : Hp.fill,
          shape: BoxShape.circle,
        ),
        child: AppGlyph(icon, color: iconColor, size: 18.sp),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.h),
      child: TextField(
        controller: _searchCtrl,
        autofocus: true,
        style: TextStyle(color: Hp.ink, fontSize: 16.sp),
        decoration: InputDecoration(
          hintText: L.t('Search by name or email…', 'ابحث بالاسم أو الإيميل…'),
          hintStyle: TextStyle(color: Hp.muted, fontSize: 16.sp),
          prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass, color: Hp.muted),
          suffixIcon: _searchQuery.isNotEmpty
              ? GestureDetector(
                  onTap: () {
                    _rebuild(() {
                      _searchQuery = '';
                      _searchCtrl.clear();
                    });
                  },
                  child: const AppGlyph(PhosphorIconsDuotone.x, color: Hp.muted),
                )
              : null,
          filled: true,
          fillColor: Hp.fill,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 4.w,
            vertical: 1.2.h,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.w),
            borderSide: BorderSide.none,
          ),
        ),
        onChanged: (v) => debounceSetState(this, () => _rebuild(() => _searchQuery = v)),
      ),
    );
  }

  // ── Filter chips ──────────────────────────────────────────────────────────────

  Widget _buildFilterRow(
    WidgetRef ref,
    String currentFilter,
    List<UserModel> allPlayers,
  ) {
    final now = DateTime.now();
    final cActive = allPlayers.where((p) {
      if (p.isActive != true) return false;
      if (p.subscriptionEnd == null) return true;
      return p.subscriptionEnd!.difference(now).inDays > 7;
    }).length;
    final cSuspended = allPlayers.where((p) => p.isActive != true).length;
    final cExpired =
        allPlayers.where((p) => p.isSubscriptionExpired).length;
    final cExpiring = allPlayers.where((p) {
      if (p.subscriptionEnd == null) return false;
      final days = p.subscriptionEnd!.difference(now).inDays;
      return days >= 0 && days <= 7;
    }).length;

    // Unique plan names from players (as set by gym owner)
    final planNames =
        allPlayers
            .map((p) => (p.subscriptionPlan ?? '').trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    // Plan chip colors — cycle through a fixed palette
    const planColors = [
      Hp.blue,
      Hp.good,
      Hp.orange,
      Hp.orange,
      Hp.good,
      Hp.blue,
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.5.h),
      child: Row(
        children: [
          _buildFilterChip(
            ref,
            'all',
            currentFilter,
            L.t('All (${allPlayers.length})', 'الكل (${allPlayers.length})'),
            Colors.white,
          ),
          _buildFilterChip(
            ref,
            'active',
            currentFilter,
            L.t('Active ($cActive)', 'نشط ($cActive)'),
            Colors.white,
          ),
          _buildFilterChip(
            ref,
            'expiring',
            currentFilter,
            L.t('Expiring ($cExpiring)', 'ينتهي قريباً ($cExpiring)'),
            Hp.orangeText,
          ),
          _buildFilterChip(
            ref,
            'expired',
            currentFilter,
            L.t('Expired ($cExpired)', 'منتهي ($cExpired)'),
            Hp.muted,
          ),
          _buildFilterChip(
            ref,
            'suspended',
            currentFilter,
            L.t('Suspended ($cSuspended)', 'موقوف ($cSuspended)'),
            Hp.danger,
          ),
          // Dynamic plan chips
          ...planNames.asMap().entries.map((entry) {
            final planName = entry.value;
            final color = planColors[entry.key % planColors.length];
            final count = allPlayers
                .where((p) => (p.subscriptionPlan ?? '').trim() == planName)
                .length;
            return _buildFilterChip(
              ref,
              'plan:$planName',
              currentFilter,
              '$planName ($count)',
              color,
            );
          }),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    WidgetRef ref,
    String filterVal,
    String currentFilter,
    String label,
    Color baseColor,
  ) {
    final isSel = filterVal == currentFilter;
    return GestureDetector(
      onTap: () =>
          ref.read(adminPlayerFilterProvider.notifier).state = filterVal,
      child: Container(
        margin: EdgeInsets.only(right: 2.5.w),
        padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 1.5.h),
        // Selected: navy pill, white text — the same everywhere in the
        // app. Not selected: white (neutral) or a tint of its colour.
        decoration: BoxDecoration(
          color: isSel
              ? Hp.ink
              : (baseColor == Colors.white
                    ? Colors.white
                    : baseColor.withValues(alpha: 0.12)),
          borderRadius: BorderRadius.circular(6.w),
          border: !isSel && baseColor == Colors.white ? Border.all(color: Hp.line) : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
            color: isSel
                ? Colors.white
                : (baseColor == Colors.white
                      ? Hp.inkSoft
                      : baseColor),
          ),
        ),
      ),
    );
  }

  // ── Tabs ──────────────────────────────────────────────────────────────────────

  Widget _buildTabs(WidgetRef ref, int tabIndex) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.all(0.5.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Row(
        children: [
          _buildTab(ref, 0, tabIndex, L.t('All Players', 'كل اللاعبين')),
          _buildTab(ref, 1, tabIndex, L.t('Performance', 'الأداء')),
          _buildTab(ref, 2, tabIndex, L.t('Issues', 'المشاكل')),
        ],
      ),
    );
  }

  Widget _buildTab(WidgetRef ref, int index, int currentIndex, String label) {
    final isSel = index == currentIndex;
    return Expanded(
      child: GestureDetector(
        onTap: () => ref.read(adminPlayerTabProvider.notifier).state = index,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 1.h),
          decoration: BoxDecoration(
            color: isSel
                ? Hp.line
                : Colors.transparent,
            borderRadius: BorderRadius.circular(2.5.w),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: isSel ? Hp.ink : Hp.muted,
            ),
          ),
        ),
      ),
    );
  }

  // ── Tab content ───────────────────────────────────────────────────────────────

  Widget _buildTabContent(
    BuildContext context,
    WidgetRef ref,
    int tabIndex,
    List<UserModel> players,
    String gymId,
  ) {
    if (tabIndex == 0) {
      if (players.isEmpty) {
        return Center(
          child: Text(
            L.t('No players found', 'لا يوجد لاعبون'),
            style: TextStyle(color: Hp.muted, fontSize: 14.sp),
          ),
        );
      }
      final rows = _page('all', players).toList();
      return _paged(['all'], ListView.builder(
        padding: EdgeInsets.only(top: 1.h, bottom: 12.h),
        itemCount: rows.length + 1,
        itemBuilder: (ctx, i) => i < rows.length
            ? _buildPlayerRow(context, ref, rows[i], gymId)
            : _moreRow('all'),
      ));
    } else if (tabIndex == 1) {
      return _buildPerformanceTab(players);
    } else {
      return _buildIssuesTab(players, gymId);
    }
  }

  // ── Performance tab ───────────────────────────────────────────────────────────
}
