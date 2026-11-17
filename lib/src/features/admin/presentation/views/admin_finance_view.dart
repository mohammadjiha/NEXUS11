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
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/whatsapp_dues_button.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../user/models/user_model.dart';
import '../../data/admin_repository.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

part 'admin_finance_view/expenses_tab.dart';
part 'admin_finance_view/export.dart';
part 'admin_finance_view/finance_sheets.dart';
part 'admin_finance_view/header_and_filters.dart';
part 'admin_finance_view/pdf_report.dart';
part 'admin_finance_view/players_tab.dart';
part 'admin_finance_view/revenue_tab.dart';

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

  /// Returns (from, to) based on now: whole local days, today included —
  /// «أسبوع» is 7 days (today and the 6 before it), not 8.
  (DateTime, DateTime) range(DateTime now, DateTime? customFrom, DateTime? customTo) {
    DateTime dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
    DateTime dayEnd(DateTime d) =>
        DateTime(d.year, d.month, d.day, 23, 59, 59, 999);
    final today = dayStart(now);
    final end   = dayEnd(now);
    DateTime daysBack(int n) => DateTime(now.year, now.month, now.day - (n - 1));
    switch (this) {
      case _PFilter.today:  return (today, end);
      case _PFilter.w1:     return (daysBack(7), end);
      case _PFilter.w2:     return (daysBack(14), end);
      case _PFilter.w3:     return (daysBack(21), end);
      case _PFilter.month:  return (daysBack(30), end);
      case _PFilter.custom:
        return (
          customFrom != null ? dayStart(customFrom) : today,
          customTo != null ? dayEnd(customTo) : end,
        );
    }
  }
}

/// A JD amount as people read it: whole dinars without decimals, anything
/// else to the fils it really is (12.5 used to show as 13, and a column of
/// rounded rows no longer added up to its rounded total).
String _money(double v) {
  final r = (v * 1000).round() / 1000;
  if (r == r.roundToDouble()) return r.toStringAsFixed(0);
  return r.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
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
            style: TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700, color: Hp.blueText),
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
    final prevFrom  = filterFrom.subtract(periodLen + const Duration(milliseconds: 1));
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
        if (ts is Timestamp) eDate = ts.toDate();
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

  /// Human-readable label for export (CSV / display).
  static String _paymentTypeLabel(String type) {
    switch (type) {
      case 'renewal':       return L.t('Renewal', 'تجديد');
      case 'subscription':  return L.t('Subscription', 'اشتراك');
      case 'payment_update':return L.t('Payment update', 'تعديل دفع');
      case 'adjustment':    return L.t('Adjustment', 'تصحيح');
      case 'player_added':  return L.t('New player', 'لاعب جديد');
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
        if (ts is Timestamp) d = ts.toDate();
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
        if (ts is Timestamp) d = ts.toDate();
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
        return Hp.blue;
      case 'rent':
        return Hp.orange;
      case 'electricity':
        return Hp.warnBg;
      case 'maintenance':
        return const Color(0xFFFF6B6B);
      case 'equipment':
        return Hp.blue;
      default:
        return Hp.orange;
    }
  }

  /// Lets the extensions in the part files call [setState].
  void _rebuild(VoidCallback fn) => setState(fn);
}
