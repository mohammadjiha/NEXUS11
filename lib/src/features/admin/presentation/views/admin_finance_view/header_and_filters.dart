part of '../admin_finance_view.dart';

extension _HeaderAndFilters on _AdminFinanceViewState {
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
                  color: Hp.ink,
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
                color: Hp.good.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(3.w),
                border: Border.all(
                    color: Hp.good.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  AppGlyph(PhosphorIconsDuotone.filePdf,
                      color: Hp.goodText, size: 16.sp),
                  SizedBox(width: 2.w),
                  Text(
                    L.t('Export PDF', 'تصدير PDF'),
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.goodText,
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
                onTap: () => _rebuild(() {
                  _pFilter = f;
                  _plansShown = _AdminFinanceViewState._step;
                  _visibleCount = _AdminFinanceViewState._step;
                  _expiringShown = _AdminFinanceViewState._step;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  margin: EdgeInsets.only(right: 2.w),
                  padding: EdgeInsets.symmetric(
                      horizontal: 5.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: sel
                        ? Hp.good
                        : Hp.fill,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: sel
                          ? Hp.good
                          : Hp.line,
                    ),
                  ),
                  child: Text(
                    f.label,
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight:
                          sel ? FontWeight.w800 : FontWeight.w500,
                      color: sel ? Hp.ink : Hp.muted,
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
                      primary: Hp.good,
                      surface: Colors.white,
                    ),
                  ),
                  child: child!,
                ),
              );
              if (d != null) _rebuild(() => _customFrom = d);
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
                      primary: Hp.good,
                      surface: Colors.white,
                    ),
                  ),
                  child: child!,
                ),
              );
              if (d != null) _rebuild(() => _customTo = d);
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
      trendColor = Hp.blue;
    } else {
      final pct = ((filteredRevenue - prevRevenue) / prevRevenue * 100).round();
      trendLabel = pct >= 0 ? '▲ +$pct%' : '▼ $pct%';
      trendColor = pct >= 0 ? Hp.good : Hp.orange;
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
        border: Border.all(color: Hp.line, width: 0.5),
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
                      color: Hp.muted,
                      letterSpacing: 0.4,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  Text(
                    '${_money(filteredRevenue)} JD',
                    textDirection: ui.TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 30.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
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
          Divider(color: Hp.line),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              _summaryMini(
                '${_money(filteredExpenses)} JD',
                L.t('EXPENSES', 'المصاريف'),
                Hp.orange,
              ),
              _vDivider(),
              _summaryMini(
                '${_money(filteredProfit)} JD',
                L.t('NET PROFIT', 'صافي الربح'),
                filteredProfit >= 0
                    ? Hp.good
                    : Hp.orange,
              ),
              _vDivider(),
              // Money the players still owe — ALL of it, not just this
              // period's, and money coming IN. It is never subtracted from
              // the profit (that was the old «الصافي الفعلي» tile, which put
              // a gym with no sales today at -1912 JD).
              _summaryMini(
                '${_money(totalPending)} JD',
                L.t('OWED TO YOU', 'المستحقات (لك)'),
                Hp.orange,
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
                color: Hp.muted,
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
      color: Hp.line,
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
          color: Hp.line,
          borderRadius: BorderRadius.circular(3.w),
        ),
        dividerColor: Colors.transparent,
        labelStyle:
            TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w700),
        unselectedLabelStyle:
            TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w600),
        labelColor: Hp.ink,
        unselectedLabelColor: Hp.muted,
        tabs: [
          Tab(text: L.t('Revenue', 'الإيرادات')),
          Tab(text: L.t('Expenses', 'المصاريف')),
          Tab(text: L.t('Players', 'اللاعبون')),
        ],
      ),
    );
  }

  // ── Tab 0: Revenue ───────────────────────────────────────────────────────
}
