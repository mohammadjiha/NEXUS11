part of '../admin_finance_view.dart';

extension _RevenueTab on _AdminFinanceViewState {
  Widget _buildRevenueTab(
    List<PaymentRecord> payments,
    List<UserModel> players,
    List<_MonthStat> monthlyRevenue,
    List<_MonthStat> monthlyExpenses,
    List<Map<String, dynamic>> expenses,
    DateTime now,
  ) {
    // Use the global filter range
    final (filterFrom, filterTo) = _pFilter.range(now, _customFrom, _customTo);
    // A 0 JD row (a renewal with nothing paid yet, a price-only adjustment)
    // changes no total — it stays in the ledger, not in this list.
    final allFiltered = payments
        .where((p) =>
            p.amount != 0 &&
            !p.date.isBefore(filterFrom) && !p.date.isAfter(filterTo))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    // Revenue by plan — for the SAME period as everything else on screen.
    // It used to add up every payment since the gym opened, so «اليوم» showed
    // 0 JD on top and 95 / 30 / 30 JD by plan underneath.
    final planMap = <String, double>{};
    for (var p in allFiltered) {
      planMap[p.planName] = (planMap[p.planName] ?? 0) + p.amount;
    }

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
    final dailyRevenue  = _AdminFinanceViewState._computeWeekly(payments, now);
    final dailyExpenses = _AdminFinanceViewState._computeWeeklyExpenses(expenses, now);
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
                  child: _buildWeekBar(_AdminFinanceViewState._arabicDay(day), rRatio, eRatio, rev, exp, isNow: isToday),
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
                  final pct = planTotal <= 0
                      ? 0.0
                      : (e.value / planTotal * 100).clamp(0.0, 100.0);
                  return _buildPlanRow(e.key, e.value, pct);
                }),
                _moreRow(_plansShown, planMap.length, () => _rebuild(() => _plansShown += _AdminFinanceViewState._step)),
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
                      style: TextStyle(color: Hp.muted, fontSize: 13.sp)),
                )
              else
                ...byDay.entries.map((entry) =>
                    _buildDayGroup(entry.key, entry.value)),
              if (hasMore)
                _moreRow(_visibleCount, allFiltered.length, () => _rebuild(() => _visibleCount += _AdminFinanceViewState._step)),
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
                _moreRow(_expiringShown, expiring.length, () => _rebuild(() => _expiringShown += _AdminFinanceViewState._step)),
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
          _legendDot(Hp.good, L.t('Revenue', 'الإيرادات')),
          SizedBox(width: 3.w),
          _legendDot(Hp.orange, L.t('Expenses', 'المصاريف')),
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
                color: Hp.muted,
                fontWeight: FontWeight.w600)),
      ],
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
            '${_money(revAmount)} JD',
            style: TextStyle(
              fontSize: 12.5.sp,
              color: Hp.goodText.withValues(alpha: isNow ? 1.0 : 0.6),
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
                      ? Hp.fill
                      : isNow
                          ? Hp.good
                          : Hp.good.withValues(alpha: 0.5),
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
                      ? Hp.fill
                      : isNow
                          ? Hp.orange
                          : Hp.orange.withValues(alpha: 0.5),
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
            color: isNow ? Hp.ink : Hp.muted,
          ),
        ),
        if (isNow)
          Container(
            margin: EdgeInsets.only(top: 0.5.h),
            width: 2.5.w,
            height: 2.5.w,
            decoration: const BoxDecoration(
              color: Hp.good,
              shape: BoxShape.circle,
            ),
          ),
      ],
    );
  }

  Widget _buildPlanRow(String plan, double amount, double pct) {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(plan,
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink)),
              Row(
                children: [
                  Text('${pct.toStringAsFixed(0)}%',
                      style: TextStyle(
                          fontSize: 13.sp, color: Hp.muted)),
                  SizedBox(width: 2.w),
                  Text('${_money(amount)} JD',
                      style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.goodText)),
                ],
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          ClipRRect(
            borderRadius: BorderRadius.circular(1.w),
            child: LinearProgressIndicator(
              value: pct / 100,
              backgroundColor: Hp.fill,
              valueColor:
                  const AlwaysStoppedAnimation(Hp.goodText),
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
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.w),
          border: Border.all(color: Hp.line),
        ),
        child: Row(
          children: [
            AppGlyph(PhosphorIconsDuotone.calendarBlank,
                color: Hp.goodText, size: 15.sp),
            SizedBox(width: 3.w),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: TextStyle(fontSize: 12.5.sp, color: Hp.muted)),
              Text(value,
                  style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.inkSoft)),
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
    } else if (dayDate == yday) {
      dayLabel = L.t('Yesterday', 'أمس');
    } else {
      dayLabel = DateFormat('EEE, d MMM yyyy').format(date);
    }

    final dayTotal = dayPayments.fold(0.0, (s, p) => s + p.amount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Day header
        Container(
          margin: EdgeInsets.only(top: 1.h),
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.8.h),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(
              top: BorderSide(color: Hp.line),
              bottom: BorderSide(color: Hp.line),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(dayLabel,
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.muted)),
              Text('${_money(dayTotal)} JD',
                  style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.goodText)),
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
      decoration: const BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Hp.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Container(
            width: 12.w,
            height: 12.w,
            decoration: BoxDecoration(
              color: Hp.good.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.money,
                color: Hp.goodText, size: 16.sp),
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
                        color: Hp.ink)),
                SizedBox(height: 0.2.h),
                Text(
                  '${p.planName} · ${p.paymentMethod}',
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // An 'adjustment' that corrected the paid figure down is
              // negative — shown as such, not as "+-20".
              Text('${p.amount < 0 ? '−' : '+'}${_money(p.amount.abs())} JD',
                  style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w800,
                      color: p.amount < 0 ? Hp.orangeText : Hp.goodText)),
              SizedBox(height: 0.2.h),
              Text(DateFormat('MMM d').format(p.date),
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.faint)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExpiringRow(
      String name, int days, double remaining, String? phone) {
    final color = days <= 2
        ? Hp.danger
        : days <= 5
            ? Hp.orange
            : Hp.warnBg;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      decoration: const BoxDecoration(
        border: Border(
            top: BorderSide(
                color: Hp.line, width: 0.5)),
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
                    color: Hp.ink)),
          ),
          if (remaining > 0)
            Text(
              L.t('${_money(remaining)} JD due', 'مستحق ${_money(remaining)} JD'),
              style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.orangeText),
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
}
