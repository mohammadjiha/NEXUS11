import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui show TextDirection;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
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

import '../../../auth/data/auth_repository.dart';
import '../../../coach/data/coach_repository.dart';
import '../../../coach/presentation/screens/members_management_screen.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../screens/admin_dashboard_screen.dart';
import '../screens/archived_players_screen.dart';
import '../screens/import_players_screen.dart';
import '../../../../../core/localization/app_localizations.dart';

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

    var filtered = _applyFilter(players, filter);
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      filtered = filtered.where((p) {
        final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.toLowerCase();
        final email = p.email.toLowerCase();
        return name.contains(q) || email.contains(q);
      }).toList();
    }

    return SafeArea(
      child: Column(
        children: [
          _buildTopbar(context, ref, players.length, gymId),
          if (_searchOpen) _buildSearchBar(),
          _buildFilterRow(ref, filter, players),
          _buildTabs(ref, tabIndex),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async =>
                  ref.invalidate(adminPlayersProvider(gymId)),
              color: const Color(0xFFFF3B30),
              backgroundColor: const Color(0xFF1C1C1E),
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

  Widget _buildTopbar(
    BuildContext context,
    WidgetRef ref,
    int totalPlayers,
    String gymId,
  ) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              GestureDetector(
                onTap: () =>
                    ref.read(adminBottomNavProvider.notifier).setIndex(0),
                child: Container(
                  width: 9.w,
                  height: 9.w,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: Colors.white,
                    size: 14.sp,
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              Text(
                L.t('Players ($totalPlayers)', 'اللاعبون ($totalPlayers)'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(
                children: [
                  // Import players button
                  GestureDetector(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ImportPlayersScreen(),
                      ),
                    ),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF5BA8FF).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.upload_file_rounded,
                            color: const Color(0xFF5BA8FF),
                            size: 15.sp,
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            L.t('Import', 'استيراد'),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF5BA8FF),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  // Archive button
                  GestureDetector(
                    onTap: () {
                      final user = ref
                          .read(currentUserModelProvider)
                          .asData
                          ?.value;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ArchivedPlayersScreen(
                            gymId: gymId,
                            gymName: user?.gymId ?? L.t('Gym', 'النادي'),
                          ),
                        ),
                      );
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.2.h,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.archive_rounded,
                            color: Colors.amber,
                            size: 15.sp,
                          ),
                          SizedBox(width: 1.5.w),
                          Text(
                            L.t('Archive', 'الأرشيف'),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w700,
                              color: Colors.amber,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  _buildTopBtn(
                    icon: Icons.receipt_long,
                    color: const Color(0xFF34C759),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CommissionHistoryScreen(),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  _buildTopBtn(
                    icon: Icons.person_add_rounded,
                    onTap: () => _showAddPlayerSheet(context, ref, gymId),
                  ),
                  SizedBox(width: 2.w),
                  _buildTopBtn(
                    icon: Icons.search_rounded,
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBtn({
    required IconData icon,
    required VoidCallback onTap,
    Color? color,
  }) {
    final iconColor = color ?? Colors.white;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: color != null
              ? color.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.08),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: iconColor, size: 18.sp),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.h),
      child: TextField(
        controller: _searchCtrl,
        autofocus: true,
        style: TextStyle(color: Colors.white, fontSize: 16.sp),
        decoration: InputDecoration(
          hintText: L.t('Search by name or email…', 'ابحث بالاسم أو الإيميل…'),
          hintStyle: TextStyle(color: Colors.white54, fontSize: 16.sp),
          prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54),
          suffixIcon: _searchQuery.isNotEmpty
              ? GestureDetector(
                  onTap: () {
                    setState(() {
                      _searchQuery = '';
                      _searchCtrl.clear();
                    });
                  },
                  child: const Icon(Icons.clear, color: Colors.white54),
                )
              : null,
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.08),
          contentPadding: EdgeInsets.symmetric(
            horizontal: 4.w,
            vertical: 1.2.h,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(3.w),
            borderSide: BorderSide.none,
          ),
        ),
        onChanged: (v) => setState(() => _searchQuery = v),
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
      Color(0xFF5BA8FF),
      Color(0xFF34C759),
      Color(0xFFAF52DE),
      Color(0xFFFF9F0A),
      Color(0xFF30D158),
      Color(0xFF64D2FF),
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
            const Color(0xFFFF3B30),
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
            const Color(0xFFFF9500),
          ),
          _buildFilterChip(
            ref,
            'expired',
            currentFilter,
            L.t('Expired ($cExpired)', 'منتهي ($cExpired)'),
            const Color(0xFF8E8E93),
          ),
          _buildFilterChip(
            ref,
            'suspended',
            currentFilter,
            L.t('Suspended ($cSuspended)', 'موقوف ($cSuspended)'),
            const Color(0xFFFF3B30),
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
        decoration: BoxDecoration(
          color: isSel
              ? baseColor
              : (baseColor == Colors.white
                    ? Colors.white.withValues(alpha: 0.07)
                    : baseColor.withValues(alpha: 0.15)),
          borderRadius: BorderRadius.circular(6.w),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
            color: isSel
                ? (baseColor == Colors.white
                      ? const Color(0xFF0A0A0F)
                      : Colors.white)
                : (baseColor == Colors.white
                      ? Colors.white.withValues(alpha: 0.5)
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
        color: Colors.white.withValues(alpha: 0.06),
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
                ? Colors.white.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(2.5.w),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w700,
              color: isSel ? Colors.white : Colors.white.withValues(alpha: 0.3),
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
            style: TextStyle(color: Colors.white54, fontSize: 14.sp),
          ),
        );
      }
      return ListView.builder(
        padding: EdgeInsets.only(top: 1.h, bottom: 12.h),
        itemCount: players.length,
        itemBuilder: (ctx, i) =>
            _buildPlayerRow(context, ref, players[i], gymId),
      );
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
          style: TextStyle(color: Colors.white54, fontSize: 12.sp),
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
      final g = p.goal ?? 'unknown';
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
        _statBar(L.t('Active', 'نشط'), active, total, const Color(0xFF34C759)),
        _statBar(
          L.t('Inactive', 'غير نشط'),
          inactive,
          total,
          const Color(0xFFFF3B30),
        ),
        _statBar(
          L.t('Expired', 'منتهي'),
          expired,
          total,
          const Color(0xFFFF9500),
        ),
        _statBar(
          L.t('Expiring ≤7d', 'ينتهي ≤7 أيام'),
          expiring,
          total,
          const Color(0xFFFFCC00),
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
                const Color(0xFFFF9500),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: _kpiCard(
                L.t('Avg / Player', 'متوسط / لاعب'),
                '${avgDebt.toStringAsFixed(0)} JD',
                const Color(0xFF5BA8FF),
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
          const Color(0xFF5BA8FF),
        ),
        _statBar(L.t('No coach', 'بدون كوتش'), noCoach, total, Colors.white30),
        SizedBox(height: 2.h),

        // ── Goal distribution ──────────────────────────────────────────────
        if (goalCounts.isNotEmpty) ...[
          _perfSection(L.t('GOAL DISTRIBUTION', 'توزيع الأهداف')),
          ...goalCounts.entries.map((e) {
            final label =
                {
                  'build_muscle': L.t('Build Muscle 💪', 'بناء عضل 💪'),
                  'lose_fat': L.t('Lose Fat 🔥', 'خسارة دهون 🔥'),
                  'maintain': L.t('Maintain ⚖️', 'محافظة ⚖️'),
                  'get_fit': L.t('Get Fit 🏃', 'لياقة 🏃'),
                }[e.key] ??
                e.key;
            return _statBar(label, e.value, total, const Color(0xFFBF5AF2));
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
                  Colors.white70,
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
    if (bmi <= 0) return Colors.white38;
    if (bmi < 18.5) return const Color(0xFF5BA8FF);
    if (bmi < 25) return const Color(0xFF34C759);
    if (bmi < 30) return const Color(0xFFFF9500);
    return const Color(0xFFFF3B30);
  }

  Widget _perfSection(String title) => Padding(
    padding: EdgeInsets.only(bottom: 1.h, top: 0.5.h),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 12.sp,
        fontWeight: FontWeight.w700,
        color: Colors.white38,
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
                  color: Colors.white,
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
              backgroundColor: Colors.white.withValues(alpha: 0.08),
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
              color: Colors.white54,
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
            Text('✅', style: TextStyle(fontSize: 48.sp)),
            SizedBox(height: 2.h),
            Text(
              L.t('No issues found', 'لا توجد مشاكل'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t('All players are in good standing', 'كل اللاعبين وضعهم سليم'),
              style: TextStyle(color: Colors.white38, fontSize: 11.sp),
            ),
          ],
        ),
      );
    }

    return ListView(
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
                const Color(0xFFFF3B30),
              ),
            if (expiringSoon.isNotEmpty)
              _issueChip(
                L.t(
                  '${expiringSoon.length} Expiring',
                  '${expiringSoon.length} ينتهي قريباً',
                ),
                const Color(0xFFFF9500),
              ),
            if (unpaid.isNotEmpty)
              _issueChip(
                L.t('${unpaid.length} Unpaid', '${unpaid.length} غير مدفوع'),
                const Color(0xFFFFCC00),
              ),
            if (noCoach.isNotEmpty)
              _issueChip(
                L.t(
                  '${noCoach.length} No Coach',
                  '${noCoach.length} بدون كوتش',
                ),
                const Color(0xFF5BA8FF),
              ),
            if (suspended.isNotEmpty)
              _issueChip(
                L.t(
                  '${suspended.length} Suspended',
                  '${suspended.length} موقوف',
                ),
                Colors.white38,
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
          ...expired.map(
            (p) => _issuePlayerRow(
              p,
              L.t(
                '${p.subscriptionEnd!.difference(now).inDays.abs()}d ago',
                'قبل ${p.subscriptionEnd!.difference(now).inDays.abs()} يوم',
              ),
              const Color(0xFFFF3B30),
            ),
          ),
          SizedBox(height: 1.5.h),
        ],

        // ── Expiring soon ──────────────────────────────────────────────────
        if (expiringSoon.isNotEmpty) ...[
          _issueSection(
            L.t('🟠 EXPIRING IN ≤ 7 DAYS', '🟠 تنتهي خلال ≤ 7 أيام'),
            expiringSoon.length,
          ),
          ...expiringSoon.map((p) {
            final days = p.subscriptionEnd!.difference(now).inDays;
            return _issuePlayerRow(
              p,
              days == 0
                  ? L.t('today', 'اليوم')
                  : L.t(
                      'in $days day${days == 1 ? '' : 's'}',
                      'خلال $days يوم',
                    ),
              const Color(0xFFFF9500),
            );
          }),
          SizedBox(height: 1.5.h),
        ],

        // ── Unpaid balances ────────────────────────────────────────────────
        if (unpaid.isNotEmpty) ...[
          _issueSection(
            L.t('💰 UNPAID BALANCES', '💰 مبالغ غير مدفوعة'),
            unpaid.length,
          ),
          ...unpaid
              .take(10)
              .map(
                (p) => _issuePlayerRow(
                  p,
                  L.t(
                    '${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD owed',
                    'عليه ${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD',
                  ),
                  const Color(0xFFFFCC00),
                ),
              ),
          if (unpaid.length > 10)
            Padding(
              padding: EdgeInsets.only(left: 2.w, bottom: 0.5.h),
              child: Text(
                L.t(
                  '+ ${unpaid.length - 10} more',
                  '+ ${unpaid.length - 10} إضافي',
                ),
                style: TextStyle(color: Colors.white38, fontSize: 10.sp),
              ),
            ),
          SizedBox(height: 1.5.h),
        ],

        // ── No coach ──────────────────────────────────────────────────────
        if (noCoach.isNotEmpty) ...[
          _issueSection(
            L.t('👤 NO COACH ASSIGNED', '👤 بدون كوتش معيّن'),
            noCoach.length,
          ),
          ...noCoach.map(
            (p) => _issuePlayerRow(
              p,
              L.t('Assign +', 'تعيين +'),
              const Color(0xFF5BA8FF),
              onTap: () => _showAssignCoachDialog(context, p, gymId),
            ),
          ),
          SizedBox(height: 1.5.h),
        ],

        // ── Suspended ─────────────────────────────────────────────────────
        if (suspended.isNotEmpty) ...[
          _issueSection(
            L.t('⛔ SUSPENDED ACCOUNTS', '⛔ حسابات موقوفة'),
            suspended.length,
          ),
          ...suspended.map(
            (p) =>
                _issuePlayerRow(p, L.t('Suspended', 'موقوف'), Colors.white38),
          ),
        ],
      ],
    );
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
      child: Text(
        '$title ($count)',
        style: TextStyle(
          fontSize: 13.sp,
          fontWeight: FontWeight.w700,
          color: Colors.white38,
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
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(2.5.w),
          border: Border.all(
            color: onTap != null
                ? tagColor.withValues(alpha: 0.25)
                : Colors.white.withValues(alpha: 0.07),
            width: 0.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 12.w,
              height: 12.w,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                name.isEmpty ? p.email : name,
                style: TextStyle(
                  color: Colors.white,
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
                  fontSize: 11.sp,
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
        backgroundColor: const Color(0xFF1C1C1E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          L.t('Assign Coach', 'تعيين كوتش'),
          style: TextStyle(
            color: Colors.white,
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
                leading: CircleAvatar(
                  backgroundColor: const Color(
                    0xFF5BA8FF,
                  ).withValues(alpha: 0.15),
                  child: Text(
                    cName.isNotEmpty ? cName[0].toUpperCase() : '?',
                    style: const TextStyle(
                      color: Color(0xFF5BA8FF),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                title: Text(
                  cName.isEmpty ? c.email : cName,
                  style: const TextStyle(color: Colors.white),
                ),
                subtitle: Text(
                  c.email,
                  style: TextStyle(color: Colors.white38, fontSize: 9.sp),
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
              style: TextStyle(color: Colors.white54),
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
            backgroundColor: const Color(0xFF34C759),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: const Color(0xFFFF3B30),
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
        ? const Color(0xFF8E8E93)
        : isExpiring
            ? const Color(0xFFFF9500)
            : (player.isActive
                ? const Color(0xFF34C759)
                : const Color(0xFFFF3B30));
    final badgeColor = isExpiring
        ? const Color(0xFFFF9500)
        : const Color(0xFF5BA8FF);

    return GestureDetector(
      onTap: () => _showPlayerDetailSheet(context, ref, player, gymId),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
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
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.1),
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
                                  color: Colors.white,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              SizedBox(height: 0.3.h),
                              Text(
                                isExpiring
                                    ? L.t(
                                        'Expires in $daysLeft days ⚠️',
                                        'ينتهي خلال $daysLeft يوم ⚠️',
                                      )
                                    : (player.isActive
                                          ? L.t('Active', 'نشط')
                                          : 'Suspended'),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  color: isExpiring
                                      ? const Color(0xFFFF9500)
                                      : (player.isActive
                                            ? Colors.white54
                                            : const Color(0xFFFF3B30)),
                                ),
                              ),
                              SizedBox(height: 0.2.h),
                              Row(
                                children: [
                                  Icon(
                                    Icons.fitness_center_rounded,
                                    size: 12.sp,
                                    color: Colors.white24,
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
                                            ? const Color(0xFF5BA8FF)
                                            : Colors.white38,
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
                                    color: badgeColor,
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
                                color: Colors.white.withValues(alpha: 0.4),
                              ),
                            ),
                            SizedBox(height: 0.5.h),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white30,
                              size: 16.sp,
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
    showModalBottomSheet(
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
    showModalBottomSheet(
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

// ─── Player Detail Sheet ──────────────────────────────────────────────────────

class _PlayerDetailSheet extends ConsumerStatefulWidget {
  final UserModel player;
  final String gymId;
  final AdminRepository adminRepo;
  final VoidCallback onRefresh;

  const _PlayerDetailSheet({
    required this.player,
    required this.gymId,
    required this.adminRepo,
    required this.onRefresh,
  });

  @override
  ConsumerState<_PlayerDetailSheet> createState() => _PlayerDetailSheetState();
}

class _PlayerDetailSheetState extends ConsumerState<_PlayerDetailSheet> {
  bool _loading = false;
  final _resetPwCtrl = TextEditingController();
  bool _savingPw = false;
  // Local ScaffoldMessenger so SnackBars render ON TOP of this bottom sheet
  // instead of behind it on the page underneath.
  final GlobalKey<ScaffoldMessengerState> _sheetMessengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void dispose() {
    _resetPwCtrl.dispose();
    super.dispose();
  }

  // ── Freeze / Unfreeze Subscription ───────────────────────────────────────────

  Future<void> _showFreezeDialog() async {
    final p = widget.player;
    if (p.isFrozen) {
      // Unfreeze
      final confirm = await _confirm(
        L.t('Unfreeze Subscription?', 'إلغاء تجميد الاشتراك؟'),
        L.t(
          'The freeze will be removed. The subscription end date was already extended when the freeze started.',
          'سيتم إلغاء التجميد. تم تمديد تاريخ نهاية الاشتراك عند بدء التجميد.',
        ),
      );
      if (!confirm) return;
      setState(() => _loading = true);
      try {
        await widget.adminRepo.unfreezePlayerSubscription(
          gymId: widget.gymId,
          playerUid: p.uid,
        );
        widget.onRefresh();
        if (mounted) Navigator.pop(context);
        _snack(L.t('Subscription unfrozen', 'تم إلغاء تجميد الاشتراك'));
      } catch (e) {
        _snack('Error: $e');
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    } else {
      // Show freeze dialog
      int days = 7;
      String reason = 'travel';
      await showDialog(
        context: context,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setDlg) => AlertDialog(
              backgroundColor: const Color(0xFF1C1C1E),
              title: Text(
                L.t('Freeze Subscription', 'تجميد الاشتراك'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Freeze duration (days):', 'مدة التجميد (أيام):'),
                    style: TextStyle(color: Colors.white70, fontSize: 14.sp),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        onPressed: () =>
                            setDlg(() => days = (days - 1).clamp(1, 180)),
                        icon: Icon(
                          Icons.remove_circle_outline,
                          color: Colors.white70,
                          size: 28.sp,
                        ),
                      ),
                      Text(
                        '$days',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 40.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setDlg(() => days = (days + 1).clamp(1, 180)),
                        icon: Icon(
                          Icons.add_circle_outline,
                          color: Colors.white70,
                          size: 28.sp,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    L.t('Reason:', 'السبب:'),
                    style: TextStyle(color: Colors.white70, fontSize: 14.sp),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: ['travel', 'injury', 'personal', 'other'].map((
                      r,
                    ) {
                      return GestureDetector(
                        onTap: () => setDlg(() => reason = r),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: reason == r
                                ? const Color(0xFF5BA8FF)
                                : Colors.white12,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            r,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(
                    L.t('Cancel', 'إلغاء'),
                    style: TextStyle(color: Colors.white54, fontSize: 15.sp),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(
                    L.t('Freeze', 'تجميد'),
                    style: TextStyle(
                      color: const Color(0xFF5BA8FF),
                      fontSize: 15.sp,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ).then((confirmed) async {
        if (confirmed != true) return;
        setState(() => _loading = true);
        try {
          await widget.adminRepo.freezePlayerSubscription(
            gymId: widget.gymId,
            playerUid: p.uid,
            freezeDays: days,
            reason: reason,
            currentSubscriptionEnd: p.subscriptionEnd ?? DateTime.now(),
          );
          widget.onRefresh();
          if (mounted) Navigator.pop(context);
          _snack(
            L.t(
              'Subscription frozen for $days day(s); end date extended',
              'تم تجميد الاشتراك لمدة $days يوم وتم تمديد تاريخ الانتهاء',
            ),
          );
        } catch (e) {
          _snack('Error: $e');
        } finally {
          if (mounted) setState(() => _loading = false);
        }
      });
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(
          title,
          style: TextStyle(
            color: Colors.white,
            fontSize: 15.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          body,
          style: TextStyle(color: Colors.white70, fontSize: 11.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Confirm', 'تأكيد'),
              style: TextStyle(color: Color(0xFFFF3B30)),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  // ── Suspend / Reactivate ──────────────────────────────────────────────────────

  Future<void> _toggleStatus() async {
    final suspending = widget.player.isActive;
    final newActive = !suspending;
    setState(() => _loading = true);
    try {
      await widget.adminRepo.updatePlayerStatus(
        gymId: widget.gymId,
        uid: widget.player.uid,
        isActive: newActive,
      );

      // ── إشعار للاعب ──────────────────────────────────────────────────────
      final adminUid = FirebaseAuth.instance.currentUser?.uid ?? '';
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.player.uid)
          .collection('notifications')
          .add({
            'type': suspending ? 'account_suspended' : 'account_reactivated',
            'title': suspending
                ? L.t('Account Suspended', 'تم إيقاف الحساب')
                : L.t('Account Reactivated', 'تمت إعادة تفعيل الحساب'),
            'body': suspending
                ? L.t(
                    'Your gym account has been temporarily suspended. Please contact your gym admin for more information.',
                    'تم إيقاف حسابك بالنادي مؤقتًا. يرجى التواصل مع إدارة النادي لمزيد من المعلومات.',
                  )
                : L.t(
                    'Your gym account has been reactivated. Welcome back! 🎉',
                    'تمت إعادة تفعيل حسابك بالنادي. أهلاً بعودتك! 🎉',
                  ),
            'senderId': adminUid,
            'isRead': false,
            'createdAt': FieldValue.serverTimestamp(),
          });

      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(
        newActive
            ? L.t('Player reactivated ✅', 'تمت إعادة تفعيل اللاعب ✅')
            : L.t('Player suspended 🔴', 'تم إيقاف اللاعب 🔴'),
      );
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Assign Coach ──────────────────────────────────────────────────────────────

  Future<void> _showAssignCoach() async {
    final coachesAsync = ref.watch(adminCoachesProvider(widget.gymId));
    final coaches = coachesAsync.asData?.value ?? [];

    if (coaches.isEmpty) {
      _snack(L.t('No coaches found in this gym', 'لا يوجد كوتشات بهذا النادي'));
      return;
    }

    final selected = await showDialog<UserModel>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(
          L.t('Assign Coach', 'تعيين كوتش'),
          style: TextStyle(
            color: Colors.white,
            fontSize: 18.sp,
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
              final name = '${c.firstName ?? ''} ${c.lastName ?? ''}'.trim();
              return ListTile(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 2.w,
                  vertical: 0.5.h,
                ),
                leading: CircleAvatar(
                  radius: 5.w,
                  backgroundColor: Colors.white12,
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                title: Text(
                  name.isEmpty ? c.email : name,
                  style: TextStyle(color: Colors.white, fontSize: 14.sp),
                ),
                subtitle: Text(
                  c.email,
                  style: TextStyle(color: Colors.white54, fontSize: 11.sp),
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
              style: TextStyle(color: Colors.white54),
            ),
          ),
          if (widget.player.assignedCoachUid != null)
            TextButton(
              onPressed: () async {
                Navigator.pop(ctx);
                await widget.adminRepo.removeCoachFromPlayer(
                  playerUid: widget.player.uid,
                  gymId: widget.gymId,
                );
                widget.onRefresh();
                _snack(L.t('Coach removed', 'تمت إزالة الكوتش'));
              },
              child: Text(
                L.t('Remove Coach', 'إزالة الكوتش'),
                style: TextStyle(color: Color(0xFFFF3B30)),
              ),
            ),
        ],
      ),
    );

    if (selected == null) return;
    setState(() => _loading = true);
    try {
      final coachName = '${selected.firstName ?? ''} ${selected.lastName ?? ''}'
          .trim();
      await widget.adminRepo.assignCoachToPlayer(
        playerUid: widget.player.uid,
        coachUid: selected.uid,
        coachName: coachName,
        gymId: widget.gymId,
      );
      widget.onRefresh();
      if (mounted) Navigator.pop(context);
      _snack(L.t('Coach assigned ✅', 'تم تعيين الكوتش ✅'));
    } catch (e) {
      _snack('Error: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Edit Player (all fields) ──────────────────────────────────────────────────

  void _showEditPlayer(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: AddPlayerForm(player: widget.player),
      ),
    );
  }

  // ── Update Subscription ───────────────────────────────────────────────────────

  void _showUpdateSubscription() {
    final adminUid =
        ref.read(currentUserModelProvider).asData?.value?.uid ?? '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _UpdateSubscriptionSheet(
        player: widget.player,
        adminRepo: widget.adminRepo,
        gymId: widget.gymId,
        adminUid: adminUid,
        onUpdated: () {
          widget.onRefresh();
          Navigator.pop(context);
        },
      ),
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    _sheetMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg, style: TextStyle(fontSize: 15.sp)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Use live stream so any Firestore write (payment add/delete/sub update)
    // reflects immediately without reopening the sheet.
    final playerAsync = ref.watch(_adminPlayerDocProvider(widget.player.uid));
    final p = playerAsync.asData?.value ?? widget.player;
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final isExpired = p.subscriptionEnd?.isBefore(DateTime.now()) ?? false;

    // Paid / total / remaining are read from the player document's STORED
    // totals — the single source of truth that every mutation keeps current:
    //   • addPayment / deletePayment increment or clear these fields,
    //   • edit-player and subscription-update SET them directly.
    // The document is streamed live (_adminPlayerDocProvider), so a change or
    // deletion made from the admin, coach, OR super-admin screens shows here
    // instantly. (Previously this summed the payment-records stream instead,
    // which meant editing the paid amount — or any change that didn't add/
    // remove an individual record — never updated this sheet.)
    final realPaid = p.amountPaid ?? 0.0;
    final realTotal = (p.totalAmount ?? 0.0) > 0 ? p.totalAmount! : realPaid;
    final realRemaining = (p.amountRemaining ?? (realTotal - realPaid)).clamp(
      0.0,
      double.infinity,
    );

    // Professional bottom-sheet pattern: DraggableScrollableSheet. It opens
    // at a sensible default height, the user can drag the handle to expand
    // it toward the full screen or shrink it back down, and its scroll
    // position and available height are handled by one single mechanism
    // (its own internal ScrollController) instead of manually-guessed fixed
    // percentages fighting with the keyboard. Wrapped in a Scaffold so its
    // SnackBars (via _sheetMessengerKey) render ON TOP of the sheet's own
    // content instead of behind it — keep that part as-is.
    return ScaffoldMessenger(
      key: _sheetMessengerKey,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          builder: (context, scrollController) {
            return Container(
              padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
              ),
              child: SingleChildScrollView(
                controller: scrollController,
                child: Column(
                  children: [
                    // Drag handle
                    Container(
                      width: 12.w,
                      height: 4,
                      margin: EdgeInsets.only(bottom: 2.h),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),

                    // Header
                    Row(
                      children: [
                        Container(
                          width: 14.w,
                          height: 14.w,
                          decoration: const BoxDecoration(
                            color: Color(0xFF2C2C2E),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text('🧑', style: TextStyle(fontSize: 22.sp)),
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.isEmpty ? p.email : name,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16.sp,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: 0.5.h),
                              Text(
                                p.email,
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12.sp,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Edit button
                        GestureDetector(
                          onTap: () => _showEditPlayer(context),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 1.2.h,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF5BA8FF,
                              ).withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(2.w),
                              border: Border.all(
                                color: const Color(
                                  0xFF5BA8FF,
                                ).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.edit_rounded,
                                  color: const Color(0xFF5BA8FF),
                                  size: 15.sp,
                                ),
                                SizedBox(width: 1.w),
                                Text(
                                  L.t('Edit', 'تعديل'),
                                  style: TextStyle(
                                    color: const Color(0xFF5BA8FF),
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(width: 2.w),
                        // Status badge
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4.w,
                            vertical: 1.h,
                          ),
                          decoration: BoxDecoration(
                            color: (p.isActive && !isExpired)
                                ? Colors.green.withValues(alpha: 0.15)
                                : Colors.red.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(2.w),
                          ),
                          child: Text(
                            isExpired
                                ? L.t('Expired', 'منتهي')
                                : (p.isActive
                                      ? L.t('Active', 'نشط')
                                      : 'Suspended'),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w700,
                              color: (p.isActive && !isExpired)
                                  ? Colors.greenAccent
                                  : Colors.redAccent,
                            ),
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: 2.h),
                    Divider(color: Colors.white.withValues(alpha: 0.08)),
                    SizedBox(height: 2.h),

                    // Info grid
                    _buildInfoGrid(p, isExpired, realPaid, realRemaining),

                    SizedBox(height: 1.5.h),
                    Builder(
                      builder: (_) {
                        final total = realTotal;
                        final paid = realPaid;
                        final remaining = realRemaining;
                        final bool noData = total <= 0;
                        final double pct = noData
                            ? 0.0
                            : (paid / total).clamp(0.0, 1.0);
                        final Color barColor = noData
                            ? Colors.white24
                            : remaining <= 0
                            ? const Color(0xFF34C759)
                            : paid <= 0
                            ? const Color(0xFFFF3B30)
                            : const Color(0xFFFF9500);
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(1.w),
                          child: LinearProgressIndicator(
                            value: pct,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.08,
                            ),
                            valueColor: AlwaysStoppedAnimation(barColor),
                            minHeight: 6,
                          ),
                        );
                      },
                    ),

                    SizedBox(height: 2.h),

                    // ── Password card ────────────────────────────────────────────────
                    // The plaintext temp password now lives in the isolated
                    // users/{uid}/credentials/current subcollection (see
                    // firestore.rules), not on the bulk-loaded UserModel, so it has to
                    // be fetched on demand here rather than read off `p` directly.
                    _buildPasswordSection(context, p),

                    SizedBox(height: 2.h),

                    // Action buttons
                    if (_loading)
                      const CircularProgressIndicator(color: Color(0xFFFF3B30))
                    else
                      Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _actionBtn(
                                  icon: Icons.swap_horiz_rounded,
                                  label: L.t('Assign Coach', 'تعيين كوتش'),
                                  color: const Color(0xFF5BA8FF),
                                  onTap: _showAssignCoach,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: _actionBtn(
                                  icon: p.isActive
                                      ? Icons.block_rounded
                                      : Icons.check_circle_rounded,
                                  label: p.isActive
                                      ? L.t('Suspend', 'إيقاف')
                                      : L.t('Reactivate', 'إعادة تفعيل'),
                                  color: p.isActive
                                      ? const Color(0xFFFF3B30)
                                      : const Color(0xFF34C759),
                                  onTap: _toggleStatus,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: 2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2C2C2E),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _showUpdateSubscription,
                              icon: const Icon(
                                Icons.credit_card_rounded,
                                color: Color(0xFFFF9500),
                              ),
                              label: Text(
                                L.t('Edit Subscription', 'تعديل الاشتراك'),
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: widget.player.isFrozen
                                    ? const Color(
                                        0xFF34C759,
                                      ).withValues(alpha: 0.12)
                                    : const Color(
                                        0xFF5BA8FF,
                                      ).withValues(alpha: 0.12),
                                side: BorderSide(
                                  color: widget.player.isFrozen
                                      ? const Color(
                                          0xFF34C759,
                                        ).withValues(alpha: 0.5)
                                      : const Color(
                                          0xFF5BA8FF,
                                        ).withValues(alpha: 0.5),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _showFreezeDialog,
                              icon: Icon(
                                widget.player.isFrozen
                                    ? Icons.play_circle_rounded
                                    : Icons.ac_unit_rounded,
                                color: widget.player.isFrozen
                                    ? const Color(0xFF34C759)
                                    : const Color(0xFF5BA8FF),
                              ),
                              label: Text(
                                widget.player.isFrozen
                                    ? L.t(
                                        'Unfreeze (${widget.player.freezeDays}d frozen)',
                                        'إلغاء التجميد (مجمّد ${widget.player.freezeDays} يوم)',
                                      )
                                    : L.t(
                                        'Freeze Subscription ❄️',
                                        'تجميد الاشتراك ❄️',
                                      ),
                                style: TextStyle(
                                  color: widget.player.isFrozen
                                      ? const Color(0xFF34C759)
                                      : const Color(0xFF5BA8FF),
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: 2.h),
                          SizedBox(
                            width: double.infinity,
                            height: 6.h,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(
                                  0xFFFF3B30,
                                ).withValues(alpha: 0.12),
                                side: BorderSide(
                                  color: const Color(
                                    0xFFFF3B30,
                                  ).withValues(alpha: 0.5),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                              ),
                              onPressed: _deletePlayer,
                              icon: const Icon(
                                Icons.delete_forever_rounded,
                                color: Color(0xFFFF3B30),
                              ),
                              label: Text(
                                L.t('Delete User', 'حذف المستخدم'),
                                style: TextStyle(
                                  color: const Color(0xFFFF3B30),
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                    // ── Payment History ──────────────────────────────────────────
                    SizedBox(height: 2.h),
                    _buildAdminPaymentHistory(p),
                    SizedBox(height: 1.h),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildAdminPaymentHistory(UserModel player) {
    return _AdminPaymentHistorySection(
      player: player,
      adminRepo: widget.adminRepo,
    );
  }

  Future<void> _deletePlayer() async {
    final p = widget.player;
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1C1C1E),
        title: Text(
          L.t('Delete User', 'حذف المستخدم'),
          style: TextStyle(
            color: const Color(0xFFFF3B30),
            fontSize: 14.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          L.t(
            'Permanently delete "${name.isEmpty ? p.email : name}"?\n\nThe player\'s data will be removed from the system and this cannot be undone.',
            'هل أنت متأكد من حذف "${name.isEmpty ? p.email : name}" نهائياً؟\n\nسيتم حذف بيانات اللاعب من النظام ولا يمكن التراجع عن هذا الإجراء.',
          ),
          style: TextStyle(color: Colors.white70, fontSize: 11.sp),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              L.t('Cancel', 'إلغاء'),
              style: TextStyle(color: Colors.white54),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              L.t('Delete permanently', 'حذف نهائياً'),
              style: TextStyle(
                color: Color(0xFFFF3B30),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _loading = true);
    try {
      // ── Credit refund calculation ─────────────────────────────────────
      final commissionPaid = (p.commissionPaid ?? 0.0);
      if (commissionPaid > 0 &&
          p.subscriptionStart != null &&
          p.subscriptionEnd != null) {
        final credit = CommissionService.calcDeleteCredit(
          commissionPaid: commissionPaid,
          subscriptionStart: p.subscriptionStart!,
          subscriptionEnd: p.subscriptionEnd!,
          deleteDate: DateTime.now(),
        );
        if (credit > 0) {
          await CommissionService.addCredit(
            amount: credit,
            reason: 'player_deleted:${p.uid}',
          );
        }
      }
      // ─────────────────────────────────────────────────────────────────
      await widget.adminRepo.deletePlayer(
        gymId: widget.gymId,
        playerUid: p.uid,
        playerEmail: p.email,
      );
      widget.onRefresh();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('تم حذف ${name.isEmpty ? p.email : name} بنجاح'),
            backgroundColor: const Color(0xFFFF3B30),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _buildInfoGrid(
    UserModel p,
    bool isExpired,
    double realPaid,
    double realRemaining,
  ) {
    final rows = <MapEntry<String, String>>[
      MapEntry(
        L.t('Coach', 'الكوتش'),
        p.assignedCoachName?.trim().isNotEmpty ?? false
            ? p.assignedCoachName!
            : L.t('Unassigned', 'غير معيّن'),
      ),
      MapEntry(
        L.t('Plan', 'الخطة'),
        p.subscriptionPlan ?? L.t('None', 'لا يوجد'),
      ),
      MapEntry(
        L.t('Expires', 'ينتهي'),
        p.subscriptionEnd != null
            ? DateFormat('MMM d, yyyy').format(p.subscriptionEnd!)
            : '—',
      ),
      MapEntry(L.t('Paid', 'المدفوع'), '${realPaid.toStringAsFixed(0)} JD'),
      MapEntry(
        L.t('Remaining', 'المتبقي'),
        '${realRemaining.toStringAsFixed(0)} JD',
      ),
    ];
    return Column(
      children: rows
          .map(
            (e) => Padding(
              padding: EdgeInsets.symmetric(vertical: 0.8.h),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    e.key,
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    e.value,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  // ── WhatsApp helper ─────────────────────────────────────────────────────────
  Future<void> _sendViaWhatsApp(
    BuildContext context,
    String phone,
    String message,
  ) async {
    try {
      final digits = phone.replaceAll(RegExp(r'\D'), '');
      final normalized = digits.startsWith('962')
          ? digits
          : '962${digits.replaceAll(RegExp(r'^0+'), '')}';
      final url = Uri(
        scheme: 'https',
        host: 'wa.me',
        path: '/$normalized',
        queryParameters: {'text': message},
      );
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              'تعذّر فتح واتساب: $e',
              style: TextStyle(fontSize: 15.sp),
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Reset an existing player's password (and repair a bad login email) ───────
  Future<void> _resetPlayerPassword(BuildContext context, UserModel p) async {
    setState(() => _savingPw = true);
    // Fresh 8-char password.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final seed = DateTime.now().microsecondsSinceEpoch;
    final newPw = List.generate(
      8,
      (i) => chars[(seed + i * 7919) % chars.length],
    ).join();
    try {
      final result = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('updatePlayerPassword')
          .call({
            'targetUid': p.uid,
            'newPassword': newPw,
            // Auto-generated placeholder — player must still set their own on
            // first login.
            'temporary': true,
          });
      final authEmail =
          (result.data as Map?)?['authEmail'] as String? ?? p.email;
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              'تم إعادة التعيين ✅\nكلمة المرور: $newPw\nالإيميل: $authEmail',
              style: TextStyle(fontSize: 15.sp, height: 1.5),
            ),
            duration: const Duration(seconds: 8),
            backgroundColor: const Color(0xFF34C759),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      widget.onRefresh();
    } catch (e) {
      if (context.mounted) {
        _sheetMessengerKey.currentState?.showSnackBar(
          SnackBar(
            content: Text(
              'فشل إعادة التعيين: $e',
              style: TextStyle(fontSize: 15.sp),
            ),
            backgroundColor: const Color(0xFFFF3B30),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingPw = false);
    }
  }

  // ── Password section — fetches users/{uid}/credentials/current on demand ──
  Widget _buildPasswordSection(BuildContext context, UserModel p) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance
          .collection('users')
          .doc(p.uid)
          .collection('credentials')
          .doc('current')
          .get(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final pw = snap.data?.data()?['password'] as String?;
        if (pw == null || pw.isEmpty) {
          return _buildNoPasswordCard(context, p);
        }
        return _buildPasswordCard(context, p, pw);
      },
    );
  }

  // ── Password card (has temporaryPassword) ────────────────────────────────────
  Widget _buildPasswordCard(BuildContext context, UserModel p, String pw) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    // authEmail = the real Firebase Auth email used for login
    // Falls back to p.email only if authEmail hasn't been saved yet
    final loginEmail = (p.authEmail != null && p.authEmail!.isNotEmpty)
        ? p.authEmail!
        : p.email;
    final msg =
        'مرحباً $name 👋\n'
        'بيانات حسابك في تطبيق NEXUS:\n'
        '📧 الإيميل: $loginEmail\n'
        '🔑 كلمة المرور: $pw';

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: const Color(0xFFFF9500).withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: const Color(0xFFFF9500).withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.lock_rounded,
                color: Color(0xFFFF9500),
                size: 16,
              ),
              SizedBox(width: 2.w),
              Text(
                'بيانات الدخول',
                style: TextStyle(
                  color: const Color(0xFFFF9500),
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          // Email row — shows actual Firebase Auth login email
          Row(
            children: [
              Icon(Icons.email_outlined, color: Colors.white54, size: 16.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  loginEmail,
                  style: TextStyle(color: Colors.white70, fontSize: 15.sp),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          // Password row
          Row(
            children: [
              Icon(Icons.key_rounded, color: Colors.white54, size: 16.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  pw,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          // ── Message preview ────────────────────────────────────────────
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(3.w),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.25),
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: Text(
              msg,
              style: TextStyle(
                color: Colors.white70,
                fontSize: 14.sp,
                height: 1.6,
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          // Action buttons row
          Row(
            children: [
              // Copy button
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: msg));
                    _sheetMessengerKey.currentState?.showSnackBar(
                      SnackBar(
                        content: Text(
                          'تم نسخ الرسالة ✅',
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        duration: const Duration(seconds: 2),
                        backgroundColor: Colors.blueGrey[800],
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(2.w),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.copy_rounded,
                          color: Colors.white70,
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          'نسخ',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              // WhatsApp button
              Expanded(
                child: GestureDetector(
                  onTap: () {
                    final phone = p.phone ?? '';
                    if (phone.isEmpty) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            'لا يوجد رقم هاتف لهذا اللاعب',
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    _sendViaWhatsApp(context, phone, msg);
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFF25D366).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                      border: Border.all(
                        color: const Color(0xFF25D366).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.send_rounded,
                          color: const Color(0xFF25D366),
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          'واتساب',
                          style: TextStyle(
                            color: const Color(0xFF25D366),
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: 3.w),
              // Reset password again (regenerates + repairs a bad login email).
              Expanded(
                child: GestureDetector(
                  onTap: _savingPw
                      ? null
                      : () => _resetPlayerPassword(context, p),
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF9500).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(2.w),
                      border: Border.all(
                        color: const Color(0xFFFF9500).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.lock_reset_rounded,
                          color: const Color(0xFFFF9500),
                          size: 16.sp,
                        ),
                        SizedBox(width: 1.5.w),
                        Text(
                          'إعادة تعيين',
                          style: TextStyle(
                            color: const Color(0xFFFF9500),
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── No password card (old data / no temporaryPassword saved) ─────────────────
  Widget _buildNoPasswordCard(BuildContext context, UserModel p) {
    return StatefulBuilder(
      builder: (ctx, setSt) {
        return Container(
          padding: EdgeInsets.all(4.w),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(3.w),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Icon(
                    Icons.lock_open_rounded,
                    color: Colors.white38,
                    size: 20.sp,
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    'كلمة المرور غير محفوظة',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.5.h),
              // Option 1: Send reset email
              GestureDetector(
                onTap: () async {
                  try {
                    await FirebaseAuth.instance.sendPasswordResetEmail(
                      email: p.email,
                    );
                    if (ctx.mounted) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            'تم إرسال رابط إعادة التعيين إلى ${p.email}',
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          backgroundColor: const Color(0xFF34C759),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } catch (e) {
                    if (ctx.mounted) {
                      _sheetMessengerKey.currentState?.showSnackBar(
                        SnackBar(
                          content: Text(
                            'خطأ: $e',
                            style: TextStyle(fontSize: 15.sp),
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFF5BA8FF).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: const Color(0xFF5BA8FF).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.email_outlined,
                        color: const Color(0xFF5BA8FF),
                        size: 18.sp,
                      ),
                      SizedBox(width: 2.w),
                      Text(
                        'إرسال رابط إعادة تعيين للإيميل',
                        style: TextStyle(
                          color: const Color(0xFF5BA8FF),
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 1.5.h),
              // Divider with OR
              Row(
                children: [
                  const Expanded(child: Divider(color: Colors.white12)),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 3.w),
                    child: Text(
                      'أو',
                      style: TextStyle(color: Colors.white30, fontSize: 14.sp),
                    ),
                  ),
                  const Expanded(child: Divider(color: Colors.white12)),
                ],
              ),
              SizedBox(height: 1.5.h),
              // Option 2: Set manual password
              TextField(
                controller: _resetPwCtrl,
                style: TextStyle(color: Colors.white, fontSize: 14.sp),
                decoration: InputDecoration(
                  hintText: 'اكتب كلمة مرور جديدة (تصير كلمة المرور الفعلية)',
                  hintStyle: TextStyle(color: Colors.white30, fontSize: 13.sp),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.2.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.w),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.w),
                    borderSide: const BorderSide(color: Colors.white12),
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              GestureDetector(
                onTap: _savingPw
                    ? null
                    : () async {
                        final newPw = _resetPwCtrl.text.trim();
                        if (newPw.length < 6) {
                          _sheetMessengerKey.currentState?.showSnackBar(
                            SnackBar(
                              content: Text(
                                'كلمة المرور يجب أن تكون 6 أحرف على الأقل',
                                style: TextStyle(fontSize: 15.sp),
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }
                        setSt(() => _savingPw = true);
                        try {
                          // Call Cloud Function — only Admin SDK can change
                          // another user's Firebase Auth password.
                          // The function also saves authEmail to Firestore.
                          final result =
                              await FirebaseFunctions.instanceFor(
                                region: 'us-central1',
                              ).httpsCallable('updatePlayerPassword').call({
                                'targetUid': p.uid,
                                'newPassword': newPw,
                                // Admin deliberately chose this exact password — it
                                // should just work at login, no forced follow-up
                                // change that would silently overwrite it.
                                'temporary': false,
                              });

                          // authEmail returned from function = the real login email
                          final returnedAuthEmail =
                              (result.data
                                      as Map<String, dynamic>?)?['authEmail']
                                  as String?;

                          if (ctx.mounted) {
                            final displayEmail = returnedAuthEmail ?? p.email;
                            _sheetMessengerKey.currentState?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'تم تغيير كلمة المرور ✅\nالإيميل للدخول: $displayEmail',
                                  style: TextStyle(
                                    fontSize: 15.sp,
                                    height: 1.5,
                                  ),
                                ),
                                duration: const Duration(seconds: 6),
                                backgroundColor: const Color(0xFF34C759),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                          // Trigger list refresh so password card shows updated authEmail
                          widget.onRefresh();
                        } catch (e) {
                          if (ctx.mounted) {
                            _sheetMessengerKey.currentState?.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'فشل تغيير كلمة المرور: $e',
                                  style: TextStyle(fontSize: 15.sp),
                                ),
                                backgroundColor: const Color(0xFFFF3B30),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        } finally {
                          setSt(() => _savingPw = false);
                        }
                      },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: 1.3.h),
                  decoration: BoxDecoration(
                    color: const Color(0xFF34C759).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(2.w),
                    border: Border.all(
                      color: const Color(0xFF34C759).withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_savingPw)
                        SizedBox(
                          width: 18.sp,
                          height: 18.sp,
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF34C759),
                          ),
                        )
                      else
                        Icon(
                          Icons.save_rounded,
                          color: const Color(0xFF34C759),
                          size: 18.sp,
                        ),
                      SizedBox(width: 2.w),
                      Text(
                        _savingPw ? 'جار الحفظ...' : 'حفظ وعرض في البطاقة',
                        style: TextStyle(
                          color: const Color(0xFF34C759),
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _actionBtn({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(3.w),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 18.sp),
            SizedBox(height: 0.6.h),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Admin Payment History Section ───────────────────────────────────────────

final _adminPlayerPaymentsProvider = StreamProvider.autoDispose
    .family<List<PaymentRecord>, String>((ref, uid) {
      final repo = ref.watch(adminRepositoryProvider);
      return repo.getPlayerPaymentsStream(uid);
    });

/// Live stream of a single player's Firestore document — keeps the detail
/// sheet in sync after any write (payment add / delete / subscription update).
final _adminPlayerDocProvider = StreamProvider.autoDispose
    .family<UserModel?, String>((ref, uid) {
      return FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots()
          .map((snap) {
            if (!snap.exists) return null;
            final data = snap.data()!;
            data['uid'] = snap.id;
            return UserModel.fromMap(data);
          });
    });

class _AdminPaymentHistorySection extends ConsumerWidget {
  final UserModel player;
  final AdminRepository adminRepo;

  const _AdminPaymentHistorySection({
    required this.player,
    required this.adminRepo,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(_adminPlayerPaymentsProvider(player.uid));
    // Live player document so the summary totals below stay in sync with the
    // header and with edits/deletions from any role (not the stale snapshot
    // that was passed in when the sheet first opened).
    final livePlayer =
        ref.watch(_adminPlayerDocProvider(player.uid)).asData?.value ?? player;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: Colors.white.withValues(alpha: 0.08)),
        SizedBox(height: 1.h),
        Row(
          children: [
            const Icon(
              Icons.receipt_long_rounded,
              color: Color(0xFFFF9500),
              size: 20,
            ),
            SizedBox(width: 2.w),
            Text(
              'سجل المدفوعات',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        SizedBox(height: 1.5.h),
        paymentsAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: Color(0xFFFF9500)),
          ),
          error: (e, _) => Text(
            'Error: $e',
            style: TextStyle(color: Colors.red, fontSize: 10.sp),
          ),
          data: (payments) {
            if (payments.isEmpty) {
              return Text(
                'لا يوجد سجل مدفوعات',
                style: TextStyle(color: Colors.white38, fontSize: 11.sp),
              );
            }

            // Summary totals come from the player's STORED fields (kept
            // current by every add/delete/edit), so they match the header and
            // update on any change — even ones that don't add or remove an
            // individual payment record. The list below still shows the raw
            // records for the audit trail.
            final totalPaid = livePlayer.amountPaid ?? 0.0;
            final totalAmount = (livePlayer.totalAmount ?? 0.0) > 0
                ? livePlayer.totalAmount!
                : totalPaid;
            final remaining =
                (livePlayer.amountRemaining ?? (totalAmount - totalPaid)).clamp(
                  0.0,
                  double.infinity,
                );

            return Column(
              children: [
                // ── Summary banner ──────────────────────────────────────
                Container(
                  margin: EdgeInsets.only(bottom: 2.h),
                  padding: EdgeInsets.symmetric(
                    horizontal: 4.w,
                    vertical: 1.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(3.w),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _summaryChip(
                          'الإجمالي',
                          totalAmount,
                          Colors.white70,
                        ),
                      ),
                      _vDivider(),
                      Expanded(
                        child: _summaryChip(
                          'المدفوع',
                          totalPaid,
                          const Color(0xFF34C759),
                        ),
                      ),
                      _vDivider(),
                      Expanded(
                        child: _summaryChip(
                          'المتبقي',
                          remaining,
                          remaining > 0
                              ? const Color(0xFFFF9500)
                              : const Color(0xFF34C759),
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Records ─────────────────────────────────────────────
                ...payments.map((p) {
                  return Container(
                    margin: EdgeInsets.only(bottom: 1.5.h),
                    padding: EdgeInsets.symmetric(
                      horizontal: 4.w,
                      vertical: 2.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(3.w),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.credit_card_rounded,
                          color: Color(0xFFFF9500),
                          size: 22,
                        ),
                        SizedBox(width: 3.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.planName,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.sp,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: 0.3.h),
                              Text(
                                '${DateFormat('MMM dd, yyyy').format(p.date)}  •  ${p.paymentMethod}',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12.sp,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '+${p.amount.toStringAsFixed(0)} JD',
                          style: TextStyle(
                            color: const Color(0xFF34C759),
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(width: 2.w),
                        GestureDetector(
                          onTap: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                backgroundColor: const Color(0xFF1C1C1E),
                                title: Text(
                                  'حذف السجل',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.sp,
                                  ),
                                ),
                                content: Text(
                                  'هل تريد حذف هذا السجل؟',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12.sp,
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(
                                      L.t('Cancel', 'إلغاء'),
                                      style: TextStyle(color: Colors.white54),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text(
                                      'حذف',
                                      style: TextStyle(
                                        color: Color(0xFFFF3B30),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed ?? false) {
                              await adminRepo.deletePaymentRecord(
                                player.uid,
                                p.id,
                              );
                            }
                          },
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: Colors.red.shade400,
                            size: 22.sp,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _summaryChip(String label, double value, Color valueColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(color: Colors.white54, fontSize: 12.sp),
        ),
        SizedBox(height: 0.4.h),
        Text(
          '${value.toStringAsFixed(0)} JD',
          style: TextStyle(
            color: valueColor,
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _vDivider() => Container(
    width: 1,
    height: 4.h,
    color: Colors.white.withValues(alpha: 0.12),
  );
}

// ─── Update Subscription Sheet ────────────────────────────────────────────────

class _UpdateSubscriptionSheet extends ConsumerStatefulWidget {
  final UserModel player;
  final AdminRepository adminRepo;
  final VoidCallback onUpdated;
  final String gymId;
  final String adminUid;

  const _UpdateSubscriptionSheet({
    required this.player,
    required this.adminRepo,
    required this.onUpdated,
    required this.gymId,
    required this.adminUid,
  });

  @override
  ConsumerState<_UpdateSubscriptionSheet> createState() =>
      _UpdateSubscriptionSheetState();
}

class _UpdateSubscriptionSheetState
    extends ConsumerState<_UpdateSubscriptionSheet> {
  late DateTime _startDate;
  DateTime? _endDate;

  // Plan state — chips loaded from Firestore
  Map<String, dynamic>? _selectedPlan;
  bool _useCustomPlan = false;
  String _initialPlanName = ''; // stored plan name from player
  bool _autoSelectDone = false; // so we only auto-select once

  String _paymentMethod = 'cash';
  final _totalCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _customPlanCtrl = TextEditingController();
  bool _saving = false;
  String _errorText = ''; // inline error — shown inside the sheet

  static const _methodOptions = [
    'cash',
    'visa',
    'bank_transfer',
    'cliq',
    'wallet',
  ];

  @override
  void initState() {
    super.initState();
    final p = widget.player;
    // Edit mode: pre-fill CURRENT start/end dates (not next period)
    _startDate = p.subscriptionStart ?? DateTime.now();
    _endDate = p.subscriptionEnd;
    _initialPlanName = p.subscriptionPlan ?? '';
    final storedMethod = p.paymentMethod ?? '';
    _paymentMethod = _methodOptions.contains(storedMethod)
        ? storedMethod
        : 'cash';
    // Only show non-zero values; leave blank so user can type fresh if 0
    if ((p.totalAmount ?? 0) > 0) {
      _totalCtrl.text = p.totalAmount!.toStringAsFixed(0);
    }
    if ((p.amountPaid ?? 0) > 0) {
      _paidCtrl.text = p.amountPaid!.toStringAsFixed(0);
    }
  }

  @override
  void dispose() {
    _totalCtrl.dispose();
    _paidCtrl.dispose();
    _customPlanCtrl.dispose();
    super.dispose();
  }

  double get _remaining =>
      ((double.tryParse(_totalCtrl.text) ?? 0) -
              (double.tryParse(_paidCtrl.text) ?? 0))
          .clamp(0.0, double.infinity);

  void _recalcEndDate() {
    if (_selectedPlan != null && !_useCustomPlan) {
      final days = _selectedPlan!['durationDays'] as int? ?? 30;
      setState(() => _endDate = _startDate.add(Duration(days: days)));
    }
  }

  Future<void> _save() async {
    // Resolve plan name:
    // 1. Custom chip → text field value
    // 2. Chip selected → chip's name
    // 3. Neither → fall back to whatever was stored on the player (_initialPlanName)
    // 4. Still empty → default to "مخصص" so save is never blocked by plan
    final planName = _useCustomPlan
        ? (_customPlanCtrl.text.trim().isNotEmpty
              ? _customPlanCtrl.text.trim()
              : _initialPlanName)
        : (_selectedPlan?['name'] as String? ??
              (_initialPlanName.isNotEmpty ? _initialPlanName : 'مخصص'));

    final effectiveEnd =
        _endDate ??
        DateTime(
          DateTime.now().year,
          DateTime.now().month + 1,
          DateTime.now().day,
        );
    final total = double.tryParse(_totalCtrl.text) ?? 0;
    final paid = double.tryParse(_paidCtrl.text) ?? 0;
    if (total < 0 || paid < 0) {
      setState(() => _errorText = 'المبلغ لا يمكن أن يكون سالباً');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = '';
    });

    // ── Commission payment ────────────────────────────────────────────────
    final months = (effectiveEnd.difference(_startDate).inDays / 30)
        .round()
        .clamp(1, 120);
    final monthlyPrice = months > 0 ? total / months : total;
    final playerNameForCommission =
        '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
            .trim();
    if (!mounted) return;
    final commissionPaid = await showCommissionPaymentDialog(
      context: context,
      monthlyPrice: monthlyPrice,
      months: months,
      gymId: widget.gymId,
      playerName: playerNameForCommission,
      operationType: 'edit_subscription',
    );
    if (!commissionPaid) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    // ─────────────────────────────────────────────────────────────────────

    try {
      final playerName =
          '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
              .trim();
      await widget.adminRepo.updatePlayerSubscription(
        playerUid: widget.player.uid,
        plan: planName,
        startDate: _startDate,
        endDate: effectiveEnd,
        totalAmount: total,
        amountPaid: paid,
        paymentMethod: _paymentMethod,
        gymId: widget.gymId,
        playerName: playerName.isEmpty ? widget.player.email : playerName,
        registeredByUid: widget.adminUid,
      );
      widget.onUpdated();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _errorText = '$e'.replaceAll('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ── Plan chip picker ───────────────────────────────────────────────────────
  Widget _buildPlanPicker() {
    final plansAsync = ref.watch(subscriptionPlansProvider(widget.gymId));
    final plans = plansAsync.asData?.value ?? [];

    // Once plans load, auto-select the chip matching the player's existing plan
    if (!_autoSelectDone && plans.isNotEmpty) {
      _autoSelectDone = true;
      if (_initialPlanName.isNotEmpty) {
        Map<String, dynamic>? match;
        for (final p in plans) {
          if ((p['name'] as String?) == _initialPlanName) {
            match = p;
            break;
          }
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (match != null) {
            final days = match['durationDays'] as int? ?? 30;
            final price = (match['price'] as num?)?.toDouble() ?? 0.0;
            setState(() {
              _selectedPlan = match;
              _useCustomPlan = false;
              _endDate = _startDate.add(Duration(days: days));
              if (price > 0 && _totalCtrl.text.isEmpty) {
                _totalCtrl.text = price.toStringAsFixed(0);
              }
            });
          } else {
            // Stored plan name not found in gym's plans → fall to custom
            setState(() {
              _useCustomPlan = true;
              _customPlanCtrl.text = _initialPlanName;
            });
          }
        });
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Plan chips
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            ...plans.map((plan) {
              final isSelected =
                  !_useCustomPlan &&
                  _selectedPlan != null &&
                  _selectedPlan!['id'] == plan['id'];
              final name = plan['name'] as String? ?? '';
              final days = plan['durationDays'] as int? ?? 30;
              final price = (plan['price'] as num?)?.toDouble() ?? 0.0;
              return GestureDetector(
                onTap: () => setState(() {
                  _selectedPlan = plan;
                  _useCustomPlan = false;
                  _totalCtrl.text = price.toStringAsFixed(0);
                  _endDate = _startDate.add(Duration(days: days));
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFFF3B30)
                        : Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFFF3B30)
                          : Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$days يوم · ${price.toStringAsFixed(0)} JD',
                        style: TextStyle(
                          color: isSelected ? Colors.white70 : Colors.white38,
                          fontSize: 9.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            // Custom chip
            GestureDetector(
              onTap: () => setState(() {
                _useCustomPlan = true;
                _selectedPlan = null;
                if (_customPlanCtrl.text.isEmpty) {
                  _customPlanCtrl.text = _initialPlanName;
                }
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: _useCustomPlan
                      ? Colors.white.withValues(alpha: 0.15)
                      : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _useCustomPlan
                        ? Colors.white54
                        : Colors.white.withValues(alpha: 0.1),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.edit_rounded,
                      color: _useCustomPlan ? Colors.white : Colors.white38,
                      size: 12.sp,
                    ),
                    SizedBox(width: 1.w),
                    Text(
                      'مخصص',
                      style: TextStyle(
                        color: _useCustomPlan ? Colors.white : Colors.white38,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        if (plansAsync.isLoading) ...[
          SizedBox(height: 1.h),
          const Center(
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                color: Color(0xFFFF3B30),
                strokeWidth: 2,
              ),
            ),
          ),
        ],

        // Custom plan name text field
        if (_useCustomPlan) ...[
          SizedBox(height: 1.5.h),
          TextField(
            controller: _customPlanCtrl,
            style: TextStyle(color: Colors.white, fontSize: 14.sp),
            decoration: _inputDeco(label: 'اسم الخطة'),
          ),
        ],

        // Auto-fill summary row
        if (_selectedPlan != null && !_useCustomPlan) ...[
          SizedBox(height: 1.5.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
            decoration: BoxDecoration(
              color: const Color(0xFF5BA8FF).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: const Color(0xFF5BA8FF).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  color: const Color(0xFF5BA8FF),
                  size: 14.sp,
                ),
                SizedBox(width: 2.w),
                Text(
                  '✓ تعبئة تلقائية · ${((_selectedPlan!['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} JD · ${_selectedPlan!['durationDays'] ?? 0} يوم',
                  style: TextStyle(
                    color: const Color(0xFF5BA8FF),
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],

        // Auto-calculated end date pill
        if (_selectedPlan != null && !_useCustomPlan && _endDate != null) ...[
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
            decoration: BoxDecoration(
              color: const Color(0xFF34C759).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: const Color(0xFF34C759).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.event_available_rounded,
                  color: const Color(0xFF34C759),
                  size: 18.sp,
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تاريخ انتهاء الاشتراك',
                        style: TextStyle(fontSize: 9.sp, color: Colors.white38),
                      ),
                      Text(
                        DateFormat('dd MMM yyyy').format(_endDate!),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF34C759),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 2.w,
                    vertical: 0.4.h,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF34C759).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(1.5.w),
                  ),
                  child: Text(
                    'تلقائي',
                    style: TextStyle(
                      color: const Color(0xFF34C759),
                      fontSize: 9.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveEnd =
        _endDate ??
        DateTime(
          DateTime.now().year,
          DateTime.now().month + 1,
          DateTime.now().day,
        );

    // showModalBottomSheet's own route already shifts this whole sheet up by
    // the keyboard height (MediaQuery.viewInsets.bottom) automatically — that
    // happens once, outside this widget. Also subtracting/adding it here
    // double-compensates and was starving the content area to nothing when
    // the keyboard was open. Plain fixed sizing/padding is correct.
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 12.w,
                height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            Text(
              L.t('Edit Subscription', 'تعديل الاشتراك'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 18.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              '${widget.player.firstName ?? ''} ${widget.player.lastName ?? ''}'
                  .trim(),
              style: TextStyle(color: Colors.white54, fontSize: 13.sp),
            ),
            SizedBox(height: 3.h),

            // Plan chips (from Firestore, pre-selects existing plan)
            _label(L.t('Plan', 'الخطة')),
            SizedBox(height: 1.h),
            _buildPlanPicker(),

            SizedBox(height: 2.h),

            // Dates — end date is manual only when using custom plan / no auto date
            Row(
              children: [
                Expanded(
                  child: _datePicker(L.t('Start', 'البداية'), _startDate, (d) {
                    setState(() {
                      _startDate = d;
                      _recalcEndDate();
                    });
                  }),
                ),
                if (_useCustomPlan || _selectedPlan == null) ...[
                  SizedBox(width: 3.w),
                  Expanded(
                    child: _datePicker(L.t('End', 'النهاية'), effectiveEnd, (
                      d,
                    ) {
                      setState(() => _endDate = d);
                    }),
                  ),
                ],
              ],
            ),

            SizedBox(height: 2.h),

            // Payment method
            _label(L.t('Payment Method', 'طريقة الدفع')),
            SizedBox(height: 1.h),
            DropdownButtonFormField<String>(
              initialValue: _paymentMethod,
              dropdownColor: const Color(0xFF2C2C2E),
              style: TextStyle(color: Colors.white, fontSize: 14.sp),
              decoration: _inputDeco(),
              items: _methodOptions
                  .map(
                    (v) => DropdownMenuItem(
                      value: v,
                      child: Text(
                        {
                              'cash': L.t('Cash', 'كاش'),
                              'visa': L.t('Visa', 'فيزا'),
                              'bank_transfer': L.t(
                                'Bank Transfer',
                                'حوالة بنكية',
                              ),
                              'cliq': 'CliQ',
                              'wallet': L.t('Wallet', 'محفظة'),
                            }[v] ??
                            v,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) =>
                  setState(() => _paymentMethod = v ?? _paymentMethod),
            ),

            SizedBox(height: 2.h),

            // Amounts
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _totalCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: Colors.white, fontSize: 14.sp),
                    decoration: _inputDeco(
                      label: L.t('Total Amount (JD)', 'المبلغ الكلي (دينار)'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: TextField(
                    controller: _paidCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(color: Colors.white, fontSize: 14.sp),
                    decoration: _inputDeco(
                      label: L.t('Amount Paid (JD)', 'المبلغ المدفوع (دينار)'),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),

            SizedBox(height: 1.5.h),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    L.t('Remaining', 'المتبقي'),
                    style: TextStyle(color: Colors.white54, fontSize: 13.sp),
                  ),
                  Text(
                    '${_remaining.toStringAsFixed(0)} JD',
                    style: TextStyle(
                      color: _remaining > 0
                          ? const Color(0xFFFF9500)
                          : const Color(0xFF34C759),
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),

            SizedBox(height: 2.h),

            // ── Inline error box (shown inside the sheet, not behind it) ──
            if (_errorText.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
                margin: EdgeInsets.only(bottom: 1.5.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF3B30).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(3.w),
                  border: Border.all(
                    color: const Color(0xFFFF3B30).withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Color(0xFFFF3B30),
                      size: 18,
                    ),
                    SizedBox(width: 2.w),
                    Expanded(
                      child: Text(
                        _errorText,
                        style: TextStyle(
                          color: const Color(0xFFFF3B30),
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            SizedBox(height: 2.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF3B30),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(3.w),
                  ),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Colors.white)
                    : Text(
                        L.t('Save Changes', 'حفظ التغييرات'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: TextStyle(
      color: Colors.white54,
      fontSize: 10.sp,
      fontWeight: FontWeight.w600,
    ),
  );

  InputDecoration _inputDeco({String? label}) => InputDecoration(
    labelText: label,
    labelStyle: TextStyle(color: Colors.white54, fontSize: 12.sp),
    filled: true,
    fillColor: Colors.white.withValues(alpha: 0.07),
    contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(2.5.w),
      borderSide: BorderSide.none,
    ),
  );

  Widget _datePicker(
    String label,
    DateTime date,
    void Function(DateTime) onPick,
  ) {
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(2020),
          lastDate: DateTime(2030),
          builder: (ctx, child) => Theme(data: ThemeData.dark(), child: child!),
        );
        if (picked != null) onPick(picked);
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: Colors.white54, fontSize: 11.sp),
            ),
            SizedBox(height: 0.4.h),
            Text(
              DateFormat('MMM d, yyyy').format(date),
              style: TextStyle(
                color: const Color(0xFF5BA8FF),
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Add Player Sheet (full form — same fields as coach) ──────────────────────

class _AddPlayerSheet extends ConsumerStatefulWidget {
  final String gymId;
  final VoidCallback onAdded;

  const _AddPlayerSheet({required this.gymId, required this.onAdded});

  @override
  ConsumerState<_AddPlayerSheet> createState() => _AddPlayerSheetState();
}

class _AddPlayerSheetState extends ConsumerState<_AddPlayerSheet> {
  // ── Controllers ──────────────────────────────────────────────────────────────
  final _firstCtrl = TextEditingController();
  final _lastCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _weightCtrl = TextEditingController();
  final _heightCtrl = TextEditingController();
  final _bodyFatCtrl = TextEditingController();
  final _muscleMassCtrl = TextEditingController();
  final _planCtrl = TextEditingController(text: 'Standard');
  final _durationCtrl = TextEditingController(text: '1');
  final _totalCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController();

  // ── State ─────────────────────────────────────────────────────────────────────
  DateTime? _birthDate;
  DateTime _startDate = DateTime.now();
  String _goal = 'build_muscle';
  String _gender = 'male';
  String _fitnessLevel = 'beginner';
  String _trainingMode = 'gym_only';
  String _paymentMethod = 'cash';
  bool _saving = false;
  bool _obscurePassword = true;
  // Coach picker — null means "no coach assigned"
  UserModel? _selectedCoach;

  // ── Phone OTP state ───────────────────────────────────────────────────────────
  final _otpCtrl = TextEditingController();
  String? _verificationId;
  int? _resendToken;
  bool _phoneChecking = false;
  bool _otpSent = false;
  bool _otpVerifying = false;
  bool _phoneVerified = false;
  String? _phoneError;
  Timer? _resendTimer;
  int _resendSeconds = 0;

  // ── Subscription plan picker ──────────────────────────────────────────────────
  Map<String, dynamic>? _selectedPlan; // null = custom
  bool _useCustomPlan = false;
  DateTime? _endDate; // auto-set when plan selected; manual when custom

  @override
  void initState() {
    super.initState();
    _passwordCtrl.text = _generatePassword();
  }

  String _generatePassword() {
    const upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    const lower = 'abcdefghjkmnpqrstuvwxyz';
    const digits = '23456789';
    const special = '@#!%&*';
    final rng = Random.secure();
    final chars = [
      upper[rng.nextInt(upper.length)],
      upper[rng.nextInt(upper.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      lower[rng.nextInt(lower.length)],
      digits[rng.nextInt(digits.length)],
      digits[rng.nextInt(digits.length)],
      special[rng.nextInt(special.length)],
    ]..shuffle(rng);
    return chars.join();
  }

  @override
  void dispose() {
    _firstCtrl.dispose();
    _lastCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _bodyFatCtrl.dispose();
    _muscleMassCtrl.dispose();
    _planCtrl.dispose();
    _durationCtrl.dispose();
    _totalCtrl.dispose();
    _discountCtrl.dispose();
    _paidCtrl.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  // ── Phone OTP helpers ─────────────────────────────────────────────────────────

  String _normalizePhone(String input) {
    var v = input.trim().replaceAll(RegExp(r'[\s()-]'), '');
    if (v.startsWith('00')) v = '+${v.substring(2)}';
    if (v.startsWith('+')) return v;
    if (v.startsWith('962')) return '+$v';
    if (v.startsWith('0')) return '+962${v.substring(1)}';
    return '+962$v';
  }

  void _startOtpCountdown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {
        _resendSeconds--;
        if (_resendSeconds <= 0) t.cancel();
      });
    });
  }

  Future<void> _sendPhoneOtp({bool isResend = false}) async {
    final raw = _phoneCtrl.text.trim();
    if (raw.isEmpty) {
      setState(() => _phoneError = 'أدخل رقم الهاتف أولاً');
      return;
    }
    setState(() {
      _phoneChecking = true;
      _phoneVerified = false;
      _phoneError = null;
    });

    try {
      final normalized = _normalizePhone(raw);
      _phoneCtrl.text = normalized;

      if (kDebugMode) {
        await FirebaseAuth.instance.setSettings(
          appVerificationDisabledForTesting: true,
        );
      }

      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: normalized,
        forceResendingToken: isResend ? _resendToken : null,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (credential) async {
          await _verifyPhoneCredential(credential);
        },
        verificationFailed: (e) {
          if (!mounted) return;
          setState(() {
            _phoneChecking = false;
            _phoneError = e.message ?? 'فشل إرسال الرمز';
          });
        },
        codeSent: (verificationId, resendToken) {
          if (!mounted) return;
          setState(() {
            _verificationId = verificationId;
            _resendToken = resendToken;
            _otpSent = true;
            _phoneChecking = false;
            _phoneError = null;
          });
          _startOtpCountdown();
        },
        codeAutoRetrievalTimeout: (verificationId) {
          _verificationId = verificationId;
        },
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phoneChecking = false;
        _phoneError = '$e';
      });
    }
  }

  Future<void> _verifyOtpCode() async {
    final vid = _verificationId;
    final code = _otpCtrl.text.trim();
    if (vid == null || code.length < 4) {
      setState(() => _phoneError = 'أدخل رمز التحقق');
      return;
    }
    await _verifyPhoneCredential(
      PhoneAuthProvider.credential(verificationId: vid, smsCode: code),
    );
  }

  Future<void> _verifyPhoneCredential(PhoneAuthCredential credential) async {
    setState(() {
      _otpVerifying = true;
      _phoneError = null;
    });
    FirebaseApp? secondaryApp;
    try {
      secondaryApp = await Firebase.initializeApp(
        name: 'PhoneVerifyAdmin_${DateTime.now().microsecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      await secondaryAuth.signInWithCredential(credential);
      await secondaryAuth.signOut();
      if (!mounted) return;
      setState(() {
        _otpVerifying = false;
        _phoneVerified = true;
        _phoneError = null;
      });
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      if (e.code == 'provider-already-linked' ||
          e.code == 'credential-already-in-use') {
        setState(() {
          _otpVerifying = false;
          _phoneVerified = true;
          _phoneError = null;
        });
        return;
      }
      setState(() {
        _otpVerifying = false;
        _phoneError = e.message ?? 'رمز غير صحيح';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _otpVerifying = false;
        _phoneError = '$e';
      });
    } finally {
      secondaryApp?.delete().catchError((_) {});
    }
  }

  Widget _buildPhoneOtpWidget() {
    // Web doesn't support Firebase Phone Auth without reCAPTCHA setup —
    // just show the plain phone field and mark as verified automatically.
    if (kIsWeb) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(
            _phoneCtrl,
            L.t('Phone *', 'الهاتف *'),
            type: TextInputType.phone,
          ),
          SizedBox(height: 0.4.h),
          Text(
            'التحقق عبر OTP غير متاح على الويب',
            style: TextStyle(color: Colors.white38, fontSize: 9.sp),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Phone input row
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                style: TextStyle(color: Colors.white, fontSize: 12.sp),
                onChanged: (_) {
                  if (_phoneVerified)
                    setState(() {
                      _phoneVerified = false;
                      _otpSent = false;
                    });
                },
                decoration: InputDecoration(
                  labelText: L.t('Phone *', 'الهاتف *'),
                  labelStyle: TextStyle(color: Colors.white54, fontSize: 10.sp),
                  filled: true,
                  fillColor: _phoneVerified
                      ? const Color(0xFF34C759).withValues(alpha: 0.12)
                      : Colors.white.withValues(alpha: 0.07),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.5.h,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.5.w),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(2.5.w),
                    borderSide: _phoneVerified
                        ? const BorderSide(color: Color(0xFF34C759), width: 1.5)
                        : BorderSide.none,
                  ),
                  suffixIcon: _phoneVerified
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: Color(0xFF34C759),
                        )
                      : null,
                ),
              ),
            ),
            SizedBox(width: 2.w),
            GestureDetector(
              onTap: _phoneChecking
                  ? null
                  : () => _sendPhoneOtp(isResend: _otpSent),
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
                decoration: BoxDecoration(
                  color: const Color(0xFF007AFF).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(2.5.w),
                  border: Border.all(
                    color: const Color(0xFF007AFF).withValues(alpha: 0.4),
                  ),
                ),
                child: _phoneChecking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Color(0xFF007AFF),
                          strokeWidth: 2,
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.send_rounded,
                            color: const Color(0xFF007AFF),
                            size: 13.sp,
                          ),
                          SizedBox(width: 1.w),
                          Text(
                            _otpSent ? 'إعادة إرسال' : 'إرسال كود',
                            style: TextStyle(
                              color: const Color(0xFF007AFF),
                              fontSize: 9.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),

        // OTP input — shown after code is sent
        if (_otpSent && !_phoneVerified) ...[
          SizedBox(height: 1.h),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _otpCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 6,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18.sp,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 8,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '- - - - - -',
                    hintStyle: TextStyle(
                      color: Colors.white24,
                      fontSize: 16.sp,
                      letterSpacing: 8,
                    ),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.07),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.5.h,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(2.5.w),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: _otpVerifying ? null : _verifyOtpCode,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 3.w,
                    vertical: 1.5.h,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF34C759).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2.5.w),
                    border: Border.all(
                      color: const Color(0xFF34C759).withValues(alpha: 0.4),
                    ),
                  ),
                  child: _otpVerifying
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Color(0xFF34C759),
                            strokeWidth: 2,
                          ),
                        )
                      : Text(
                          'تحقق',
                          style: TextStyle(
                            color: const Color(0xFF34C759),
                            fontSize: 9.sp,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
          if (_resendSeconds > 0)
            Padding(
              padding: EdgeInsets.only(top: 0.5.h),
              child: Text(
                'إعادة الإرسال بعد $_resendSeconds ثانية',
                style: TextStyle(color: Colors.white38, fontSize: 9.sp),
              ),
            ),
        ],

        // Error
        if (_phoneError != null)
          Padding(
            padding: EdgeInsets.only(top: 0.5.h),
            child: Text(
              _phoneError!,
              style: TextStyle(color: const Color(0xFFFF3B30), fontSize: 9.sp),
            ),
          ),

        // Verified badge
        if (_phoneVerified)
          Padding(
            padding: EdgeInsets.only(top: 0.5.h),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  color: Color(0xFF34C759),
                  size: 14,
                ),
                SizedBox(width: 1.w),
                Text(
                  'تم التحقق من الرقم',
                  style: TextStyle(
                    color: const Color(0xFF34C759),
                    fontSize: 9.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  /// Recalculates _endDate from _startDate + selected plan's durationDays.
  void _recalcEndDate() {
    if (_selectedPlan != null && !_useCustomPlan) {
      final days = _selectedPlan!['durationDays'] as int? ?? 30;
      setState(() {
        _endDate = _startDate.add(Duration(days: days));
      });
    }
  }

  // ── Plan picker widget ────────────────────────────────────────────────────────
  Widget _buildPlanPicker() {
    final plansAsync = ref.watch(subscriptionPlansProvider(widget.gymId));
    final plans = plansAsync.asData?.value ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Plan chips row ────────────────────────────────────────────────
        Wrap(
          spacing: 2.w,
          runSpacing: 1.h,
          children: [
            ...plans.map((plan) {
              final isSelected =
                  !_useCustomPlan &&
                  _selectedPlan != null &&
                  _selectedPlan!['id'] == plan['id'];
              final name = plan['name'] as String? ?? '';
              final days = plan['durationDays'] as int? ?? 30;
              final price = (plan['price'] as num?)?.toDouble() ?? 0.0;
              return GestureDetector(
                onTap: () {
                  setState(() {
                    _selectedPlan = plan;
                    _useCustomPlan = false;
                    _planCtrl.text = name;
                    _durationCtrl.text = (days / 30)
                        .round()
                        .clamp(1, 999)
                        .toString();
                    _totalCtrl.text = price.toStringAsFixed(0);
                    _endDate = _startDate.add(Duration(days: days));
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFFFF3B30)
                        : Colors.white.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFFF3B30)
                          : Colors.white.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$days يوم · ${price.toStringAsFixed(0)} JD',
                        style: TextStyle(
                          color: isSelected ? Colors.white70 : Colors.white38,
                          fontSize: 9.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            // Custom option
            GestureDetector(
              onTap: () {
                setState(() {
                  _useCustomPlan = true;
                  _selectedPlan = null;
                  _planCtrl.text = '';
                  _durationCtrl.text = '1';
                  _totalCtrl.text = '';
                  _endDate = null;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
                decoration: BoxDecoration(
                  color: _useCustomPlan
                      ? Colors.white.withValues(alpha: 0.15)
                      : Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: _useCustomPlan
                        ? Colors.white54
                        : Colors.white.withValues(alpha: 0.1),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.edit_rounded,
                      color: _useCustomPlan ? Colors.white : Colors.white38,
                      size: 12.sp,
                    ),
                    SizedBox(width: 1.w),
                    Text(
                      'مخصص',
                      style: TextStyle(
                        color: _useCustomPlan ? Colors.white : Colors.white38,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),

        if (plansAsync.isLoading) ...[
          SizedBox(height: 1.h),
          const Center(
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                color: Color(0xFFFF3B30),
                strokeWidth: 2,
              ),
            ),
          ),
        ],

        // ── Custom plan name field ────────────────────────────────────────
        if (_useCustomPlan) ...[
          SizedBox(height: 1.5.h),
          _field(_planCtrl, 'اسم الخطة'),
        ],

        // ── End date display ──────────────────────────────────────────────
        SizedBox(height: 1.5.h),
        if (_selectedPlan != null && !_useCustomPlan && _endDate != null) ...[
          // Auto-calculated end date — read-only pill
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
            decoration: BoxDecoration(
              color: const Color(0xFF34C759).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: const Color(0xFF34C759).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.event_available_rounded,
                  color: const Color(0xFF34C759),
                  size: 18.sp,
                ),
                SizedBox(width: 3.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تاريخ انتهاء الاشتراك',
                      style: TextStyle(fontSize: 9.sp, color: Colors.white38),
                    ),
                    Text(
                      DateFormat('dd MMM yyyy').format(_endDate!),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF34C759),
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  'تلقائي',
                  style: TextStyle(fontSize: 9.sp, color: Colors.white30),
                ),
              ],
            ),
          ),
        ] else if (_useCustomPlan) ...[
          // Manual end date picker
          GestureDetector(
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate:
                    _endDate ?? _startDate.add(const Duration(days: 30)),
                firstDate: _startDate,
                lastDate: DateTime(2100),
                builder: (ctx, child) => Theme(
                  data: ThemeData.dark().copyWith(
                    colorScheme: const ColorScheme.dark(
                      primary: Color(0xFFFF3B30),
                      surface: Color(0xFF1C1C1E),
                    ),
                  ),
                  child: child!,
                ),
              );
              if (picked != null) setState(() => _endDate = picked);
            },
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
              decoration: BoxDecoration(
                color: _endDate != null
                    ? const Color(0xFFFF3B30).withValues(alpha: 0.08)
                    : Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(2.5.w),
                border: Border.all(
                  color: _endDate != null
                      ? const Color(0xFFFF3B30).withValues(alpha: 0.4)
                      : Colors.white.withValues(alpha: 0.1),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_month_rounded,
                    color: _endDate != null
                        ? const Color(0xFFFF3B30)
                        : Colors.white38,
                    size: 18.sp,
                  ),
                  SizedBox(width: 3.w),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تاريخ انتهاء الاشتراك *',
                        style: TextStyle(fontSize: 9.sp, color: Colors.white38),
                      ),
                      Text(
                        _endDate != null
                            ? DateFormat('dd MMM yyyy').format(_endDate!)
                            : 'اختر تاريخ الانتهاء',
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w700,
                          color: _endDate != null
                              ? const Color(0xFFFF3B30)
                              : Colors.white54,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: Colors.white24,
                    size: 10.sp,
                  ),
                ],
              ),
            ),
          ),
        ],

        // ── Plan summary card ─────────────────────────────────────────────
        if (_selectedPlan != null && !_useCustomPlan) ...[
          SizedBox(height: 1.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
            decoration: BoxDecoration(
              color: const Color(0xFFFF3B30).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(2.5.w),
              border: Border.all(
                color: const Color(0xFFFF3B30).withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.card_membership_rounded,
                  color: const Color(0xFFFF3B30),
                  size: 24.sp,
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    '${_selectedPlan!['name']} · '
                    '${_selectedPlan!['durationDays']} يوم · '
                    '${(_selectedPlan!['price'] as num?)?.toStringAsFixed(0) ?? '0'} JD',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Text(
                  'تعبئة تلقائية',
                  style: TextStyle(
                    color: const Color(0xFF34C759),
                    fontSize: 13.sp,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _save() async {
    final first = _firstCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final phone = _phoneCtrl.text.trim();
    final weight = double.tryParse(_weightCtrl.text.trim());
    final height = double.tryParse(_heightCtrl.text.trim());
    final bodyFat = double.tryParse(_bodyFatCtrl.text.trim());
    final muscleMass = double.tryParse(_muscleMassCtrl.text.trim());
    final duration = int.tryParse(_durationCtrl.text.trim());
    final totalAmount = double.tryParse(_totalCtrl.text.trim()) ?? 0.0;
    final discount = double.tryParse(_discountCtrl.text.trim()) ?? 0.0;
    final paid = double.tryParse(_paidCtrl.text.trim()) ?? 0.0;

    if (_selectedPlan == null && !_useCustomPlan) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اختر خطة اشتراك أو اختر "مخصص"'),
          backgroundColor: const Color(0xFFFF3B30),
        ),
      );
      return;
    }

    if (_useCustomPlan && _endDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اختر تاريخ انتهاء الاشتراك'),
          backgroundColor: const Color(0xFFFF3B30),
        ),
      );
      return;
    }

    if (first.isEmpty ||
        email.isEmpty ||
        password.length < 6 ||
        phone.isEmpty ||
        _birthDate == null ||
        weight == null ||
        weight <= 0 ||
        height == null ||
        height <= 0 ||
        bodyFat == null ||
        bodyFat < 0 ||
        muscleMass == null ||
        muscleMass < 0 ||
        duration == null ||
        duration <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L.t(
              'Please fill all required fields (*)',
              'يرجى تعبئة كل الحقول المطلوبة (*)',
            ),
          ),
          backgroundColor: const Color(0xFFFF3B30),
        ),
      );
      return;
    }

    if (!kIsWeb && !_phoneVerified) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('يجب التحقق من رقم الهاتف أولاً'),
          backgroundColor: const Color(0xFFFF3B30),
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final input = AddPlayerInput(
        firstName: first,
        lastName: _lastCtrl.text.trim(),
        email: email,
        password: password,
        phone: phone,
        dateOfBirth: _birthDate!,
        assignedCoachUid: _selectedCoach?.uid,
        assignedCoachName: _selectedCoach != null
            ? '${_selectedCoach!.firstName ?? ''} ${_selectedCoach!.lastName ?? ''}'
                  .trim()
            : '',
        weight: weight,
        height: height,
        bodyFat: bodyFat,
        muscleMass: muscleMass,
        goal: _goal,
        gender: _gender,
        fitnessLevel: _fitnessLevel,
        trainingMode: _trainingMode,
        subscriptionPlan: _planCtrl.text.trim().isEmpty
            ? 'Standard'
            : _planCtrl.text.trim(),
        subscriptionStart: _startDate,
        durationMonths: duration,
        subscriptionEnd: _endDate,
        totalAmount: totalAmount,
        discountAmount: discount,
        amountPaid: paid,
        paymentMethod: _paymentMethod,
        gymCode: widget.gymId,
      );

      // ── Commission payment required before adding player ──────────────
      if (!mounted) return;
      final monthlyPriceCalc = duration > 0
          ? (totalAmount - discount) / duration
          : totalAmount - discount;
      final commissionPaidOk = await showCommissionPaymentDialog(
        context: context,
        monthlyPrice: monthlyPriceCalc,
        months: duration,
        gymId: widget.gymId,
        playerName: '${_firstCtrl.text.trim()} ${_lastCtrl.text.trim()}'.trim(),
        operationType: 'add_player',
      );
      if (!commissionPaidOk) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      // ─────────────────────────────────────────────────────────────────
      await ref.read(coachRepositoryProvider).addPlayer(input);

      widget.onAdded();
      if (mounted) {
        Navigator.pop(context);
        // Show credentials dialog so admin can copy/share
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _CredentialsDialog(
            name: '${_firstCtrl.text.trim()} ${_lastCtrl.text.trim()}'.trim(),
            email: email,
            password: password,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: const Color(0xFFFF3B30),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // showModalBottomSheet's own route already shifts this whole sheet up by
    // the keyboard height automatically — no manual viewInsets compensation
    // needed here (that was double-counting and collapsing the content area
    // to nothing when the keyboard opened).
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.95,
      ),
      decoration: const BoxDecoration(
        color: Color(0xFF1C1C1E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Handle
          Container(
            width: 12.w,
            height: 4,
            margin: EdgeInsets.symmetric(vertical: 1.5.h),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          // Title row
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                  ),
                  icon: const Icon(
                    Icons.arrow_back_ios_new_rounded,
                    color: Colors.white70,
                    size: 18,
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        L.t('Register New Player', 'تسجيل لاعب جديد'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        L.t(
                          'Full registration — creates login account',
                          'تسجيل كامل — ينشئ حساب دخول',
                        ),
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 12.sp,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 1.h),
          // Scrollable body
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: 5.w),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Account ──────────────────────────────────────────────
                  _section(L.t('Account', 'الحساب')),
                  _row([
                    _field(_firstCtrl, L.t('First Name *', 'الاسم الأول *')),
                    _field(_lastCtrl, L.t('Last Name', 'اسم العائلة')),
                  ]),
                  SizedBox(height: 1.5.h),
                  _field(
                    _emailCtrl,
                    L.t('Email *', 'البريد الإلكتروني *'),
                    type: TextInputType.emailAddress,
                  ),
                  SizedBox(height: 1.5.h),
                  // ── Password field — show/hide + regenerate ──────────────
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: _obscurePassword,
                    style: TextStyle(color: Colors.white, fontSize: 15.sp),
                    decoration: InputDecoration(
                      labelText: L.t(
                        'Temporary Password *',
                        'كلمة مرور مؤقتة *',
                      ),
                      labelStyle: TextStyle(
                        color: Colors.white54,
                        fontSize: 13.sp,
                      ),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.07),
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 3.w,
                        vertical: 1.5.h,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(2.5.w),
                        borderSide: BorderSide.none,
                      ),
                      suffixIcon: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded,
                              color: Colors.white38,
                              size: 18,
                            ),
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.refresh_rounded,
                              color: Color(0xFFFF9500),
                              size: 18,
                            ),
                            tooltip: L.t(
                              'Generate new password',
                              'توليد كلمة مرور جديدة',
                            ),
                            onPressed: () => setState(
                              () => _passwordCtrl.text = _generatePassword(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 0.6.h),
                  Text(
                    L.t(
                      'Auto-generated — player must change on first login.',
                      'مولّدة تلقائيًا — على اللاعب تغييرها عند أول دخول.',
                    ),
                    style: TextStyle(color: Colors.white38, fontSize: 12.sp),
                  ),
                  SizedBox(height: 1.5.h),
                  // ── Phone + OTP ───────────────────────────────────────────
                  _buildPhoneOtpWidget(),
                  SizedBox(height: 1.5.h),
                  _datePicker(
                    label: L.t('Date of Birth *', 'تاريخ الميلاد *'),
                    value: _birthDate,
                    firstDate: DateTime(1940),
                    lastDate: DateTime.now(),
                    onPick: (d) => setState(() => _birthDate = d),
                  ),

                  // ── Coach ────────────────────────────────────────────────
                  _section(L.t('Assigned Coach', 'المدرب المعيّن')),
                  _buildCoachPicker(),

                  // ── Body Metrics ─────────────────────────────────────────
                  _section(L.t('Body Metrics', 'قياسات الجسم')),
                  _row([
                    _field(
                      _weightCtrl,
                      L.t('Weight kg *', 'الوزن كغم *'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _heightCtrl,
                      L.t('Height cm *', 'الطول سم *'),
                      type: TextInputType.number,
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _row([
                    _field(
                      _bodyFatCtrl,
                      L.t('Body Fat % *', 'نسبة الدهون % *'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _muscleMassCtrl,
                      L.t('Muscle Mass kg *', 'الكتلة العضلية كغم *'),
                      type: TextInputType.number,
                    ),
                  ]),

                  // ── Goal & Training ───────────────────────────────────────
                  _section(L.t('Goal & Training', 'الهدف والتدريب')),
                  _row([
                    _dropdown(L.t('Goal', 'الهدف'), _goal, {
                      'build_muscle': L.t('Build Muscle', 'بناء عضل'),
                      'lose_fat': L.t('Lose Fat', 'خسارة دهون'),
                      'maintain': L.t('Maintain', 'محافظة'),
                      'get_fit': L.t('Get Fit', 'لياقة'),
                    }, (v) => setState(() => _goal = v)),
                    _dropdown(
                      L.t('Gender', 'الجنس'),
                      _gender,
                      {
                        'male': L.t('Male', 'ذكر'),
                        'female': L.t('Female', 'أنثى'),
                      },
                      (v) => setState(() => _gender = v),
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _row([
                    _dropdown(
                      L.t('Level', 'المستوى'),
                      _fitnessLevel,
                      {
                        'beginner': L.t('Beginner', 'مبتدئ'),
                        'intermediate': L.t('Intermediate', 'متوسط'),
                        'advanced': L.t('Advanced', 'متقدم'),
                      },
                      (v) => setState(() => _fitnessLevel = v),
                    ),
                    _dropdown(
                      L.t('Training', 'التدريب'),
                      _trainingMode,
                      {
                        'gym_only': L.t('Gym Only', 'نادي فقط'),
                        'home_only': L.t('Home Only', 'منزل فقط'),
                        'hybrid': L.t('Hybrid', 'مختلط'),
                      },
                      (v) => setState(() => _trainingMode = v),
                    ),
                  ]),

                  // ── Subscription & Payment ────────────────────────────────
                  _section(L.t('Subscription & Payment', 'الاشتراك والدفع')),
                  _buildPlanPicker(),
                  SizedBox(height: 1.5.h),
                  _datePicker(
                    label: L.t('Start Date', 'تاريخ البداية'),
                    value: _startDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2040),
                    onPick: (d) {
                      setState(() => _startDate = d);
                      _recalcEndDate();
                    },
                  ),
                  SizedBox(height: 1.5.h),
                  _row([
                    // Duration field — shown always for context / fallback
                    _field(
                      _durationCtrl,
                      L.t('Duration (months) *', 'المدة (أشهر) *'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _totalCtrl,
                      L.t('Total Amount', 'المبلغ الكلي'),
                      type: TextInputType.number,
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _row([
                    _field(
                      _discountCtrl,
                      L.t('Discount', 'الخصم'),
                      type: TextInputType.number,
                    ),
                    _field(
                      _paidCtrl,
                      L.t('Paid Now', 'المدفوع الآن'),
                      type: TextInputType.number,
                    ),
                  ]),
                  SizedBox(height: 1.5.h),
                  _dropdown(
                    L.t('Payment Method', 'طريقة الدفع'),
                    _paymentMethod,
                    {
                      'cash': L.t('Cash', 'كاش'),
                      'zain_cash': L.t('Zain Cash', 'زين كاش'),
                      'cliq': 'CliQ',
                      'card': L.t('Card', 'بطاقة'),
                      'bank_transfer': L.t('Bank Transfer', 'حوالة بنكية'),
                    },
                    (v) => setState(() => _paymentMethod = v),
                  ),

                  SizedBox(height: 3.h),
                  SizedBox(
                    width: double.infinity,
                    height: 6.h,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF3B30),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(3.w),
                        ),
                      ),
                      onPressed: (_saving || (!kIsWeb && !_phoneVerified))
                          ? null
                          : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (!kIsWeb && !_phoneVerified)
                                  Padding(
                                    padding: EdgeInsets.only(left: 2.w),
                                    child: Icon(
                                      Icons.lock_rounded,
                                      color: Colors.white54,
                                      size: 14.sp,
                                    ),
                                  ),
                                Text(
                                  (!kIsWeb && !_phoneVerified)
                                      ? L.t(
                                          'Verify phone first',
                                          'تحقق من الهاتف أولاً',
                                        )
                                      : L.t('Register Player', 'تسجيل اللاعب'),
                                  style: TextStyle(
                                    color: (!kIsWeb && !_phoneVerified)
                                        ? Colors.white54
                                        : Colors.white,
                                    fontSize: 16.sp,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                  SizedBox(height: 2.h),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  Widget _buildCoachPicker() {
    final coaches =
        ref.watch(adminCoachesProvider(widget.gymId)).asData?.value ?? [];
    final selectedName = _selectedCoach != null
        ? '${_selectedCoach!.firstName ?? ''} ${_selectedCoach!.lastName ?? ''}'
              .trim()
        : null;

    return GestureDetector(
      onTap: () async {
        final picked = await showDialog<UserModel?>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1C1C1E),
            title: Text(
              L.t('Assign Coach', 'تعيين كوتش'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 18.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(
                shrinkWrap: true,
                children: [
                  // "No coach" option
                  ListTile(
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 2.w,
                      vertical: 0.5.h,
                    ),
                    leading: CircleAvatar(
                      radius: 5.w,
                      backgroundColor: Colors.white12,
                      child: Icon(
                        Icons.person_off_rounded,
                        color: Colors.white54,
                        size: 20.sp,
                      ),
                    ),
                    title: Text(
                      L.t('No coach', 'بدون كوتش'),
                      style: TextStyle(color: Colors.white54, fontSize: 14.sp),
                    ),
                    onTap: () => Navigator.pop(ctx),
                  ),
                  if (coaches.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(4.w),
                      child: Text(
                        L.t('No coaches available', 'لا يوجد كوتشات'),
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 13.sp,
                        ),
                      ),
                    ),
                  ...coaches.map((c) {
                    final name = '${c.firstName ?? ''} ${c.lastName ?? ''}'
                        .trim();
                    return ListTile(
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 2.w,
                        vertical: 0.5.h,
                      ),
                      leading: CircleAvatar(
                        radius: 5.w,
                        backgroundColor: const Color(
                          0xFF5BA8FF,
                        ).withValues(alpha: 0.2),
                        child: Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: TextStyle(
                            color: const Color(0xFF5BA8FF),
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text(
                        name.isEmpty ? c.email : name,
                        style: TextStyle(color: Colors.white, fontSize: 14.sp),
                      ),
                      subtitle: Text(
                        c.email,
                        style: TextStyle(
                          color: Colors.white38,
                          fontSize: 11.sp,
                        ),
                      ),
                      onTap: () => Navigator.pop(ctx, c),
                    );
                  }),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(
                  L.t('Cancel', 'إلغاء'),
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ],
          ),
        );
        // null means user tapped "No coach" or dismissed — treat as no-coach
        if (picked != null || context.mounted) {
          setState(() => _selectedCoach = picked);
        }
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.6.h),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Row(
          children: [
            Icon(
              Icons.person_rounded,
              color: _selectedCoach != null
                  ? const Color(0xFF5BA8FF)
                  : Colors.white38,
              size: 20.sp,
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                selectedName?.isNotEmpty ?? false
                    ? selectedName!
                    : L.t(
                        'No coach assigned (optional)',
                        'لا يوجد مدرب معيّن (اختياري)',
                      ),
                style: TextStyle(
                  fontSize: 14.sp,
                  color: selectedName?.isNotEmpty ?? false
                      ? Colors.white
                      : Colors.white38,
                ),
              ),
            ),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: Colors.white24,
              size: 12.sp,
            ),
          ],
        ),
      ),
    );
  }

  // ── Helper widgets ────────────────────────────────────────────────────────────

  Widget _section(String label) => Padding(
    padding: EdgeInsets.only(top: 2.5.h, bottom: 1.h),
    child: Text(
      label,
      style: TextStyle(
        color: const Color(0xFFFF3B30),
        fontSize: 13.sp,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _row(List<Widget> children) => Row(
    children:
        children
            .expand((w) => [Expanded(child: w), SizedBox(width: 3.w)])
            .toList()
          ..removeLast(),
  );

  Widget _field(
    TextEditingController ctrl,
    String label, {
    TextInputType type = TextInputType.text,
  }) => TextField(
    controller: ctrl,
    keyboardType: type,
    style: TextStyle(color: Colors.white, fontSize: 15.sp),
    decoration: InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: Colors.white54, fontSize: 13.sp),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.07),
      contentPadding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(2.5.w),
        borderSide: BorderSide.none,
      ),
    ),
  );

  Widget _datePicker({
    required String label,
    required DateTime? value,
    required DateTime firstDate,
    required DateTime lastDate,
    required void Function(DateTime) onPick,
  }) {
    final display = value == null
        ? L.t('Tap to select', 'اضغط للاختيار')
        : DateFormat('MMM d, yyyy').format(value);
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: firstDate,
          lastDate: lastDate,
          builder: (ctx, child) => Theme(data: ThemeData.dark(), child: child!),
        );
        if (picked != null) onPick(picked);
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(2.5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: Colors.white54, fontSize: 13.sp),
            ),
            SizedBox(height: 0.4.h),
            Text(
              display,
              style: TextStyle(
                color: value != null ? const Color(0xFF5BA8FF) : Colors.white38,
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dropdown(
    String label,
    String current,
    Map<String, String> options,
    void Function(String) onChanged,
  ) => Container(
    padding: EdgeInsets.symmetric(horizontal: 3.w),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.07),
      borderRadius: BorderRadius.circular(2.5.w),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: current,
        isExpanded: true,
        dropdownColor: const Color(0xFF2C2C2E),
        style: TextStyle(color: Colors.white, fontSize: 15.sp),
        items: options.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key,
                child: Text(
                  e.value,
                  style: TextStyle(color: Colors.white, fontSize: 15.sp),
                ),
              ),
            )
            .toList(),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    ),
  );
}

// ─── Credentials Dialog ───────────────────────────────────────────────────────
// Shown after player is successfully created so the admin can copy & share
// the login credentials before the sheet closes.

class _CredentialsDialog extends StatelessWidget {
  final String name;
  final String email;
  final String password;

  const _CredentialsDialog({
    required this.name,
    required this.email,
    required this.password,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1C1C1E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: Color(0xFF34C759),
            size: 22,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              L.t('Player Registered', 'تم تسجيل اللاعب'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 14.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t(
              'Share these credentials with $name:',
              'شارك بيانات الدخول هذه مع $name:',
            ),
            style: TextStyle(color: Colors.white60, fontSize: 10.sp),
          ),
          const SizedBox(height: 12),
          _credRow(context, L.t('Email', 'البريد الإلكتروني'), email),
          const SizedBox(height: 8),
          _credRow(context, L.t('Password', 'كلمة المرور'), password),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFF9500).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFFFF9500).withValues(alpha: 0.30),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  color: Color(0xFFFF9500),
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    L.t(
                      'Player must change this password on first login.',
                      'على اللاعب تغيير كلمة المرور عند أول دخول.',
                    ),
                    style: TextStyle(
                      color: const Color(0xFFFF9500),
                      fontSize: 9.sp,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            L.t('Done', 'تم'),
            style: TextStyle(
              color: const Color(0xFFFF3B30),
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  Widget _credRow(BuildContext context, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('$label copied'),
                  backgroundColor: const Color(0xFF1C1C1E),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
            child: const Icon(
              Icons.copy_rounded,
              color: Colors.white38,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }
}
