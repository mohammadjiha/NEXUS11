part of '../admin_finance_view.dart';

extension _Export on _AdminFinanceViewState {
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
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            Text(L.t('Export Report', 'تصدير التقرير'),
                style: TextStyle(
                    color: Hp.ink,
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800)),
            SizedBox(height: 0.5.h),
            Text(L.t('Period: $periodTitle', 'الفترة: $periodTitle'),
                style: TextStyle(color: Hp.muted, fontSize: 12.5.sp)),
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
                        color: Hp.orange.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                            color: Hp.orange.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        children: [
                          AppGlyph.emoji('📄', size: 22.sp),
                          SizedBox(height: 0.5.h),
                          Text('PDF',
                              style: TextStyle(
                                  color: Hp.orangeText,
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
                        color: Hp.good.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                            color: Hp.good.withValues(alpha: 0.4)),
                      ),
                      child: Column(
                        children: [
                          AppGlyph.emoji('📊', size: 22.sp),
                          SizedBox(height: 0.5.h),
                          Text(L.t('Excel (CSV)', 'إكسل (CSV)'),
                              style: TextStyle(
                                  color: Hp.goodText,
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
    buf.writeln('Owed by players (all periods),${pending.toStringAsFixed(2)} JD');
    buf.writeln();

    // ── Payments ─────────────────────────────────────────────────────────────
    buf.writeln('Payments (${filteredPayments.length})');
    buf.writeln('Date,Player,Plan,Amount (JD),Method,Type');
    for (final p in filteredPayments) {
      final typeLbl = _AdminFinanceViewState._paymentTypeLabel(p.type);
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
    buf.writeln('Name,Email,Phone,Plan,Total (JD),Paid (JD),Remaining (JD),Subscription End');
    for (final p in players) {
      final name = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
      final end = p.subscriptionEnd != null
          ? DateFormat('yyyy-MM-dd').format(p.subscriptionEnd!)
          : '';
      buf.writeln(
          '"$name",'
          '"${p.email}",'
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
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, name: 'NEXUS_Finance_$safeTitle.csv', mimeType: 'text/csv')],
          subject: 'NEXUS Finance — $periodTitle',
        ),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(L.t('Export failed: $e', 'خطأ في التصدير: $e'))));
      }
    }
  }
}
