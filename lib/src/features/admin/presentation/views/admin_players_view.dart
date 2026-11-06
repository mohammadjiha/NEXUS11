import 'dart:math';
import 'dart:ui' as ui show TextDirection;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:intl/intl.dart';
import 'package:nexus/src/features/payment/commission_history_screen.dart';
import 'package:nexus/src/features/payment/commission_payment_dialog.dart';
import 'package:nexus/src/features/payment/commission_service.dart';
import 'package:sizer/sizer.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/utils/debounce.dart';
import '../../../../core/utils/phone_utils.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../core/widgets/skeleton.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach/data/coach_repository.dart';
import '../../../coach/presentation/screens/coach_player_detail_screen.dart'
    show RenewSubscriptionSheet;
import '../../../coach/presentation/screens/members_management_screen.dart';
import '../../../profile/data/avatar_catalog.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/presentation/widgets/body_data_status.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../screens/archived_players_screen.dart';
import '../screens/import_players_screen.dart';

part 'admin_players/add_player_sheet.dart';
part 'admin_players/admin_payment_history_section.dart';
part 'admin_players/credentials_dialog.dart';
part 'admin_players/player_detail_sheet.dart';
part 'admin_players/update_subscription_sheet.dart';

final adminPlayerFilterProvider = StateProvider<String>((ref) => 'all');
final adminPlayerTabProvider = StateProvider<int>((ref) => 0);

// ─── Admin Players View ───────────────────────────────────────────────────────

class AdminPlayersView extends ConsumerStatefulWidget {
  const AdminPlayersView({super.key});

  @override
  ConsumerState<AdminPlayersView> createState() => _AdminPlayersViewState();
}

class _AdminPlayersViewState extends ConsumerState<AdminPlayersView> {
  bool _searchOpen = false;
  String _searchQuery = '';

  // ── Lists grow five at a time ────────────────────────────────────────────
  //
  // Every list here starts with five rows and adds five more as you scroll
  // near its end (or with «عرض 5 كمان» under it). The counts in titles and
  // chips still count everyone. A new filter or search starts again at five.
  static const _step = 5;
  final Map<String, int> _shown = {};
  final Map<String, int> _totals = {};
  String _pageKey = '';
  bool _growing = false;

  int _cap(String key) => _shown[key] ?? _step;

  /// The first [_cap] rows of [list], remembering its full length.
  Iterable<T> _page<T>(String key, List<T> list) {
    _totals[key] = list.length;
    return list.take(_cap(key));
  }

  void _more(String key) => setState(() => _shown[key] = _cap(key) + _step);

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
            L.t('Show ${left < _step ? left : _step} more · $left left',
                'عرض ${left < _step ? left : _step} كمان · باقي $left'),
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.blueText),
          ),
        ),
      ),
    );
  }
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';

    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final players = playersAsync.asData?.value ?? [];

    final filter = ref.watch(adminPlayerFilterProvider);
    final tabIndex = ref.watch(adminPlayerTabProvider);

    // A new filter, search or tab starts every list again at five.
    final pageKey = '$filter|$_searchQuery|$tabIndex';
    if (pageKey != _pageKey) {
      _pageKey = pageKey;
      _shown.clear();
    }

    var filtered = _applyFilter(players, filter);
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      filtered = filtered.where((p) {
        final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.toLowerCase();
        final email = p.email.toLowerCase();
        return name.contains(q) || email.contains(q);
      }).toList();
    }

    return ColoredBox(
      color: Hp.ground,
      child: Column(
        children: [
          _buildTopbar(context, ref, players.length, gymId),
          SizedBox(height: 1.2.h),
          if (_searchOpen) _buildSearchBar(),
          _buildFilterRow(ref, filter, players),
          _buildTabs(ref, tabIndex),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async =>
                  ref.invalidate(adminPlayersProvider(gymId)),
              color: Hp.orange,
              backgroundColor: Colors.white,
              child: _buildTabContent(context, ref, tabIndex, filtered, gymId),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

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
                  setState(() {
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
                      MaterialPageRoute(builder: (_) => const ImportPlayersScreen()),
                    )),
                SizedBox(width: 2.w),
                pill(PhosphorIconsDuotone.archive, L.t('Archive', 'الأرشيف'), () {
                  final user = ref.read(currentUserModelProvider).asData?.value;
                  Navigator.push(
                    context,
                    MaterialPageRoute(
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
                      MaterialPageRoute(builder: (_) => const CommissionHistoryScreen()),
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
                    setState(() {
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
        onChanged: (v) => debounceSetState(this, () => setState(() => _searchQuery = v)),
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

  Widget _buildPerformanceTab(List<UserModel> players) {
    if (players.isEmpty) {
      return Center(
        child: Text(
          L.t('No player data yet', 'لا توجد بيانات لاعبين بعد'),
          style: TextStyle(color: Hp.muted, fontSize: 12.sp),
        ),
      );
    }

    final now = DateTime.now();
    final total = players.length;
    // "Active" must mean actually-usable: an expired subscription blocks the
    // account automatically (router + rules), so expired players count as
    // inactive here even while their manual isActive flag is still true —
    // previously they inflated the Active number (e.g. "137 active" while
    // dozens had already expired).
    final active = players
        .where((p) => p.isActive && !p.isSubscriptionExpired)
        .length;
    final inactive = total - active;
    final expired = players
        .where(
          (p) => p.subscriptionEnd != null && p.subscriptionEnd!.isBefore(now),
        )
        .length;
    final expiring = players
        .where(
          (p) =>
              p.subscriptionEnd != null &&
              !p.subscriptionEnd!.isBefore(now) &&
              p.subscriptionEnd!.difference(now).inDays <= 7,
        )
        .length;
    final noCoach = players
        .where((p) => p.assignedCoachUid == null || p.assignedCoachUid!.isEmpty)
        .length;
    final totalDebt = players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));
    final avgDebt = total > 0 ? totalDebt / total : 0.0;

    // Goal breakdown
    final goalCounts = <String, int>{};
    for (final p in players) {
      // Counted by the one goal list, so 'build_muscle' and 'muscle_gain'
      // are not two different bars.
      final c = canonicalBodyGoal(p.goal);
      final g = c.isEmpty ? 'unknown' : bodyGoalLabel(c);
      goalCounts[g] = (goalCounts[g] ?? 0) + 1;
    }

    // Avg metrics
    final withWeight = players.where((p) => (p.weight ?? 0) > 0).toList();
    final withBMI = players
        .where((p) => (p.weight ?? 0) > 0 && (p.height ?? 0) > 0)
        .toList();
    final avgWeight = withWeight.isEmpty
        ? 0.0
        : withWeight.fold(0.0, (s, p) => s + p.weight!) / withWeight.length;
    final avgBMI = withBMI.isEmpty
        ? 0.0
        : withBMI.fold(
                0.0,
                (s, p) =>
                    s + p.weight! / ((p.height! / 100) * (p.height! / 100)),
              ) /
              withBMI.length;

    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
      children: [
        // ── Status breakdown ───────────────────────────────────────────────
        _perfSection(L.t('MEMBERSHIP STATUS', 'حالة العضوية')),
        _statBar(L.t('Active', 'نشط'), active, total, Hp.good),
        _statBar(
          L.t('Inactive', 'غير نشط'),
          inactive,
          total,
          Hp.danger,
        ),
        _statBar(
          L.t('Expired', 'منتهي'),
          expired,
          total,
          Hp.orange,
        ),
        _statBar(
          L.t('Expiring ≤7d', 'ينتهي ≤7 أيام'),
          expiring,
          total,
          Hp.warnBg,
        ),
        SizedBox(height: 2.h),

        // ── Financial snapshot ─────────────────────────────────────────────
        _perfSection(L.t('FINANCIAL SNAPSHOT', 'لمحة مالية')),
        Row(
          children: [
            Expanded(
              child: _kpiCard(
                L.t('Total Debt', 'إجمالي الديون'),
                '${totalDebt.toStringAsFixed(0)} JD',
                Hp.orange,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _kpiCard(
                L.t('Avg / Player', 'متوسط / لاعب'),
                '${avgDebt.toStringAsFixed(0)} JD',
                Hp.blue,
              ),
            ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Coach coverage ─────────────────────────────────────────────────
        _perfSection(L.t('COACH COVERAGE', 'تغطية الكوتشات')),
        _statBar(
          L.t('Assigned', 'معيّن'),
          total - noCoach,
          total,
          Hp.blue,
        ),
        _statBar(L.t('No coach', 'بدون كوتش'), noCoach, total, Hp.muted),
        SizedBox(height: 2.h),

        // ── Goal distribution ──────────────────────────────────────────────
        if (goalCounts.isNotEmpty) ...[
          _perfSection(L.t('GOAL DISTRIBUTION', 'توزيع الأهداف')),
          ...goalCounts.entries.map((e) {
            final label =
                {
                  'build_muscle': L.t('Build Muscle', 'بناء عضل'),
                  'lose_fat': L.t('Lose Fat', 'خسارة دهون'),
                  'maintain': L.t('Maintain', 'محافظة'),
                  'get_fit': L.t('Get Fit', 'لياقة'),
                }[e.key] ??
                e.key;
            return _statBar(label, e.value, total, Hp.orange);
          }),
          SizedBox(height: 2.h),
        ],

        // ── Avg body metrics ───────────────────────────────────────────────
        if (withWeight.isNotEmpty) ...[
          _perfSection(L.t('AVG BODY METRICS', 'متوسط قياسات الجسم')),
          Row(
            children: [
              Expanded(
                child: _kpiCard(
                  L.t('Avg Weight', 'متوسط الوزن'),
                  '${avgWeight.toStringAsFixed(1)} kg',
                  Hp.muted,
                ),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: _kpiCard(
                  L.t('Avg BMI', 'متوسط BMI'),
                  withBMI.isEmpty ? '—' : avgBMI.toStringAsFixed(1),
                  _bmiColor(avgBMI),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Color _bmiColor(double bmi) {
    if (bmi <= 0) return Hp.muted;
    if (bmi < 18.5) return Hp.blue;
    if (bmi < 25) return Hp.good;
    if (bmi < 30) return Hp.orange;
    return Hp.orange;
  }

  Widget _perfSection(String title) => Padding(
    padding: EdgeInsets.only(bottom: 1.h, top: 0.5.h),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12.sp,
        fontWeight: FontWeight.w700,
        color: Hp.muted,
        letterSpacing: 0.5,
      ),
    ),
  );

  Widget _statBar(String label, int count, int total, Color color) {
    final pct = total == 0 ? 0.0 : count / total;
    return Padding(
      padding: EdgeInsets.only(bottom: 1.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '$count / $total',
                style: TextStyle(
                  color: color,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 8,
              backgroundColor: Hp.fill,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(String label, String value, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.5.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(color: color.withValues(alpha: 0.2), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            // Keep amounts like "-1211 JD" LTR even in Arabic mode.
            textDirection: ui.TextDirection.ltr,
            style: TextStyle(
              color: color,
              fontSize: 22.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            label,
            style: TextStyle(
              color: Hp.muted,
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ── Issues tab ────────────────────────────────────────────────────────────────

  Widget _buildIssuesTab(List<UserModel> players, String gymId) {
    final now = DateTime.now();

    final expired = players
        .where(
          (p) => p.subscriptionEnd != null && p.subscriptionEnd!.isBefore(now),
        )
        .toList();
    final expiringSoon = players
        .where(
          (p) =>
              p.subscriptionEnd != null &&
              !p.subscriptionEnd!.isBefore(now) &&
              p.subscriptionEnd!.difference(now).inDays <= 7,
        )
        .toList();
    final unpaid = players.where((p) => (p.amountRemaining ?? 0) > 0).toList()
      ..sort(
        (a, b) => (b.amountRemaining ?? 0).compareTo(a.amountRemaining ?? 0),
      );
    final noCoach = players
        .where((p) => p.assignedCoachUid == null || p.assignedCoachUid!.isEmpty)
        .toList();
    final suspended = players.where((p) => !p.isActive).toList();

    final totalIssues =
        expired.length +
        expiringSoon.length +
        unpaid.length +
        noCoach.length +
        suspended.length;

    if (totalIssues == 0) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppGlyph.emoji('✅', size: 48.sp),
            SizedBox(height: 2.h),
            Text(
              L.t('No issues found', 'لا توجد مشاكل'),
              style: TextStyle(
                color: Hp.ink,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t('All players are in good standing', 'كل اللاعبين وضعهم سليم'),
              style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
            ),
          ],
        ),
      );
    }

    return _paged(['expired', 'expiring', 'unpaid', 'noCoach', 'suspended'], ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 12.h),
      children: [
        // ── Summary chips ──────────────────────────────────────────────────
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            if (expired.isNotEmpty)
              _issueChip(
                L.t('${expired.length} Expired', '${expired.length} منتهي'),
                Hp.danger,
              ),
            if (expiringSoon.isNotEmpty)
              _issueChip(
                L.t(
                  '${expiringSoon.length} Expiring',
                  '${expiringSoon.length} ينتهي قريباً',
                ),
                Hp.orangeText,
              ),
            if (unpaid.isNotEmpty)
              _issueChip(
                L.t('${unpaid.length} Unpaid', '${unpaid.length} غير مدفوع'),
                Hp.warn,
              ),
            if (noCoach.isNotEmpty)
              _issueChip(
                L.t(
                  '${noCoach.length} No Coach',
                  '${noCoach.length} بدون كوتش',
                ),
                Hp.blueText,
              ),
            if (suspended.isNotEmpty)
              _issueChip(
                L.t(
                  '${suspended.length} Suspended',
                  '${suspended.length} موقوف',
                ),
                Hp.muted,
              ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Expired subscriptions ──────────────────────────────────────────
        if (expired.isNotEmpty) ...[
          _issueSection(
            L.t('🔴 EXPIRED SUBSCRIPTIONS', '🔴 اشتراكات منتهية'),
            expired.length,
          ),
          ..._page('expired', expired).map(
            (p) => _issuePlayerRow(
              p,
              L.t(
                '${p.subscriptionEnd!.difference(now).inDays.abs()}d ago',
                'قبل ${p.subscriptionEnd!.difference(now).inDays.abs()} يوم',
              ),
              Hp.danger,
            ),
          ),
          _moreRow('expired'),
          SizedBox(height: 1.5.h),
        ],

        // ── Expiring soon ──────────────────────────────────────────────────
        if (expiringSoon.isNotEmpty) ...[
          _issueSection(
            L.t('🟠 EXPIRING IN ≤ 7 DAYS', '🟠 تنتهي خلال ≤ 7 أيام'),
            expiringSoon.length,
          ),
          ..._page('expiring', expiringSoon).map((p) {
            final days = p.subscriptionEnd!.difference(now).inDays;
            return _issuePlayerRow(
              p,
              days == 0
                  ? L.t('today', 'اليوم')
                  : L.t(
                      'in $days day${days == 1 ? '' : 's'}',
                      'خلال $days يوم',
                    ),
              Hp.orangeText,
            );
          }),
          _moreRow('expiring'),
          SizedBox(height: 1.5.h),
        ],

        // ── Unpaid balances ────────────────────────────────────────────────
        if (unpaid.isNotEmpty) ...[
          _issueSection(
            L.t('💰 UNPAID BALANCES', '💰 مبالغ غير مدفوعة'),
            unpaid.length,
          ),
          ..._page('unpaid', unpaid)
              .map(
                (p) => _issuePlayerRow(
                  p,
                  L.t(
                    '${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD owed',
                    'عليه ${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD',
                  ),
                  Hp.warn,
                ),
              ),
          _moreRow('unpaid'),
          SizedBox(height: 1.5.h),
        ],

        // ── No coach ──────────────────────────────────────────────────────
        if (noCoach.isNotEmpty) ...[
          _issueSection(
            L.t('👤 NO COACH ASSIGNED', '👤 بدون كوتش معيّن'),
            noCoach.length,
          ),
          ..._page('noCoach', noCoach).map(
            (p) => _issuePlayerRow(
              p,
              L.t('Assign +', 'تعيين +'),
              Hp.blueText,
              onTap: () => _showAssignCoachDialog(context, p, gymId),
            ),
          ),
          _moreRow('noCoach'),
          SizedBox(height: 1.5.h),
        ],

        // ── Suspended ─────────────────────────────────────────────────────
        if (suspended.isNotEmpty) ...[
          _issueSection(
            L.t('⛔ SUSPENDED ACCOUNTS', '⛔ حسابات موقوفة'),
            suspended.length,
          ),
          ..._page('suspended', suspended).map(
            (p) =>
                _issuePlayerRow(p, L.t('Suspended', 'موقوف'), Hp.muted),
          ),
          _moreRow('suspended'),
        ],
      ],
    ));
  }

  Widget _issueChip(String label, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5.w),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _issueSection(String title, int count) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: EmojiLabel(
        '$title ($count)',
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
          color: Hp.muted,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _issuePlayerRow(
    UserModel p,
    String tag,
    Color tagColor, {
    VoidCallback? onTap,
  }) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(2.5.w),
          border: Border.all(
            color: onTap != null
                ? tagColor.withValues(alpha: 0.25)
                : Hp.line,
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: const BoxDecoration(
                color: Hp.fill,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.ink,
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                name.isEmpty ? p.email : name,
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
              decoration: BoxDecoration(
                color: tagColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(1.5.w),
              ),
              child: Text(
                tag,
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: tagColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Assign coach dialog ────────────────────────────────────────────────────────

  Future<void> _showAssignCoachDialog(
    BuildContext context,
    UserModel player,
    String gymId,
  ) async {
    final coaches = ref.read(adminCoachesProvider(gymId)).asData?.value ?? [];

    if (coaches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(L.t('No coaches available', 'لا يوجد كوتشات'))),
      );
      return;
    }

    final selected = await showDialog<UserModel>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          L.t('Assign Coach', 'تعيين كوتش'),
          style: TextStyle(
            color: Hp.ink,
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: coaches.length,
            itemBuilder: (_, i) {
              final c = coaches[i];
              final cName = '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim();
              return ListTile(
                leading: UserAvatar(
                  size: 11.w,
                  photoUrl: c.photoUrl,
                  avatarId: c.avatarId,
                  initials: cName.isNotEmpty ? cName[0].toUpperCase() : '',
                ),
                title: Text(
                  cName.isEmpty ? c.email : cName,
                  style: const TextStyle(color: Hp.ink),
                ),
                subtitle: Text(
                  c.email,
                  style: TextStyle(color: Hp.muted, fontSize: 11.5.sp),
                ),
                onTap: () => Navigator.pop(ctx, c),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: const TextStyle(color: Hp.muted),
            ),
          ),
        ],
      ),
    );

    if (selected == null || !context.mounted) return;

    final coachName = '${selected.firstName ?? ''} ${selected.lastName ?? ''}'
        .trim();
    final adminRepo = ref.read(adminRepositoryProvider);

    try {
      await adminRepo.assignCoachToPlayer(
        playerUid: player.uid,
        coachUid: selected.uid,
        coachName: coachName.isEmpty ? selected.email : coachName,
        gymId: gymId,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              L.t('Coach assigned successfully', 'تم تعيين الكوتش بنجاح'),
            ),
            backgroundColor: Hp.good,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Hp.danger,
          ),
        );
      }
    }
  }

  // ── Player row ────────────────────────────────────────────────────────────────

  Widget _buildPlayerRow(
    BuildContext context,
    WidgetRef ref,
    UserModel player,
    String gymId,
  ) {
    final now = DateTime.now();
    bool isExpiring = false;
    int daysLeft = 999;
    if (player.subscriptionEnd != null) {
      daysLeft = player.subscriptionEnd!.difference(now).inDays;
      if (daysLeft >= 0 && daysLeft <= 7) isExpiring = true;
    }

    // Expired outranks the manual isActive flag: the account is already
    // auto-blocked, so it must not render with the green "active" border.
    final borderColor = player.isSubscriptionExpired
        ? Hp.muted
        : isExpiring
            ? Hp.orange
            : (player.isActive
                ? Hp.good
                : Hp.danger);
    final badgeColor = isExpiring
        ? Hp.orange
        : Hp.blue;

    return GestureDetector(
      onTap: () => _showPlayerDetailSheet(context, ref, player, gymId),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(
            color: Hp.line,
            width: 0.5,
          ),
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(3.5.w),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Colored left accent bar
                Container(width: 3, color: borderColor),
                // Card content
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(3.w),
                    child: Row(
                      children: [
                        // Avatar
                        Container(
                          width: 13.w,
                          height: 13.w,
                          decoration: const BoxDecoration(
                            color: Hp.line,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            (player.firstName?.isNotEmpty ?? false
                                    ? player.firstName![0]
                                    : '?')
                                .toUpperCase(),
                            style: TextStyle(
                              fontSize: 19.sp,
                              fontWeight: FontWeight.w800,
                              color: borderColor,
                            ),
                          ),
                        ),
                        SizedBox(width: 3.w),
                        // Name + status + coach
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${player.firstName ?? ''} ${player.lastName ?? ''}'
                                        .trim()
                                        .isEmpty
                                    ? player.email
                                    : '${player.firstName ?? ''} ${player.lastName ?? ''}'
                                          .trim(),
                                style: TextStyle(
                                  fontSize: 16.5.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Hp.ink,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              SizedBox(height: 0.3.h),
                              Text(
                                isExpiring
                                    ? L.t(
                                        'Expires in $daysLeft days',
                                        'ينتهي خلال $daysLeft يوم',
                                      )
                                    : (player.isActive
                                          ? L.t('Active', 'نشط')
                                          : L.t('Suspended', 'موقوف')),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: isExpiring
                                      ? Hp.orangeText
                                      : (player.isActive
                                            ? Hp.goodText
                                            : Hp.danger),
                                ),
                              ),
                              if (bodyDataStateOfModel(player) !=
                                  BodyDataState.ok) ...[
                                SizedBox(height: 0.3.h),
                                BodyDataStatusPill(player: player),
                              ],
                              SizedBox(height: 0.2.h),
                              Row(
                                children: [
                                  AppGlyph(
                                    PhosphorIconsDuotone.barbell,
                                    size: 12.sp,
                                    color: Hp.faint,
                                  ),
                                  SizedBox(width: 1.w),
                                  Flexible(
                                    child: Text(
                                      player.assignedCoachName
                                                  ?.trim()
                                                  .isNotEmpty ??
                                              false
                                          ? player.assignedCoachName!
                                          : L.t('No coach', 'بدون كوتش'),
                                      style: TextStyle(
                                        fontSize: 13.sp,
                                        color:
                                            player.assignedCoachName
                                                    ?.trim()
                                                    .isNotEmpty ??
                                                false
                                            ? Hp.blueText
                                            : Hp.muted,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 2.w),
                        // Plan badge + date + chevron
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (player.subscriptionPlan != null &&
                                player.subscriptionPlan!.isNotEmpty)
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 3.w,
                                  vertical: 0.8.h,
                                ),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(2.w),
                                ),
                                child: Text(
                                  player.subscriptionPlan!,
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800,
                                    color: isExpiring ? Hp.orangeText : Hp.blueText,
                                  ),
                                ),
                              ),
                            SizedBox(height: 0.5.h),
                            Text(
                              player.subscriptionEnd != null
                                  ? DateFormat(
                                      'MMM d',
                                    ).format(player.subscriptionEnd!)
                                  : '',
                              style: TextStyle(
                                fontSize: 13.sp,
                                color: Hp.muted,
                              ),
                            ),
                            SizedBox(height: 0.5.h),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Its own tap target inside a tappable card.
                                // HitTestBehavior.opaque on the button means
                                // it wins the gesture, so this does not open
                                // the detail sheet by accident.
                                WhatsAppDuesButton(
                                  phone: player.phone,
                                  playerName:
                                      '${player.firstName ?? ''} ${player.lastName ?? ''}'
                                          .trim(),
                                  amountDue: player.amountRemaining,
                                  compact: true,
                                ),
                                SizedBox(width: 1.5.w),
                                AppGlyph(
                                  PhosphorIconsDuotone.caretRight, matchTextDirection: true,
                                  color: Hp.muted,
                                  size: 16.sp,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Player detail bottom sheet ────────────────────────────────────────────────

  void _showPlayerDetailSheet(
    BuildContext context,
    WidgetRef ref,
    UserModel player,
    String gymId,
  ) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PlayerDetailSheet(
        player: player,
        gymId: gymId,
        adminRepo: ref.read(adminRepositoryProvider),
        onRefresh: () => ref.invalidate(adminPlayersProvider(gymId)),
      ),
    );
  }

  // ── Add player bottom sheet ───────────────────────────────────────────────────

  void _showAddPlayerSheet(BuildContext context, WidgetRef ref, String gymId) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddPlayerSheet(
        gymId: gymId,
        onAdded: () => ref.invalidate(adminPlayersProvider(gymId)),
      ),
    );
  }
}
