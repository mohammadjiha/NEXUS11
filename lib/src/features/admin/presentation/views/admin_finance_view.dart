import 'dart:convert';
import 'dart:ui' as ui show TextDirection;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import '../../../../core/design/nexus_athletic.dart';

class AdminFinanceView extends ConsumerStatefulWidget {
  const AdminFinanceView({super.key});

  @override
  ConsumerState<AdminFinanceView> createState() => _AdminFinanceViewState();
}

// ─── Payment date filter ──────────────────────────────────────────────────────
enum _PFilter { today, w1, w2, w3, month, custom }

extension _PFilterX on _PFilter {
  String get label {
    switch (this) {
      case _PFilter.today:  return L.t('Today', 'اليوم');
      case _PFilter.w1:     return L.t('Week', 'أسبوع');
      case _PFilter.w2:     return L.t('2 Weeks', 'أسبوعان');
      case _PFilter.w3:     return L.t('3 Weeks', '3 أسابيع');
      case _PFilter.month:  return L.t('Month', 'شهر');
      case _PFilter.custom: return L.t('Custom', 'مخصص');
    }
  }

  /// Returns (from, to) based on now.
  (DateTime, DateTime) range(DateTime now, DateTime? customFrom, DateTime? customTo) {
    final today = DateTime(now.year, now.month, now.day);
    final end   = DateTime(now.year, now.month, now.day, 23, 59, 59);
    switch (this) {
      case _PFilter.today:  return (today, end);
      case _PFilter.w1:     return (today.subtract(const Duration(days: 7)), end);
      case _PFilter.w2:     return (today.subtract(const Duration(days: 14)), end);
      case _PFilter.w3:     return (today.subtract(const Duration(days: 21)), end);
      case _PFilter.month:  return (today.subtract(const Duration(days: 30)), end);
      case _PFilter.custom:
        return (
          customFrom ?? today,
          customTo != null
              ? DateTime(customTo.year, customTo.month, customTo.day, 23, 59, 59)
              : end,
        );
    }
  }
}

class _AdminFinanceViewState extends ConsumerState<AdminFinanceView>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  // ── Payment filter state ────────────────────────────────────────────────
  _PFilter   _pFilter     = _PFilter.today;
  DateTime?  _customFrom;
  DateTime?  _customTo;

  // ── Lists grow five at a time ────────────────────────────────────────────
  //
  // Every list on this screen (plans, payments, expiring, expenses, players)
  // starts with five rows and adds five more as you scroll near the end — or
  // with the «عرض 5 كمان» row under it. A gym with hundreds of players used
  // to build every row at once, which is what made the screen stutter.
  // Only what is DRAWN is paged; the totals and sums still count everyone.
  static const _step = 5;
  int _plansShown = _step;
  int _visibleCount = _step; // payments
  int _expiringShown = _step;
  int _expensesShown = _step;
  int _playersShown = _step;
  bool _loadingMore = false;
  final ScrollController _paymentsScroll = ScrollController();

  // Set while building, read when the user nears the end of a tab.
  int _plansTotal = 0, _paymentsTotal = 0, _expiringTotal = 0, _expensesTotal = 0, _playersTotal = 0;

  /// Near the bottom of a tab: give the first list in it that still has
  /// rows five more.
  void _growTab(int tab) {
    if (_loadingMore) return;
    bool grew = false;
    setState(() {
      if (tab == 0) {
        if (_plansShown < _plansTotal) {
          _plansShown += _step; grew = true;
        } else if (_visibleCount < _paymentsTotal) {
          _visibleCount += _step; grew = true;
        } else if (_expiringShown < _expiringTotal) {
          _expiringShown += _step; grew = true;
        }
      } else if (tab == 1) {
        if (_expensesShown < _expensesTotal) { _expensesShown += _step; grew = true; }
      } else {
        if (_playersShown < _playersTotal) { _playersShown += _step; grew = true; }
      }
    });
    if (!grew) return;
    _loadingMore = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadingMore = false);
  }

  /// Wraps a tab's list so scrolling near its end loads five more.
  Widget _paged(int tab, Widget list) {
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 300) _growTab(tab);
        return false;
      },
      child: list,
    );
  }

  /// The row under a cut list: how many are left, and a tap for five more —
  /// for when the list is too short to scroll.
  Widget _moreRow(int shown, int total, VoidCallback onTap) {
    if (shown >= total) return const SizedBox.shrink();
    final left = total - shown;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.6.h),
        child: Center(
          child: Text(
            L.t('Show ${left < _step ? left : _step} more · $left left',
                'عرض ${left < _step ? left : _step} كمان · باقي $left'),
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Ax.blueText),
          ),
        ),
      ),
    );
  }

  // ── Players search ────────────────────────────────────────────────────────
  final TextEditingController _playerSearchCtrl = TextEditingController();
  String _playerQuery = '';

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    _paymentsScroll.dispose();
    _playerSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserModelProvider).asData?.value;
    final gymId = user?.gymId ?? '';

    final playersAsync = ref.watch(adminPlayersProvider(gymId));
    final paymentsAsync = ref.watch(adminPaymentsProvider(gymId));
    final expensesAsync = ref.watch(adminExpensesProvider(gymId));

    final players = playersAsync.asData?.value ?? [];
    final payments = paymentsAsync.asData?.value ?? [];
    final expenses = expensesAsync.asData?.value ?? [];

    final now = DateTime.now();

    // ── Filter range ──────────────────────────────────────────────────────
    final (filterFrom, filterTo) = _pFilter.range(now, _customFrom, _customTo);

    // ── Revenue calculations (filtered) ───────────────────────────────────
    double filteredRevenue = 0;
    // Previous period (same length) for trend comparison
    final periodLen = filterTo.difference(filterFrom);
    final prevFrom  = filterFrom.subtract(periodLen);
    double prevRevenue = 0;
    for (var p in payments) {
      if (!p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo)) {
        filteredRevenue += p.amount;
      }
      if (!p.date.isBefore(prevFrom) && p.date.isBefore(filterFrom)) {
        prevRevenue += p.amount;
      }
    }
    final totalPending =
        players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));

    // ── Expense calculations (filtered) ───────────────────────────────────
    double filteredExpenses = 0;
    for (var e in expenses) {
      final ts = e['date'];
      DateTime? eDate;
      if (ts != null) {
        try { eDate = (ts as dynamic).toDate() as DateTime; } catch (_) {}
      }
      final amount = (e['amount'] as num?)?.toDouble() ?? 0;
      if (eDate != null &&
          !eDate.isBefore(filterFrom) && !eDate.isAfter(filterTo)) {
        filteredExpenses += amount;
      }
    }

    final filteredProfit = filteredRevenue - filteredExpenses;

    // monthly kept for PDF export only
    final monthlyRevenue  = _computeMonthly(payments, now);
    final monthlyExpenses = _computeMonthlyExpenses(expenses, now);

    return SafeArea(
      child: Column(
        children: [
          _buildTopbar(context, ref, user, players, payments, expenses),
          // ── Global filter chips ─────────────────────────────────────────
          _buildGlobalFilter(now),
          _buildSummaryCard(
            filteredRevenue,
            filteredExpenses,
            filteredProfit,
            totalPending,
            prevRevenue,
          ),
          _buildTabBar(),
          Expanded(
            child: TabBarView(
              controller: _tab,
              children: [
                _buildRevenueTab(
                    payments, players, monthlyRevenue, monthlyExpenses, expenses, now),
                _buildExpensesTab(expenses, gymId, user?.uid ?? ''),
                _buildPlayersTab(players, gymId, user?.uid ?? ''),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Top bar ─────────────────────────────────────────────────────────────

  Widget _buildTopbar(
    BuildContext context,
    WidgetRef ref,
    UserModel? user,
    List<UserModel> players,
    List<PaymentRecord> payments,
    List<Map<String, dynamic>> expenses,
  ) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 0.5.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                L.t('Finance', 'المالية'),
                style: TextStyle(
                  fontSize: 18.sp,
                  fontWeight: FontWeight.w800,
                  color: Ax.ink,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
          GestureDetector(
            onTap: () {
              final now = DateTime.now();
              final (from, to) = _pFilter.range(now, _customFrom, _customTo);
              _showExportSheet(context, user, players, payments, expenses, from, to);
            },
            child: Container(
              padding:
                  EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.2.h),
              decoration: BoxDecoration(
                color: Ax.good.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(3.w),
                border: Border.all(
                    color: Ax.good.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  Icon(Icons.picture_as_pdf_rounded,
                      color: Ax.goodText, size: 16.sp),
                  SizedBox(width: 2.w),
                  Text(
                    L.t('Export PDF', 'تصدير PDF'),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.goodText,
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

  // ── Global filter chips (shared across summary + payments) ──────────────

  Widget _buildGlobalFilter(DateTime now) {
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 0.5.h),
          child: Row(
            children: _PFilter.values.map((f) {
              final sel = _pFilter == f;
              return GestureDetector(
                onTap: () => setState(() {
                  _pFilter = f;
                  _plansShown = _step;
                  _visibleCount = _step;
                  _expiringShown = _step;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: EdgeInsets.only(right: 2.w),
                  padding: EdgeInsets.symmetric(
                      horizontal: 5.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: sel
                        ? Ax.good
                        : Ax.fill,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: sel
                          ? Ax.good
                          : Ax.line,
                    ),
                  ),
                  child: Text(
                    f.label,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight:
                          sel ? FontWeight.w800 : FontWeight.w500,
                      color: sel ? Ax.ink : Ax.muted,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        if (_pFilter == _PFilter.custom) _buildGlobalCustomRange(now),
      ],
    );
  }

  Widget _buildGlobalCustomRange(DateTime now) {
    final fmt = DateFormat('dd/MM/yyyy');
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 0.5.h, 4.w, 0.5.h),
      child: Row(
        children: [
          Expanded(child: _dateTap(
            label: L.t('From', 'من'),
            value: _customFrom != null ? fmt.format(_customFrom!) : '—',
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _customFrom ??
                    now.subtract(const Duration(days: 7)),
                firstDate: DateTime(2020),
                lastDate: now,
                builder: (ctx, child) => Theme(
                  data: ThemeData.light().copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: Ax.good,
                      surface: Colors.white,
                    ),
                  ),
                  child: child!,
                ),
              );
              if (d != null) setState(() => _customFrom = d);
            },
          )),
          SizedBox(width: 3.w),
          Expanded(child: _dateTap(
            label: L.t('To', 'إلى'),
            value: _customTo != null ? fmt.format(_customTo!) : '—',
            onTap: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: _customTo ?? now,
                firstDate: _customFrom ?? DateTime(2020),
                lastDate: now,
                builder: (ctx, child) => Theme(
                  data: ThemeData.light().copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: Ax.good,
                      surface: Colors.white,
                    ),
                  ),
                  child: child!,
                ),
              );
              if (d != null) setState(() => _customTo = d);
            },
          )),
        ],
      ),
    );
  }

  // ── Summary card ─────────────────────────────────────────────────────────

  Widget _buildSummaryCard(
    double filteredRevenue,
    double filteredExpenses,
    double filteredProfit,
    double totalPending,
    double prevRevenue,
  ) {
    String trendLabel;
    Color trendColor;
    if (prevRevenue == 0) {
      trendLabel = filteredRevenue == 0 ? '—' : 'جديد';
      trendColor = Ax.blue;
    } else {
      final pct = ((filteredRevenue - prevRevenue) / prevRevenue * 100).round();
      trendLabel = pct >= 0 ? '▲ +$pct%' : '▼ $pct%';
      trendColor = pct >= 0 ? Ax.good : Ax.orange;
    }

    // Period label for header
    final periodTitle = _pFilter == _PFilter.custom
        ? (_customFrom != null && _customTo != null
            ? '${DateFormat('d MMM').format(_customFrom!)} – ${DateFormat('d MMM').format(_customTo!)}'
            : L.t('Custom', 'مخصص'))
        : _pFilter.label.toUpperCase();

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: Ax.line, width: 0.5),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Revenue · $periodTitle', 'إيرادات · $periodTitle'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.muted,
                      letterSpacing: 0.4,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    '${filteredRevenue.toStringAsFixed(0)} JD',
                    textDirection: ui.TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 30.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                      height: 1,
                    ),
                  ),
                ],
              ),
              Text(
                trendLabel,
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                  color: trendColor,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          Divider(color: Ax.line),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              _summaryMini(
                '${filteredExpenses.toStringAsFixed(0)} JD',
                L.t('EXPENSES', 'المصاريف'),
                Ax.orange,
              ),
              _vDivider(),
              _summaryMini(
                '${filteredProfit.toStringAsFixed(0)} JD',
                L.t('NET PROFIT', 'صافي الربح'),
                filteredProfit >= 0
                    ? Ax.good
                    : Ax.orange,
              ),
              _vDivider(),
              _summaryMini(
                '${totalPending.toStringAsFixed(0)} JD',
                L.t('PENDING', 'المستحقات'),
                Ax.orange,
              ),
              _vDivider(),
              _summaryMini(
                '${(filteredProfit - totalPending).toStringAsFixed(0)} JD',
                L.t('ACTUAL NET', 'الصافي الفعلي'),
                (filteredProfit - totalPending) >= 0
                    ? Ax.blue
                    : Ax.orange,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryMini(String val, String lbl, Color color) {
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              val,
              maxLines: 1,
              // Force LTR so negative amounts render as "-1211 JD" and not
              // "JD 1211-" when the app is in Arabic (RTL) mode.
              textDirection: ui.TextDirection.ltr,
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          SizedBox(height: 0.3.h),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              lbl,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
                color: Ax.muted,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _vDivider() {
    return Container(
      width: 0.5,
      height: 5.h,
      color: Ax.line,
    );
  }

  // ── Tab bar ─────────────────────────────────────────────────────────────

  Widget _buildTabBar() {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: TabBar(
        controller: _tab,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: BoxDecoration(
          color: Ax.line,
          borderRadius: BorderRadius.circular(3.w),
        ),
        dividerColor: Colors.transparent,
        labelStyle:
            TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700),
        unselectedLabelStyle:
            TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w600),
        labelColor: Ax.ink,
        unselectedLabelColor: Ax.muted,
        tabs: [
          Tab(text: L.t('Revenue', 'الإيرادات')),
          Tab(text: L.t('Expenses', 'المصاريف')),
          Tab(text: L.t('Players', 'اللاعبون')),
        ],
      ),
    );
  }

  // ── Tab 0: Revenue ───────────────────────────────────────────────────────

  Widget _buildRevenueTab(
    List<PaymentRecord> payments,
    List<UserModel> players,
    List<_MonthStat> monthlyRevenue,
    List<_MonthStat> monthlyExpenses,
    List<Map<String, dynamic>> expenses,
    DateTime now,
  ) {
    final planMap = <String, double>{};
    for (var p in payments) {
      planMap[p.planName] = (planMap[p.planName] ?? 0) + p.amount;
    }

    // Use the global filter range
    final (filterFrom, filterTo) = _pFilter.range(now, _customFrom, _customTo);
    final allFiltered = payments
        .where((p) => !p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    // Paginate — show only first _visibleCount items
    final filtered = allFiltered.take(_visibleCount).toList();
    final hasMore = allFiltered.length > _visibleCount;
    _paymentsTotal = allFiltered.length;

    // Group by calendar day
    final Map<String, List<PaymentRecord>> byDay = {};
    for (final p in filtered) {
      final key = DateFormat('yyyy-MM-dd').format(p.date);
      (byDay[key] ??= []).add(p);
    }

    final expiring = players.where((p) {
      if (p.subscriptionEnd == null) return false;
      final d = p.subscriptionEnd!.difference(now).inDays;
      return d >= 0 && d <= 7;
    }).toList();
    _expiringTotal = expiring.length;
    _plansTotal = planMap.length;
    final planTotal = planMap.values.fold(0.0, (s, v) => s + v);

    // ── Weekly chart (last 7 days) ────────────────────────────────────────
    final dailyRevenue  = _computeWeekly(payments, now);
    final dailyExpenses = _computeWeeklyExpenses(expenses, now);
    final chartMax = [...dailyRevenue, ...dailyExpenses]
        .fold(0.0, (m, s) => s > m ? s : m);

    return _paged(0, ListView(
      controller: _paymentsScroll,
      padding: EdgeInsets.only(bottom: 12.h, top: 1.h),
      children: [
        // Chart
        _sectionCard(
          icon: '📊',
          title: L.t('Revenue & Expenses — This Week', 'الإيرادات والمصاريف — هذا الأسبوع'),
          trailing: _legendRow(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(2.w, 0, 2.w, 2.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(7, (i) {
                final day = now.subtract(Duration(days: 6 - i));
                final isToday = day.year == now.year &&
                    day.month == now.month && day.day == now.day;
                final rev = dailyRevenue[i];
                final exp = dailyExpenses[i];
                final rRatio = chartMax == 0 ? 0.0 : (rev / chartMax).clamp(0.0, 1.0);
                final eRatio = chartMax == 0 ? 0.0 : (exp / chartMax).clamp(0.0, 1.0);
                return Expanded(
                  child: _buildWeekBar(_arabicDay(day), rRatio, eRatio, rev, exp, isNow: isToday),
                );
              }),
            ),
          ),
        ),

        SizedBox(height: 1.5.h),

        // Plan breakdown
        if (planMap.isNotEmpty)
          _sectionCard(
            icon: '📋',
            title: L.t('Revenue by Plan', 'الإيرادات حسب الخطة'),
            child: Column(
              children: [
                ...planMap.entries.take(_plansShown).map((e) {
                  final pct = planTotal == 0 ? 0.0 : (e.value / planTotal * 100);
                  return _buildPlanRow(e.key, e.value, pct);
                }),
                _moreRow(_plansShown, planMap.length, () => setState(() => _plansShown += _step)),
              ],
            ),
          ),

        SizedBox(height: 1.5.h),

        // ── Recent Payments with filter ─────────────────────────────────
        _sectionCard(
          icon: '💳',
          title: L.t('Payments', 'المدفوعات'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (filtered.isEmpty)
                Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(L.t('No payments in this period.', 'لا توجد مدفوعات في هذه الفترة.'),
                      style: TextStyle(color: Ax.muted, fontSize: 13.sp)),
                )
              else
                ...byDay.entries.map((entry) =>
                    _buildDayGroup(entry.key, entry.value)),
              if (hasMore)
                _moreRow(_visibleCount, allFiltered.length, () => setState(() => _visibleCount += _step)),
            ],
          ),
        ),

        SizedBox(height: 1.5.h),

        if (expiring.isNotEmpty)
          _sectionCard(
            icon: '⚠️',
            title: L.t('Expiring This Week (${expiring.length})', 'تنتهي هذا الأسبوع (${expiring.length})'),
            child: Column(
              children: [
                ...expiring.take(_expiringShown).map((p) {
                  final name =
                      '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
                  final days = p.subscriptionEnd!.difference(now).inDays;
                  return _buildExpiringRow(
                      name, days, p.amountRemaining ?? 0, p.phone);
                }),
                _moreRow(_expiringShown, expiring.length, () => setState(() => _expiringShown += _step)),
              ],
            ),
          ),
      ],
    ));
  }

  Widget _legendRow() {
    return Padding(
      padding: EdgeInsets.only(right: 4.w, top: 2.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _legendDot(Ax.good, L.t('Revenue', 'الإيرادات')),
          SizedBox(width: 3.w),
          _legendDot(Ax.orange, L.t('Expenses', 'المصاريف')),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      children: [
        Container(
          width: 2.w,
          height: 2.w,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        SizedBox(width: 1.w),
        Text(label,
            style: TextStyle(
                fontSize: 12.5.sp,
                color: Ax.muted,
                fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _buildDoubleBar(String label, double rRatio, double eRatio,
      {bool isNow = false}) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 1.w),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          SizedBox(
          height: 9.h,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: 3.5.w,
                height: 9.h * rRatio,
                decoration: BoxDecoration(
                  color: isNow
                      ? Ax.good
                      : Ax.line,
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(0.8.w)),
                ),
              ),
              SizedBox(width: 0.5.w),
              Container(
                width: 3.5.w,
                height: eRatio == 0 ? 0 : 9.h * eRatio,
                decoration: BoxDecoration(
                  color: isNow
                      ? Ax.orange
                      : Ax.orange.withValues(alpha: 0.35),
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(0.8.w)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 1.h),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: isNow ? FontWeight.w800 : FontWeight.w600,
            color: isNow ? Ax.ink : Ax.muted,
          ),
        ),
      ],
    ),
  );
}

  Widget _buildWeekBar(
    String label, double rRatio, double eRatio,
    double revAmount, double expAmount,
    {bool isNow = false}) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        // Revenue amount label on top if > 0
        if (revAmount > 0)
          Text(
            '${revAmount.toStringAsFixed(0)} JD',
            style: TextStyle(
              fontSize: 12.5.sp,
              color: Ax.goodText.withValues(alpha: isNow ? 1.0 : 0.6),
              fontWeight: FontWeight.w700,
            ),
          ),
        SizedBox(height: 0.8.h),
        SizedBox(
          height: 11.h,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Revenue bar
              Container(
                width: 5.w,
                height: rRatio == 0 ? 2 : 11.h * rRatio,
                decoration: BoxDecoration(
                  color: rRatio == 0
                      ? Ax.fill
                      : isNow
                          ? Ax.good
                          : Ax.good.withValues(alpha: 0.5),
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(1.w)),
                ),
              ),
              SizedBox(width: 1.2.w),
              // Expenses bar
              Container(
                width: 5.w,
                height: eRatio == 0 ? 2 : 11.h * eRatio,
                decoration: BoxDecoration(
                  color: eRatio == 0
                      ? Ax.fill
                      : isNow
                          ? Ax.orange
                          : Ax.orange.withValues(alpha: 0.5),
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(1.w)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 0.8.h),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: isNow ? 12.sp : 11.sp,
            fontWeight: isNow ? FontWeight.w800 : FontWeight.w500,
            color: isNow ? Ax.ink : Ax.muted,
          ),
        ),
        if (isNow)
          Container(
            margin: EdgeInsets.only(top: 0.5.h),
            width: 2.5.w,
            height: 2.5.w,
            decoration: const BoxDecoration(
              color: Ax.good,
              shape: BoxShape.circle,
            ),
          ),
      ],
    );
  }

  Widget _buildPlanRow(String plan, double amount, double pct) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Ax.line, width: 0.5)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(plan,
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.ink)),
              Row(
                children: [
                  Text('${pct.toStringAsFixed(0)}%',
                      style: TextStyle(
                          fontSize: 13.sp, color: Ax.muted)),
                  SizedBox(width: 2.w),
                  Text('${amount.toStringAsFixed(0)} JD',
                      style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w800,
                          color: Ax.goodText)),
                ],
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(1.w),
            child: LinearProgressIndicator(
              value: pct / 100,
              backgroundColor: Ax.fill,
              valueColor:
                  const AlwaysStoppedAnimation(Ax.goodText),
              minHeight: 6,
            ),
          ),
        ],
      ),
    );
  }

  // ── Filter helpers ────────────────────────────────────────────────────────

  Widget _dateTap({required String label, required String value, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          color: Ax.fill,
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(color: Ax.line),
        ),
        child: Row(
          children: [
            Icon(Icons.calendar_today_rounded,
                color: Ax.goodText, size: 15.sp),
            SizedBox(width: 3.w),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.muted)),
              Text(value,
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.inkSoft)),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _buildDayGroup(String dateKey, List<PaymentRecord> dayPayments) {
    final date    = DateTime.parse(dateKey);
    final now     = DateTime.now();
    final today   = DateTime(now.year, now.month, now.day);
    final yday    = today.subtract(const Duration(days: 1));
    final dayDate = DateTime(date.year, date.month, date.day);

    String dayLabel;
    if (dayDate == today) {
      dayLabel = L.t('Today', 'اليوم');
    } else if (dayDate == yday) dayLabel = L.t('Yesterday', 'أمس');
    else                      dayLabel = DateFormat('EEE, d MMM yyyy').format(date);

    final dayTotal = dayPayments.fold(0.0, (s, p) => s + p.amount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Day header
        Container(
          margin: EdgeInsets.only(top: 1.h),
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Ax.line),
              bottom: BorderSide(color: Ax.line),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(dayLabel,
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.muted)),
              Text('${dayTotal.toStringAsFixed(0)} JD',
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.goodText)),
            ],
          ),
        ),
        // Payments under this day
        ...dayPayments.map((p) => _buildPaymentRow(p)),
      ],
    );
  }

  Widget _buildPaymentRow(PaymentRecord p) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Ax.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 12.w,
            height: 12.w,
            decoration: BoxDecoration(
              color: Ax.good.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Icon(Icons.payments_rounded,
                color: Ax.goodText, size: 16.sp),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.playerName.isEmpty ? L.t('Player', 'لاعب') : p.playerName,
                    style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.ink)),
                SizedBox(height: 0.2.h),
                Text(
                  '${p.planName} · ${p.paymentMethod}',
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Ax.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('+${p.amount.toStringAsFixed(0)} JD',
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.goodText)),
              SizedBox(height: 0.2.h),
              Text(DateFormat('MMM d').format(p.date),
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Ax.faint)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExpiringRow(
      String name, int days, double remaining, String? phone) {
    final color = days <= 2
        ? Ax.danger
        : days <= 5
            ? Ax.orange
            : Ax.warnBg;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Ax.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            padding:
                EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(2.w),
            ),
            child: Text(
              days == 0 ? L.t('TODAY', 'اليوم') : '${days}d',
              style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: color),
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Text(name,
                style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink)),
          ),
          if (remaining > 0)
            Text(
              L.t('${remaining.toStringAsFixed(0)} JD due', 'مستحق ${remaining.toStringAsFixed(0)} JD'),
              style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Ax.orangeText),
            ),
          SizedBox(width: 2.w),
          // Beside the amount on purpose. This row is where the decision to
          // chase someone actually gets made, and the message carries the very
          // figure being read — nothing to look up, nothing to mistype.
          WhatsAppDuesButton(
            phone: phone,
            playerName: name,
            amountDue: remaining,
            compact: true,
          ),
        ],
      ),
    );
  }

  // ── Tab 1: Expenses ──────────────────────────────────────────────────────

  Widget _buildExpensesTab(
      List<Map<String, dynamic>> expenses, String gymId, String adminUid) {
    final catTotals = <String, double>{};
    for (var e in expenses) {
      final cat = e['category'] as String? ?? 'Other';
      catTotals[cat] =
          (catTotals[cat] ?? 0) + ((e['amount'] as num?)?.toDouble() ?? 0);
    }
    final totalExp = catTotals.values.fold(0.0, (s, v) => s + v);
    _expensesTotal = expenses.length;

    return _paged(1, ListView(
      padding: EdgeInsets.only(bottom: 12.h, top: 1.h),
      children: [
        GestureDetector(
          onTap: () => _showAddExpenseSheet(gymId, adminUid),
          child: Container(
            margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
            padding: EdgeInsets.symmetric(vertical: 1.8.h),
            decoration: BoxDecoration(
              color: Ax.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3.w),
              border: Border.all(
                  color: Ax.orange.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_circle_rounded,
                    color: Ax.orangeText, size: 16.sp),
                SizedBox(width: 2.w),
                Text(
                  L.t('Add Expense', 'إضافة مصروف'),
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.orangeText,
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 1.h),
        if (catTotals.isNotEmpty)
          _sectionCard(
            icon: '📂',
            title: L.t('By Category', 'حسب الفئة'),
            child: Column(
              children: catTotals.entries.map((e) {
                final pct = totalExp == 0 ? 0.0 : (e.value / totalExp * 100);
                return _buildExpCatRow(
                    _catLabel(e.key), e.value, pct, _catIcon(e.key), _catColor(e.key));
              }).toList(),
            ),
          ),
        SizedBox(height: 1.5.h),
        _sectionCard(
          icon: '🧾',
          title:
              '${L.t('All Expenses', 'كل المصاريف')}${totalExp > 0 ? ' · ${totalExp.toStringAsFixed(0)} JD' : ''}',
          child: expenses.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(L.t('No expenses recorded.', 'لا توجد مصاريف مسجلة.'),
                      style: TextStyle(
                          color: Ax.muted, fontSize: 12.5.sp)),
                )
              : Column(
                  children: [
                    ...expenses.take(_expensesShown).map((e) => _buildExpenseRow(e, gymId)),
                    _moreRow(_expensesShown, expenses.length, () => setState(() => _expensesShown += _step)),
                  ],
                ),
        ),
      ],
    ));
  }

  Widget _buildExpCatRow(
      String cat, double amount, double pct, String emoji, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Ax.line, width: 0.5)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(emoji, style: TextStyle(fontSize: 15.sp)),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(cat,
                    style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.ink)),
              ),
              Text('${pct.toStringAsFixed(0)}%',
                  style:
                      TextStyle(fontSize: 12.sp, color: Ax.muted)),
              SizedBox(width: 2.w),
              Text('${amount.toStringAsFixed(0)} JD',
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w800,
                      color: color)),
            ],
          ),
          SizedBox(height: 0.8.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(1.w),
            child: LinearProgressIndicator(
              value: pct / 100,
              backgroundColor: Ax.fill,
              valueColor: AlwaysStoppedAnimation(color),
              minHeight: 4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpenseRow(Map<String, dynamic> e, String gymId) {
    final ts = e['date'];
    DateTime? date;
    try {
      date = (ts as dynamic).toDate() as DateTime;
    } catch (_) {}
    final amount = (e['amount'] as num?)?.toDouble() ?? 0;
    final cat = e['category'] as String? ?? 'Other';
    final desc = e['description'] as String? ?? '';
    final id = e['id'] as String? ?? '';

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Ax.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Text(_catIcon(cat), style: TextStyle(fontSize: 18.sp)),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  desc.isNotEmpty ? desc : _catLabel(cat),
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.ink),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  '${_catLabel(cat)}${date != null ? ' · ${DateFormat('MMM d').format(date)}' : ''}',
                  style: TextStyle(
                      fontSize: 12.sp,
                      color: Ax.muted),
                ),
              ],
            ),
          ),
          Text(
            '-${amount.toStringAsFixed(0)} JD',
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: Ax.orangeText,
            ),
          ),
          SizedBox(width: 2.w),
          GestureDetector(
            onTap: () => _deleteExpense(gymId, id),
            child: Container(
              padding: EdgeInsets.all(1.5.w),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Icon(Icons.delete_outline_rounded,
                  color: Ax.muted, size: 12.sp),
            ),
          ),
        ],
      ),
    );
  }

  // ── Tab 2: Players ─────────────────────────────────────────────────────

  Widget _buildPlayersTab(List<UserModel> players, String gymId, String adminUid) {
    final sorted = [...players]
      ..sort((a, b) =>
          (b.amountRemaining ?? 0).compareTo(a.amountRemaining ?? 0));

    final q = _playerQuery.trim().toLowerCase();
    final displayed = q.isEmpty
        ? sorted
        : sorted.where((p) {
            final name =
                '${p.firstName ?? ''} ${p.lastName ?? ''}'.toLowerCase();
            final phone = (p.phone ?? '').toLowerCase();
            return name.contains(q) || phone.contains(q);
          }).toList();
    _playersTotal = displayed.length;

    return _paged(2, ListView(
      padding: EdgeInsets.only(bottom: 12.h, top: 1.h),
      children: [
        // ── Search bar ──────────────────────────────────────────────────────
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
          child: TextField(
            controller: _playerSearchCtrl,
            style: TextStyle(fontSize: 13.sp, color: Ax.ink),
            onChanged: (v) => setState(() {
              _playerQuery = v;
              _playersShown = _step; // a new search starts from the top
            }),
            decoration: InputDecoration(
              hintText: L.t('Search player...', 'ابحث عن لاعب...'),
              hintStyle: TextStyle(color: Ax.muted, fontSize: 13.sp),
              prefixIcon:
                  Icon(Icons.search, color: Ax.muted, size: 18.sp),
              suffixIcon: _playerQuery.isNotEmpty
                  ? GestureDetector(
                      onTap: () {
                        _playerSearchCtrl.clear();
                        setState(() {
                          _playerQuery = '';
                          _playersShown = _step;
                        });
                      },
                      child: Icon(Icons.close,
                          color: Ax.muted, size: 16.sp),
                    )
                  : null,
              filled: true,
              fillColor: Ax.fill,
              contentPadding:
                  EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 3.w),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(3.w),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),

        _sectionCard(
          icon: '👥',
          title: L.t('Player payments (${displayed.length}/${players.length})',
              'دفعات اللاعبين (${displayed.length}/${players.length})'),
          child: displayed.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(
                    q.isEmpty ? L.t('No players.', 'لا يوجد لاعبون.') : L.t('No results for "$q"', 'لا يوجد نتائج لـ "$q"'),
                    style: TextStyle(color: Ax.muted, fontSize: 12.5.sp),
                  ),
                )
              : Column(
                  children: [
                    ...displayed.take(_playersShown).map((p) => _buildPlayerFinanceRow(p, gymId, adminUid)),
                    _moreRow(_playersShown, displayed.length, () => setState(() => _playersShown += _step)),
                  ],
                ),
        ),
      ],
    ));
  }

  Widget _buildPlayerFinanceRow(UserModel p, String gymId, String adminUid) {
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final total = p.totalAmount ?? 0.0;
    final paid = p.amountPaid ?? 0.0;
    final remaining = p.amountRemaining ?? 0.0;

    // Color logic: gray = no data, red = nothing paid, orange = partial, green = full
    final bool noData = total <= 0;
    final double pct = noData ? 0.0 : (paid / total).clamp(0.0, 1.0);
    final bool isFullyPaid = !noData && remaining <= 0;
    final bool isUnpaid = !noData && paid <= 0;

    final Color barColor = noData
        ? Ax.fill
        : isFullyPaid
            ? Ax.good   // green
            : isUnpaid
                ? Ax.danger // red
                : Ax.orange; // orange

    final String statusLabel = noData
        ? L.t('No subscription', 'لا يوجد اشتراك')
        : isFullyPaid
            ? L.t('✅ Fully paid', '✅ مدفوع بالكامل')
            : isUnpaid
                ? L.t('🔴 Unpaid', '🔴 لم يدفع')
                : L.t('🟠 ${remaining.toStringAsFixed(0)} JD left', '🟠 باقي ${remaining.toStringAsFixed(0)} JD');

    return GestureDetector(
      onTap: noData ? null : () => _showAddPaymentSheet(p, gymId, adminUid),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
        decoration: BoxDecoration(
          border: Border(
              top: BorderSide(
                  color: Ax.line, width: 0.5)),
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
                      Text(name.isEmpty ? p.email : name,
                          style: TextStyle(
                              fontSize: 17.sp,
                              fontWeight: FontWeight.w800,
                              color: Ax.ink)),
                      SizedBox(height: 0.2.h),
                      Text(p.subscriptionPlan ?? L.t('No plan', 'بدون خطة'),
                          style: TextStyle(
                              fontSize: 13.sp, color: Ax.muted)),
                      SizedBox(height: 0.3.h),
                      // Email row
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: p.email));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(L.t('Email copied', 'تم نسخ الإيميل'),
                                  style: TextStyle(fontSize: 12.sp)),
                              duration: const Duration(seconds: 1),
                              backgroundColor: Colors.blueGrey[800],
                            ),
                          );
                        },
                        child: Row(
                          children: [
                            Icon(Icons.email_outlined,
                                size: 13.sp, color: Colors.blueAccent.withValues(alpha: 0.7)),
                            SizedBox(width: 1.w),
                            Flexible(
                              child: Text(p.email,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12.sp,
                                      color: Colors.blueAccent.withValues(alpha: 0.8))),
                            ),
                          ],
                        ),
                      ),
                      // Password row — the plaintext temp password now lives
                      // in users/{uid}/credentials/current (see
                      // firestore.rules), not on the bulk-loaded UserModel,
                      // so it's fetched on demand instead of read off `p`.
                      FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                        future: FirebaseFirestore.instance
                            .collection('users').doc(p.uid)
                            .collection('credentials').doc('current')
                            .get(),
                        builder: (context, snap) {
                          final pw = snap.data?.data()?['password'] as String?;
                          if (pw == null || pw.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return GestureDetector(
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: pw));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(L.t('Password copied', 'تم نسخ كلمة المرور'),
                                      style: TextStyle(fontSize: 12.sp)),
                                  duration: const Duration(seconds: 1),
                                  backgroundColor: Colors.blueGrey[800],
                                ),
                              );
                            },
                            child: Row(
                              children: [
                                Icon(Icons.lock_outline,
                                    size: 13.sp, color: Colors.amber.withValues(alpha: 0.7)),
                                SizedBox(width: 1.w),
                                Text(pw,
                                    style: TextStyle(
                                        fontSize: 12.sp,
                                        color: Colors.amber.withValues(alpha: 0.8),
                                        fontFamily: 'monospace')),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w800,
                        color: barColor,
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      'دفع ${paid.toStringAsFixed(0)} JD · إجمالي ${total.toStringAsFixed(0)} JD',
                      style: TextStyle(
                          fontSize: 12.sp,
                          color: Ax.muted),
                    ),
                  ],
                ),
              ],
            ),
            SizedBox(height: 1.h),
            ClipRRect(
              borderRadius: BorderRadius.circular(1.w),
              child: LinearProgressIndicator(
                value: pct,
                backgroundColor: Ax.fill,
                valueColor: AlwaysStoppedAnimation(barColor),
                minHeight: 6,
              ),
            ),
            if (!noData && !isFullyPaid)
              Padding(
                padding: EdgeInsets.only(top: 0.5.h),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(Icons.add_circle_outline,
                        size: 14.sp, color: Ax.muted),
                    SizedBox(width: 1.w),
                    Text(L.t('Tap to record a payment', 'اضغط لتسجيل دفعة'),
                        style: TextStyle(
                            fontSize: 12.sp, color: Ax.muted)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Section card ──────────────────────────────────────────────────────────

  Widget _sectionCard({
    required String icon,
    required String title,
    required Widget child,
    Widget? trailing,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
            color: Ax.line, width: 0.5),
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ?trailing,
          Padding(
            padding: EdgeInsets.fromLTRB(
                4.w, trailing != null ? 0 : 3.h, 4.w, 2.h),
            child: Row(
              children: [
                Text(icon, style: TextStyle(fontSize: 18.sp)),
                SizedBox(width: 3.w),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 17.sp,
                      fontWeight: FontWeight.w800,
                      color: Ax.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(color: Ax.line, height: 1),
          child,
          SizedBox(height: 0.5.h),
        ],
      ),
    );
  }

  // ── Add expense ───────────────────────────────────────────────────────────

  void _showAddExpenseSheet(String gymId, String adminUid) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddExpenseSheet(
        gymId: gymId,
        adminUid: adminUid,
        repo: ref.read(adminRepositoryProvider),
        onAdded: () => ref.invalidate(adminExpensesProvider(gymId)),
      ),
    );
  }

  void _showAddPaymentSheet(UserModel player, String gymId, String adminUid) {
    showModalBottomSheet(useSafeArea: true, 
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddPaymentSheet(
        player: player,
        gymId: gymId,
        adminUid: adminUid,
        repo: ref.read(adminRepositoryProvider),
        onAdded: () => ref.invalidate(adminPlayersProvider(gymId)),
      ),
    );
  }

  Future<void> _deleteExpense(String gymId, String id) async {
    if (id.isEmpty) return;
    try {
      await ref
          .read(adminRepositoryProvider)
          .deleteExpense(gymId: gymId, expenseId: id);
      ref.invalidate(adminExpensesProvider(gymId));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  // ── PDF Export ────────────────────────────────────────────────────────────

  // ── Export: show format picker ─────────────────────────────────────────────

  void _showExportSheet(
    BuildContext context,
    UserModel? user,
    List<UserModel> players,
    List<PaymentRecord> payments,
    List<Map<String, dynamic>> expenses,
    DateTime filterFrom,
    DateTime filterTo,
  ) {
    final periodTitle = _pFilter == _PFilter.custom
        ? '${DateFormat('MMM d').format(filterFrom)} – ${DateFormat('MMM d, yyyy').format(filterTo)}'
        : _pFilter.label;

    showModalBottomSheet(useSafeArea: true, 
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 12.w, height: 4,
                margin: EdgeInsets.only(bottom: 2.h),
                decoration: BoxDecoration(
                    color: Ax.fill,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Text(L.t('Export Report', 'تصدير التقرير'),
                style: TextStyle(
                    color: Ax.ink,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800)),
            SizedBox(height: 0.5.h),
            Text(L.t('Period: $periodTitle', 'الفترة: $periodTitle'),
                style: TextStyle(color: Ax.muted, fontSize: 12.5.sp)),
            SizedBox(height: 2.h),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      Navigator.pop(context);
                      _exportPdf(context, user, players, payments, expenses,
                          filterFrom, filterTo, periodTitle);
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      decoration: BoxDecoration(
                        color: Ax.orange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                            color: Ax.orange.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        children: [
                          Text('📄', style: TextStyle(fontSize: 22.sp)),
                          SizedBox(height: 0.5.h),
                          Text('PDF',
                              style: TextStyle(
                                  color: Ax.orangeText,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 3.w),
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      Navigator.pop(context);
                      _exportCsv(context, players, payments, expenses,
                          filterFrom, filterTo, periodTitle);
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(vertical: 2.h),
                      decoration: BoxDecoration(
                        color: Ax.good.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                            color: Ax.good.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        children: [
                          Text('📊', style: TextStyle(fontSize: 22.sp)),
                          SizedBox(height: 0.5.h),
                          Text(L.t('Excel (CSV)', 'إكسل (CSV)'),
                              style: TextStyle(
                                  color: Ax.goodText,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportPdf(
    BuildContext context,
    UserModel? user,
    List<UserModel> players,
    List<PaymentRecord> payments,
    List<Map<String, dynamic>> expenses,
    DateTime filterFrom,
    DateTime filterTo,
    String periodTitle,
  ) async {
    double revPeriod = 0, expPeriod = 0;
    for (var p in payments) {
      if (!p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo)) {
        revPeriod += p.amount;
      }
    }
    for (var e in expenses) {
      final ts = e['date'];
      DateTime? d;
      try { d = (ts as dynamic).toDate() as DateTime; } catch (_) {}
      if (d != null && !d.isBefore(filterFrom) && !d.isAfter(filterTo)) {
        expPeriod += (e['amount'] as num?)?.toDouble() ?? 0;
      }
    }

    final Uint8List pdfBytes = await _buildPdfBytes(
      gymId: user?.gymId ?? 'Gym',
      periodTitle: periodTitle,
      players: players,
      payments: payments,
      expenses: expenses,
      filterFrom: filterFrom,
      filterTo: filterTo,
      revPeriod: revPeriod,
      expPeriod: expPeriod,
    );

    final safeTitle = periodTitle.replaceAll(RegExp(r'[^\w]'), '_');
    await Printing.layoutPdf(
      onLayout: (_) async => pdfBytes,
      name: 'NEXUS_Finance_$safeTitle.pdf',
    );
  }

  Future<void> _exportCsv(
    BuildContext context,
    List<UserModel> players,
    List<PaymentRecord> payments,
    List<Map<String, dynamic>> expenses,
    DateTime filterFrom,
    DateTime filterTo,
    String periodTitle,
  ) async {
    final filteredPayments = payments
        .where((p) => !p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final filteredExpenses = expenses.where((e) {
      final ts = e['date'];
      DateTime? d;
      try { d = (ts as dynamic).toDate() as DateTime; } catch (_) {}
      return d != null && !d.isBefore(filterFrom) && !d.isAfter(filterTo);
    }).toList();

    // Temp passwords now live in users/{uid}/credentials/current (see
    // firestore.rules), not on the bulk-loaded UserModel — fetch them all in
    // parallel once, up front, instead of per-row.
    final tempPasswords = <String, String>{};
    await Future.wait(players.map((p) async {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users').doc(p.uid)
            .collection('credentials').doc('current')
            .get();
        final pw = doc.data()?['password'] as String?;
        if (pw != null && pw.isNotEmpty) tempPasswords[p.uid] = pw;
      } catch (_) {}
    }));

    final buf = StringBuffer();

    // ── Summary ─────────────────────────────────────────────────────────────
    buf.writeln('NEXUS Finance Report — $periodTitle');
    buf.writeln('Generated,${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}');
    buf.writeln();

    final rev = filteredPayments.fold(0.0, (s, p) => s + p.amount);
    final exp = filteredExpenses.fold(0.0, (s, e) =>
        s + ((e['amount'] as num?)?.toDouble() ?? 0));
    buf.writeln('Summary');
    final pending = players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));
    buf.writeln('Revenue,${rev.toStringAsFixed(2)} JD');
    buf.writeln('Expenses,${exp.toStringAsFixed(2)} JD');
    buf.writeln('Net Profit,${(rev - exp).toStringAsFixed(2)} JD');
    buf.writeln('Pending Payments,${pending.toStringAsFixed(2)} JD');
    buf.writeln('الصافي الفعلي,${((rev - exp) - pending).toStringAsFixed(2)} JD');
    buf.writeln();

    // ── Payments ─────────────────────────────────────────────────────────────
    buf.writeln('Payments (${filteredPayments.length})');
    buf.writeln('Date,Player,Plan,Amount (JD),Method,Type');
    for (final p in filteredPayments) {
      final typeLbl = _paymentTypeLabel(p.type);
      buf.writeln(
          '${DateFormat('yyyy-MM-dd').format(p.date)},'
          '"${p.playerName}",'
          '"${p.planName}",'
          '${p.amount.toStringAsFixed(2)},'
          '${p.paymentMethod},'
          '$typeLbl');
    }
    buf.writeln();

    // ── Expenses ─────────────────────────────────────────────────────────────
    buf.writeln('Expenses (${filteredExpenses.length})');
    buf.writeln('Date,Category,Description,Amount (JD)');
    for (final e in filteredExpenses) {
      final ts = e['date'];
      DateTime? d;
      try { d = (ts as dynamic).toDate() as DateTime; } catch (_) {}
      buf.writeln(
          '${d != null ? DateFormat('yyyy-MM-dd').format(d) : ''},'
          '"${e['category'] ?? ''}",'
          '"${(e['description'] ?? '').toString().replaceAll('"', "'")}",'
          '${((e['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)}');
    }
    buf.writeln();

    // ── Player Status ────────────────────────────────────────────────────────
    buf.writeln('Player Payment Status');
    buf.writeln('Name,Email,Password,Phone,Plan,Total (JD),Paid (JD),Remaining (JD),Subscription End');
    for (final p in players) {
      final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
      final end = p.subscriptionEnd != null
          ? DateFormat('yyyy-MM-dd').format(p.subscriptionEnd!)
          : '';
      buf.writeln(
          '"$name",'
          '"${p.email}",'
          '"${tempPasswords[p.uid] ?? ''}",'
          '"${p.phone ?? ''}",'
          '"${p.subscriptionPlan ?? ''}",'
          '${(p.totalAmount ?? 0).toStringAsFixed(2)},'
          '${(p.amountPaid ?? 0).toStringAsFixed(2)},'
          '${(p.amountRemaining ?? 0).toStringAsFixed(2)},'
          '$end');
    }

    try {
      final safeTitle = periodTitle.replaceAll(RegExp(r'[^\w]'), '_');
      final bytes     = Uint8List.fromList(utf8.encode(buf.toString()));
      await Share.shareXFiles(
        [XFile.fromData(bytes, name: 'NEXUS_Finance_$safeTitle.csv', mimeType: 'text/csv')],
        subject: 'NEXUS Finance — $periodTitle',
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('خطأ في التصدير: $e')));
      }
    }
  }

  Future<Uint8List> _buildPdfBytes({
    required String gymId,
    required String periodTitle,
    required List<UserModel> players,
    required List<PaymentRecord> payments,
    required List<Map<String, dynamic>> expenses,
    required DateTime filterFrom,
    required DateTime filterTo,
    required double revPeriod,
    required double expPeriod,
  }) async {
    // Temp passwords now live in users/{uid}/credentials/current (see
    // firestore.rules), not on the bulk-loaded UserModel — fetch them all in
    // parallel once, up front, instead of per-row. (Named pwVal, not pw —
    // `pw` is already the pdf-widgets import prefix used below.)
    final tempPasswords = <String, String>{};
    await Future.wait(players.map((p) async {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users').doc(p.uid)
            .collection('credentials').doc('current')
            .get();
        final pwVal = doc.data()?['password'] as String?;
        if (pwVal != null && pwVal.isNotEmpty) tempPasswords[p.uid] = pwVal;
      } catch (_) {}
    }));

    // ── Arabic-supporting font (Cairo via Google Fonts) ───────────────────
    final arabicFont     = await PdfGoogleFonts.cairoRegular();
    final arabicFontBold = await PdfGoogleFonts.cairoBold();

    // Helper: text style with Arabic font
    pw.TextStyle ar({
      double size = 10,
      bool bold = false,
      PdfColor color = PdfColors.black,
    }) =>
        pw.TextStyle(
          font:     bold ? arabicFontBold : arabicFont,
          fontSize: size,
          color:    color,
        );

    // Helper: pw.Text with RTL direction (Arabic text always needs this)
    pw.Widget arTxt(
      String text, {
      double size = 10,
      bool bold = false,
      PdfColor color = PdfColors.black,
      pw.TextAlign align = pw.TextAlign.right,
    }) =>
        pw.Text(
          text,
          style: ar(size: size, bold: bold, color: color),
          textDirection: pw.TextDirection.rtl,
          textAlign: align,
        );


    final doc = pw.Document();
    final netProfit = revPeriod - expPeriod;
    final totalPending =
        players.fold(0.0, (s, p) => s + (p.amountRemaining ?? 0));

    final monthPayments = payments
        .where((p) => !p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    final monthExpenses = expenses.where((e) {
      final ts = e['date'];
      DateTime? d;
      try {
        d = (ts as dynamic).toDate() as DateTime;
      } catch (_) {}
      return d != null && !d.isBefore(filterFrom) && !d.isAfter(filterTo);
    }).toList();

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (ctx) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('NEXUS GYM',
                      style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.red800)),
                  pw.Text('Finance Report — $periodTitle',
                      textDirection: pw.TextDirection.rtl,
                      style: pw.TextStyle(
                          font: arabicFont,
                          fontSize: 12,
                          color: PdfColors.grey600)),
                ],
              ),
              pw.Text('Gym: $gymId',
                  style: pw.TextStyle(
                      font: arabicFont,
                      fontSize: 10,
                      color: PdfColors.grey600)),
            ],
          ),
          pw.SizedBox(height: 20),
          pw.Divider(),
          pw.SizedBox(height: 12),
          pw.Text('FINANCIAL SUMMARY',
              style: pw.TextStyle(
                  font: arabicFont,
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.grey600),
              textDirection: pw.TextDirection.ltr),
          pw.SizedBox(height: 8),
          // Row 1: Revenue, Expenses, Net Profit
          pw.Row(children: [
            _pdfStatBox(L.t('Revenue', 'الإيرادات'),
                '${revPeriod.toStringAsFixed(0)} JD', PdfColors.green800,
                font: arabicFont),
            pw.SizedBox(width: 12),
            _pdfStatBox(L.t('Expenses', 'المصاريف'),
                '${expPeriod.toStringAsFixed(0)} JD', PdfColors.red700,
                font: arabicFont),
            pw.SizedBox(width: 12),
            _pdfStatBox(
                L.t('Net Profit', 'صافي الربح'),
                '${netProfit.toStringAsFixed(0)} JD',
                netProfit >= 0 ? PdfColors.green900 : PdfColors.red900,
                font: arabicFont),
          ]),
          pw.SizedBox(height: 8),
          // Row 2: Pending, Actual Net
          pw.Row(children: [
            _pdfStatBox(L.t('Pending', 'المستحقات'),
                '${totalPending.toStringAsFixed(0)} JD', PdfColors.orange700,
                font: arabicFont),
            pw.SizedBox(width: 12),
            _pdfStatBox(
                L.t('ACTUAL NET', 'الصافي الفعلي'),
                '${(netProfit - totalPending).toStringAsFixed(0)} JD',
                (netProfit - totalPending) >= 0
                    ? PdfColors.lightBlue700
                    : PdfColors.red900,
                font: arabicFont),
            pw.SizedBox(width: 12),
            pw.Expanded(child: pw.SizedBox()), // spacer
          ]),
          pw.SizedBox(height: 20),
          if (monthPayments.isNotEmpty) ...[
            arTxt('المدفوعات — $periodTitle (${monthPayments.length})',
                size: 11, bold: true, color: PdfColors.grey600),
            pw.SizedBox(height: 6),
            // ── Color legend ────────────────────────────────────────────────
            pw.Row(children: [
              _pdfLegendChip('تجديد', PdfColors.green100, font: arabicFont),
              pw.SizedBox(width: 8),
              _pdfLegendChip('اشتراك جديد', PdfColors.blue50, font: arabicFont),
              pw.SizedBox(width: 8),
              _pdfLegendChip('تعديل دفع', PdfColors.orange50, font: arabicFont),
            ]),
            pw.SizedBox(height: 8),
            // ── Color-coded payments table ───────────────────────────────────
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Table(
                border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
                columnWidths: const {
                  0: pw.FlexColumnWidth(2.2),
                  1: pw.FlexColumnWidth(2.0),
                  2: pw.FlexColumnWidth(1.2),
                  3: pw.FlexColumnWidth(1.5),
                  4: pw.FlexColumnWidth(1.3),
                },
                children: [
                  // Header row
                  pw.TableRow(
                    decoration: const pw.BoxDecoration(color: PdfColors.grey800),
                    children: ['اللاعب', 'الخطة', 'المبلغ', 'طريقة الدفع', 'التاريخ']
                        .map((h) => pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(
                                  vertical: 5, horizontal: 4),
                              child: pw.Text(h,
                                  style: ar(size: 9, bold: true, color: PdfColors.white),
                                  textDirection: pw.TextDirection.rtl,
                                  textAlign: pw.TextAlign.center),
                            ))
                        .toList(),
                  ),
                  // Data rows — color by type
                  ...monthPayments.map((p) {
                    final bg = _paymentTypePdfColor(p.type);
                    final cells = [
                      p.playerName.isEmpty ? 'N/A' : p.playerName,
                      p.planName,
                      '${p.amount.toStringAsFixed(0)} JD',
                      p.paymentMethod,
                      DateFormat('MMM d').format(p.date),
                    ];
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(color: bg),
                      children: cells
                          .map((c) => pw.Padding(
                                padding: const pw.EdgeInsets.symmetric(
                                    vertical: 4, horizontal: 4),
                                child: pw.Text(c,
                                    style: ar(size: 8.5),
                                    textDirection: pw.TextDirection.rtl,
                                    textAlign: pw.TextAlign.center),
                              ))
                          .toList(),
                    );
                  }),
                ],
              ),
            ),
            pw.SizedBox(height: 20),
          ],
          if (monthExpenses.isNotEmpty) ...[
            arTxt('المصروفات — $periodTitle',
                size: 11, bold: true, color: PdfColors.grey600),
            pw.SizedBox(height: 8),
            pw.Directionality(
              textDirection: pw.TextDirection.rtl,
              child: pw.Table.fromTextArray(
                headers: ['التاريخ', 'المبلغ', 'الوصف', 'الفئة'],
                data: monthExpenses.map((e) {
                  final ts = e['date'];
                  DateTime? d;
                  try {
                    d = (ts as dynamic).toDate() as DateTime;
                  } catch (_) {}
                  return [
                    d != null ? DateFormat('MMM d').format(d) : '-',
                    '${((e['amount'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)} JD',
                    e['description'] ?? '',
                    e['category'] ?? 'Other',
                  ];
                }).toList(),
                headerStyle: pw.TextStyle(
                    font: arabicFontBold,
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 9,
                    color: PdfColors.white),
                headerDecoration:
                    const pw.BoxDecoration(color: PdfColors.red700),
                cellStyle: pw.TextStyle(font: arabicFont, fontSize: 9),
                cellHeight: 20,
              ),
            ),
            pw.SizedBox(height: 20),
          ],
          arTxt('حالة مدفوعات اللاعبين',
              size: 11, bold: true, color: PdfColors.grey600),
          pw.SizedBox(height: 8),
          pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Table.fromTextArray(
              // RTL order: first column appears on the RIGHT
              headers: ['الاسم', 'الهاتف', 'الخطة', 'كلمة المرور', 'الإجمالي', 'المدفوع', 'المتبقي', 'نهاية الاشتراك', 'البريد'],
              data: players.map((p) {
                final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
                final endStr = p.subscriptionEnd != null
                    ? DateFormat('dd/MM/yyyy').format(p.subscriptionEnd!)
                    : '-';
                return [
                  name.isEmpty ? p.email : name,
                  p.phone ?? '-',
                  p.subscriptionPlan ?? '-',
                  tempPasswords[p.uid] ?? '-',
                  '${(p.totalAmount ?? 0).toStringAsFixed(0)} JD',
                  '${(p.amountPaid ?? 0).toStringAsFixed(0)} JD',
                  '${(p.amountRemaining ?? 0).toStringAsFixed(0)} JD',
                  endStr,
                  p.email,
                ];
              }).toList(),
              headerStyle: pw.TextStyle(font: arabicFontBold, fontWeight: pw.FontWeight.bold, fontSize: 7, color: PdfColors.white),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey800),
              cellStyle: pw.TextStyle(font: arabicFont, fontSize: 7),
              cellHeight: 20,
              columnWidths: {
                0: const pw.FlexColumnWidth(2.0), // الاسم
                1: const pw.FlexColumnWidth(1.5), // الهاتف
                2: const pw.FlexColumnWidth(1.5), // الخطة
                3: const pw.FlexColumnWidth(1.5), // كلمة المرور
                4: const pw.FlexColumnWidth(), // الإجمالي
                5: const pw.FlexColumnWidth(), // المدفوع
                6: const pw.FlexColumnWidth(), // المتبقي
                7: const pw.FlexColumnWidth(1.5), // نهاية الاشتراك
                8: const pw.FlexColumnWidth(2.5), // البريد
              },
            ),
          ),
          pw.SizedBox(height: 24),
          pw.Divider(),
          pw.Text(
            'Generated by NEXUS on ${DateFormat('MMM d, yyyy HH:mm').format(DateTime.now())}',
            style: pw.TextStyle(font: arabicFont, fontSize: 8, color: PdfColors.grey500),
          ),
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _pdfStatBox(String label, String value, PdfColor color,
      {pw.Font? font}) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(10),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: color),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(value,
                textDirection: pw.TextDirection.ltr,
                style: pw.TextStyle(
                    font: font,
                    fontSize: 14,
                    fontWeight: pw.FontWeight.bold,
                    color: color)),
            pw.SizedBox(height: 2),
            pw.Text(label,
                textDirection: pw.TextDirection.rtl,
                style: pw.TextStyle(
                    font: font,
                    fontSize: 9,
                    color: PdfColors.grey600)),
          ],
        ),
      ),
    );
  }

  /// Human-readable label for export (CSV / display).
  static String _paymentTypeLabel(String type) {
    switch (type) {
      case 'renewal':       return 'تجديد';
      case 'subscription':  return 'اشتراك';
      case 'payment_update':return 'تعديل دفع';
      default:              return type;
    }
  }

  /// Returns the background PdfColor for a given payment type.
  static PdfColor _paymentTypePdfColor(String type) {
    switch (type) {
      case 'renewal':
        return PdfColors.green100;
      case 'subscription':
        return PdfColors.blue50;
      case 'payment_update':
        return PdfColors.orange50;
      default:
        return PdfColors.white;
    }
  }

  /// Small colored chip used in the PDF legend.
  static pw.Widget _pdfLegendChip(String label, PdfColor color,
      {pw.Font? font}) {
    return pw.Row(children: [
      pw.Container(
        width: 10,
        height: 10,
        decoration: pw.BoxDecoration(
          color: color,
          border: pw.Border.all(color: PdfColors.grey400, width: 0.5),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(2)),
        ),
      ),
      pw.SizedBox(width: 3),
      pw.Text(label,
          textDirection: pw.TextDirection.rtl,
          style: pw.TextStyle(
              font: font, fontSize: 7, color: PdfColors.grey600)),
    ]);
  }

  // ── Static helpers ────────────────────────────────────────────────────────

  static List<_MonthStat> _computeMonthly(
      List<PaymentRecord> payments, DateTime now) {
    return List.generate(6, (i) {
      final month = DateTime(now.year, now.month - (5 - i));
      final total = payments
          .where((p) =>
              p.date.year == month.year && p.date.month == month.month)
          .fold(0.0, (s, p) => s + p.amount);
      return _MonthStat(month: month, amount: total);
    });
  }

  static List<_MonthStat> _computeMonthlyExpenses(
      List<Map<String, dynamic>> expenses, DateTime now) {
    return List.generate(6, (i) {
      final month = DateTime(now.year, now.month - (5 - i));
      double total = 0;
      for (var e in expenses) {
        final ts = e['date'];
        DateTime? d;
        try { d = (ts as dynamic).toDate() as DateTime; } catch (_) {}
        if (d != null && d.year == month.year && d.month == month.month) {
          total += (e['amount'] as num?)?.toDouble() ?? 0;
        }
      }
      return _MonthStat(month: month, amount: total);
    });
  }

  /// Returns 7 daily revenue totals for the current week (index 0 = 6 days ago, 6 = today)
  static List<double> _computeWeekly(List<PaymentRecord> payments, DateTime now) {
    return List.generate(7, (i) {
      final day = now.subtract(Duration(days: 6 - i));
      return payments
          .where((p) =>
              p.date.year == day.year &&
              p.date.month == day.month &&
              p.date.day == day.day)
          .fold(0.0, (s, p) => s + p.amount);
    });
  }

  /// Returns 7 daily expense totals for the current week
  static List<double> _computeWeeklyExpenses(
      List<Map<String, dynamic>> expenses, DateTime now) {
    return List.generate(7, (i) {
      final day = now.subtract(Duration(days: 6 - i));
      double total = 0;
      for (var e in expenses) {
        final ts = e['date'];
        DateTime? d;
        try { d = (ts as dynamic).toDate() as DateTime; } catch (_) {}
        if (d != null &&
            d.year == day.year &&
            d.month == day.month &&
            d.day == day.day) {
          total += (e['amount'] as num?)?.toDouble() ?? 0;
        }
      }
      return total;
    });
  }

  /// Arabic short day names
  static const _arDays = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
  static String _arabicDay(DateTime d) => _arDays[d.weekday % 7];

  static String _monthLabel(DateTime d) {
    final months = L.isAr
        ? const ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
                 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر']
        : const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[d.month - 1];
  }

  /// Localized display label for a stored (English) expense category.
  static String _catLabel(String cat) {
    switch (cat.toLowerCase()) {
      case 'salary':      return L.t('Salary', 'رواتب');
      case 'rent':        return L.t('Rent', 'إيجار');
      case 'electricity': return L.t('Electricity', 'كهرباء');
      case 'maintenance': return L.t('Maintenance', 'صيانة');
      case 'equipment':   return L.t('Equipment', 'معدات');
      case 'other':       return L.t('Other', 'أخرى');
      default:            return cat;
    }
  }

  static String _catIcon(String cat) {
    switch (cat.toLowerCase()) {
      case 'salary':
        return '💼';
      case 'rent':
        return '🏢';
      case 'electricity':
        return '⚡';
      case 'maintenance':
        return '🔧';
      case 'equipment':
        return '🏋️';
      default:
        return '💸';
    }
  }

  static Color _catColor(String cat) {
    switch (cat.toLowerCase()) {
      case 'salary':
        return Ax.blue;
      case 'rent':
        return Ax.orange;
      case 'electricity':
        return Ax.warnBg;
      case 'maintenance':
        return const Color(0xFFFF6B6B);
      case 'equipment':
        return Ax.blue;
      default:
        return Ax.orange;
    }
  }
}

// ─── Add Expense Sheet ────────────────────────────────────────────────────────

class _AddExpenseSheet extends StatefulWidget {
  final String gymId;
  final String adminUid;
  final AdminRepository repo;
  final VoidCallback onAdded;

  const _AddExpenseSheet({
    required this.gymId,
    required this.adminUid,
    required this.repo,
    required this.onAdded,
  });

  @override
  State<_AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<_AddExpenseSheet> {
  final _amountCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _category = 'Salary';
  DateTime _date = DateTime.now();
  bool _saving = false;

  final _categories = [
    'Salary', 'Rent', 'Electricity', 'Maintenance', 'Equipment', 'Other'
  ];

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(L.t('Enter a valid amount', 'أدخل مبلغًا صحيحًا'))));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.repo.addExpense(
        gymId: widget.gymId,
        category: _category,
        description: _descCtrl.text.trim(),
        amount: amount,
        date: _date,
        addedByUid: widget.adminUid,
      );
      widget.onAdded();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Expense added ✅')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      builder: (ctx, child) => Theme(data: ThemeData.light(), child: child!),
    );
    if (picked != null) setState(() => _date = picked);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
      // Bottom = keyboard height + Android nav-bar height + margin, so the
      // submit button always sits above the system buttons.
      padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).viewPadding.bottom +
              3.h),
      decoration: BoxDecoration(
        color: Colors.white,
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
                    color: Ax.fill,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Text(L.t('Add Expense', 'إضافة مصروف'),
                style: TextStyle(
                    color: Ax.ink,
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800)),
            SizedBox(height: 3.h),
            Text(L.t('CATEGORY', 'الفئة'),
                style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                    letterSpacing: 0.4)),
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: _categories.map((c) {
                final sel = _category == c;
                return GestureDetector(
                  onTap: () => setState(() => _category = c),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 4.5.w, vertical: 1.5.h),
                    decoration: BoxDecoration(
                      color: sel
                          ? Ax.orange
                          : Ax.fill,
                      borderRadius: BorderRadius.circular(5.w),
                      border: Border.all(
                          color: sel
                              ? Ax.orange
                              : Ax.line),
                    ),
                    child: Text(_AdminFinanceViewState._catLabel(c),
                        style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: sel ? Ax.ink : Ax.muted)),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: 2.h),
            _field(_amountCtrl, L.t('Amount (JD)', 'المبلغ (دينار)'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true)),
            SizedBox(height: 2.h),
            _field(_descCtrl, L.t('Description (optional)', 'الوصف (اختياري)')),
            SizedBox(height: 2.h),
            GestureDetector(
              onTap: _pickDate,
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(
                    horizontal: 4.w, vertical: 2.h),
                decoration: BoxDecoration(
                  color: Ax.fill,
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
                child: Row(
                  children: [
                    Icon(Icons.calendar_today_rounded,
                        color: Ax.muted, size: 18.sp),
                    SizedBox(width: 2.w),
                    Text(
                      DateFormat('MMM d, yyyy').format(_date),
                      style: TextStyle(
                          color: Ax.ink, fontSize: 16.sp),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: 4.h),
            SizedBox(
              width: double.infinity,
              height: 7.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Ax.orange,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w)),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Ax.ink)
                    : Text(L.t('Add Expense', 'إضافة مصروف'),
                        style: TextStyle(
                            color: Ax.ink,
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label,
      {TextInputType keyboardType = TextInputType.text}) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: TextStyle(color: Ax.ink, fontSize: 16.sp),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: Ax.muted, fontSize: 13.sp),
        filled: true,
        fillColor: Ax.fill,
        contentPadding:
            EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2.5.w),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

// ─── Add Payment Sheet ────────────────────────────────────────────────────────

class _AddPaymentSheet extends StatefulWidget {
  final UserModel player;
  final String gymId;
  final String adminUid;
  final AdminRepository repo;
  final VoidCallback onAdded;

  const _AddPaymentSheet({
    required this.player,
    required this.gymId,
    required this.adminUid,
    required this.repo,
    required this.onAdded,
  });

  @override
  State<_AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends State<_AddPaymentSheet> {
  final _amountCtrl = TextEditingController();
  String _paymentMethod = 'Cash';
  bool _saving = false;

  final _methods = ['Cash', 'Card', 'Transfer'];

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amountCtrl.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أدخل مبلغاً صحيحاً')));
      return;
    }
    setState(() => _saving = true);
    try {
      final p = widget.player;
      await widget.repo.addPaymentRecord(
        playerUid: p.uid,
        gymId: widget.gymId,
        playerName: '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim(),
        amount: amount,
        planName: p.subscriptionPlan ?? 'Subscription',
        paymentMethod: _paymentMethod,
        registeredByUid: widget.adminUid,
        currentAmountPaid: p.amountPaid ?? 0.0,
        totalAmount: p.totalAmount ?? 0.0,
      );
      widget.onAdded();
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('تم تسجيل الدفعة ✅')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('خطأ: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
    final total = p.totalAmount ?? 0.0;
    final paid = p.amountPaid ?? 0.0;
    final remaining = p.amountRemaining ?? 0.0;

    return Container(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      // Bottom = keyboard height + Android nav-bar height + margin, so the
      // submit button always sits above the system buttons.
      padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).viewPadding.bottom +
              3.h),
      decoration: BoxDecoration(
        color: Colors.white,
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
                    color: Ax.fill,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Text('تسجيل دفعة',
                style: TextStyle(
                    color: Ax.ink,
                    fontSize: 20.sp,
                    fontWeight: FontWeight.w800)),
            SizedBox(height: 0.5.h),
            Text(name.isEmpty ? p.email : name,
                style: TextStyle(color: Ax.muted, fontSize: 14.sp)),
            SizedBox(height: 2.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
              decoration: BoxDecoration(
                color: Ax.fill,
                borderRadius: BorderRadius.circular(2.5.w),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _statChip('الإجمالي', '${total.toStringAsFixed(0)} JD',
                      Ax.muted),
                  _statChip('المدفوع', '${paid.toStringAsFixed(0)} JD',
                      Ax.good),
                  _statChip('الباقي', '${remaining.toStringAsFixed(0)} JD',
                      Ax.danger),
                ],
              ),
            ),
            SizedBox(height: 2.h),
            Text('طريقة الدفع',
                style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.muted,
                    letterSpacing: 0.4)),
            SizedBox(height: 1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: _methods.map((m) {
                final sel = _paymentMethod == m;
                return GestureDetector(
                  onTap: () => setState(() => _paymentMethod = m),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 3.5.w, vertical: 1.h),
                    decoration: BoxDecoration(
                      color: sel
                          ? Ax.good
                          : Ax.fill,
                      borderRadius: BorderRadius.circular(5.w),
                      border: Border.all(
                          color: sel
                              ? Ax.good
                              : Ax.line),
                    ),
                    child: Text(
                        {
                          'Cash': L.t('Cash', 'كاش'),
                          'Card': L.t('Card', 'بطاقة'),
                          'Transfer': L.t('Transfer', 'حوالة'),
                        }[m] ?? m,
                        style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w700,
                            color: sel ? Ax.ink : Ax.muted)),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: 2.h),
            TextField(
              controller: _amountCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(color: Ax.ink, fontSize: 16.sp),
              decoration: InputDecoration(
                labelText: 'المبلغ (JD)',
                labelStyle: TextStyle(color: Ax.muted, fontSize: 13.sp),
                filled: true,
                fillColor: Ax.fill,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.5.h),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(2.5.w),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 3.h),
            SizedBox(
              width: double.infinity,
              height: 6.h,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Ax.good,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w)),
                ),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const CircularProgressIndicator(color: Ax.ink)
                    : Text('تسجيل الدفعة',
                        style: TextStyle(
                            color: Ax.ink,
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statChip(String label, String value, Color color) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                color: color, fontSize: 16.sp, fontWeight: FontWeight.w800)),
        SizedBox(height: 0.3.h),
        Text(label,
            style: TextStyle(color: Ax.muted, fontSize: 13.sp)),
      ],
    );
  }
}

// ─── Data helpers ─────────────────────────────────────────────────────────────

class _MonthStat {
  final DateTime month;
  final double amount;
  const _MonthStat({required this.month, required this.amount});
}