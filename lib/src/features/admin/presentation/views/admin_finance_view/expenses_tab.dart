part of '../admin_finance_view.dart';

extension _ExpensesTab on _AdminFinanceViewState {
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
              color: Hp.orange.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(3.w),
              border: Border.all(
                  color: Hp.orange.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppGlyph(PhosphorIconsDuotone.plusCircle,
                    color: Hp.orangeText, size: 16.sp),
                SizedBox(width: 2.w),
                Text(
                  L.t('Add Expense', 'إضافة مصروف'),
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.orangeText,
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
                    _AdminFinanceViewState._catLabel(e.key), e.value, pct, _AdminFinanceViewState._catIcon(e.key), _AdminFinanceViewState._catColor(e.key));
              }).toList(),
            ),
          ),
        SizedBox(height: 1.5.h),
        _sectionCard(
          icon: '🧾',
          title:
              '${L.t('All Expenses', 'كل المصاريف')}${totalExp > 0 ? ' · ${_money(totalExp)} JD' : ''}',
          child: expenses.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(4.w),
                  child: Text(L.t('No expenses recorded.', 'لا توجد مصاريف مسجلة.'),
                      style: TextStyle(
                          color: Hp.muted, fontSize: 12.5.sp)),
                )
              : Column(
                  children: [
                    ...expenses.take(_expensesShown).map((e) => _buildExpenseRow(e, gymId)),
                    _moreRow(_expensesShown, expenses.length, () => _rebuild(() => _expensesShown += _AdminFinanceViewState._step)),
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
      decoration: const BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Hp.line, width: 0.5)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              AppGlyph.emoji(emoji, size: 15.sp),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(cat,
                    style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.ink)),
              ),
              Text('${pct.toStringAsFixed(0)}%',
                  style:
                      TextStyle(fontSize: 12.sp, color: Hp.muted)),
              SizedBox(width: 2.w),
              Text('${_money(amount)} JD',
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
              backgroundColor: Hp.fill,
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
      decoration: const BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Hp.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Text(_AdminFinanceViewState._catIcon(cat), style: TextStyle(fontSize: 18.sp)),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  desc.isNotEmpty ? desc : _AdminFinanceViewState._catLabel(cat),
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink),
                ),
                SizedBox(height: 0.2.h),
                Text(
                  '${_AdminFinanceViewState._catLabel(cat)}${date != null ? ' · ${DateFormat('MMM d').format(date)}' : ''}',
                  style: TextStyle(
                      fontSize: 12.sp,
                      color: Hp.muted),
                ),
              ],
            ),
          ),
          Text(
            '-${_money(amount)} JD',
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: Hp.orangeText,
            ),
          ),
          SizedBox(width: 2.w),
          GestureDetector(
            onTap: () => _deleteExpense(gymId, id),
            child: Container(
              padding: EdgeInsets.all(1.5.w),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: AppGlyph(PhosphorIconsDuotone.trash,
                  color: Hp.muted, size: 12.sp),
            ),
          ),
        ],
      ),
    );
  }

  // ── Tab 2: Players ─────────────────────────────────────────────────────
}
