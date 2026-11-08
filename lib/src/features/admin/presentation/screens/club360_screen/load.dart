part of '../club360_screen.dart';

extension _Club360ScreenStateLoad on _Club360ScreenState {
  Future<Map<String, dynamic>> _load(String gymId, String period,
      {bool force = false}) {
    if (!force && _cache.containsKey(period)) return _cache[period]!;
    final f = ref
        .read(adminRepositoryProvider)
        .club360Stats(gymId, period)
        .then(_Club360ScreenState._deepMap);
    _cache[period] = f;
    return f;
  }

  Widget _message(String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(8.w),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: _Club360ScreenState._muted, fontSize: 14.sp, height: 1.5),
      ),
    ),
  );

  Widget _periodPicker() {
    Widget seg(String key, String label) {
      final on = _period == key;
      return Expanded(
        child: GestureDetector(
          onTap: () => _rebuild(() => _period = key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.symmetric(vertical: 1.1.h),
            decoration: BoxDecoration(
              color: on ? _Club360ScreenState._orange : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: on ? Hp.ink : Hp.inkSoft,
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: _Club360ScreenState._card,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          seg('month', L.t('This month', 'هالشهر')),
          seg('30', L.t('30 days', '30 يوم')),
          seg('90', L.t('90 days', '90 يوم')),
        ],
      ),
    );
  }

  // ── Body ──────────────────────────────────────────────────────────────────
  Widget _body(Map<String, dynamic> d) {
    final win = _Club360ScreenState._deepMap(d['window']);
    final members = _Club360ScreenState._deepMap(d['members']);
    final ren = _Club360ScreenState._deepMap(d['renewals']);
    final money = _Club360ScreenState._deepMap(d['money']);
    final plans = _Club360ScreenState._deepMap(d['plans']);
    final sales = _Club360ScreenState._deepMap(d['sales']);
    final coaches = ((d['coaches'] as List?) ?? const [])
        .map((e) => _Club360ScreenState._deepMap(e))
        .toList();

    final active = _Club360ScreenState._n(members, 'active').toInt();
    final training = _Club360ScreenState._n(members, 'trainingCur').toInt();
    final rate = ren['renewalRate'] as num?;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 6.h),
      children: [
        Text(
          L.t(
            '${win['curStart']} → ${win['curEnd']} · compared with ${win['prevStart']} → ${win['prevEnd']}',
            '${win['curStart']} ← ${win['curEnd']} · مقارنة مع ${win['prevStart']} ← ${win['prevEnd']}',
          ),
          style: TextStyle(color: _Club360ScreenState._muted, fontSize: 13.sp),
        ),
        SizedBox(height: 1.4.h),

        // ── Headline numbers ────────────────────────────────────────────
        Row(
          children: [
            _kpi(
              L.t('Collected (JD)', 'المحصّل (د.أ)'),
              _Club360ScreenState._money(_Club360ScreenState._n(money, 'collectedCur')),
              _Club360ScreenState._n(money, 'collectedCur'),
              _Club360ScreenState._n(money, 'collectedPrev'),
              _Club360ScreenState._green,
            ),
            SizedBox(width: 2.w),
            _kpi(
              L.t('New members', 'أعضاء جداد'),
              '${_Club360ScreenState._n(members, 'newCur')}',
              _Club360ScreenState._n(members, 'newCur'),
              _Club360ScreenState._n(members, 'newPrev'),
              _Club360ScreenState._blue,
            ),
          ],
        ),
        SizedBox(height: 1.h),
        Row(
          children: [
            _kpi(
              L.t('Members who trained', 'أعضاء تمرّنوا'),
              '$training',
              training,
              _Club360ScreenState._n(members, 'trainingPrev'),
              _Club360ScreenState._orange,
              foot: active == 0
                  ? null
                  : L.t('${(training * 100 / active).round()}% of $active active',
                      '${(training * 100 / active).round()}% من $active فعّال'),
            ),
            SizedBox(width: 2.w),
            _kpi(
              L.t('Renewal rate', 'نسبة التجديد'),
              rate == null ? '—' : '${(rate * 100).round()}%',
              null,
              null,
              rate == null
                  ? Hp.ink
                  : rate >= 0.7
                  ? _Club360ScreenState._green
                  : rate >= 0.4
                  ? _Club360ScreenState._amber
                  : _Club360ScreenState._red,
              foot: L.t(
                '${_Club360ScreenState._n(ren, 'renewedCur')} renewed · ${_Club360ScreenState._n(ren, 'lapsedCur')} lapsed',
                '${_Club360ScreenState._n(ren, 'renewedCur')} جدّدوا · ${_Club360ScreenState._n(ren, 'lapsedCur')} ما جدّدوا',
              ),
            ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Money at risk ───────────────────────────────────────────────
        _section(
          L.t('Money at risk', 'فلوس بخطر'),
          PhosphorIconsDuotone.warning,
          _Club360ScreenState._amber,
          Column(
            children: [
              _line(
                L.t('Outstanding dues', 'مبالغ متأخرة'),
                '${_Club360ScreenState._money(_Club360ScreenState._n(money, 'overdueTotal'))} ${L.t('JD', 'د.أ')}',
                sub: L.t('${_Club360ScreenState._n(money, 'overdueCount')} members',
                    '${_Club360ScreenState._n(money, 'overdueCount')} عضو'),
                color: _Club360ScreenState._n(money, 'overdueTotal') > 0 ? _Club360ScreenState._red : Hp.ink,
              ),
              _line(
                L.t('…of which subscription already ended',
                    '…منها اشتراكهم منتهي'),
                '${_Club360ScreenState._money(_Club360ScreenState._n(money, 'overdueExpiredTotal'))} ${L.t('JD', 'د.أ')}',
                sub: L.t('${_Club360ScreenState._n(money, 'overdueExpiredCount')} members',
                    '${_Club360ScreenState._n(money, 'overdueExpiredCount')} عضو'),
                color: _Club360ScreenState._n(money, 'overdueExpiredTotal') > 0 ? _Club360ScreenState._red : Hp.ink,
              ),
              _line(
                L.t('Subscriptions ending in 7 days', 'اشتراكات بتخلص خلال 7 أيام'),
                '${_Club360ScreenState._n(ren, 'endingSoon')}',
                color: _Club360ScreenState._n(ren, 'endingSoon') > 0 ? _Club360ScreenState._amber : Hp.ink,
                last: true,
              ),
            ],
          ),
        ),

        // ── Sign-ups trend ──────────────────────────────────────────────
        _section(
          L.t('Sign-ups · last 12 weeks', 'التسجيل · آخر 12 أسبوع'),
          PhosphorIconsDuotone.trendUp,
          _Club360ScreenState._blue,
          _bars(((members['signupsWeekly'] as List?) ?? const [])
              .map((e) => (e as num).toInt())
              .toList()),
        ),

        // ── Plans ───────────────────────────────────────────────────────
        _section(
          L.t('How the plans are used', 'استخدام الخطط'),
          PhosphorIconsDuotone.barbell,
          _Club360ScreenState._orange,
          _plans(plans, _Club360ScreenState._n(members, 'total').toInt()),
        ),

        // ── Coaches ─────────────────────────────────────────────────────
        _section(
          L.t('Coaches', 'المدربين'),
          PhosphorIconsDuotone.chalkboardTeacher,
          _Club360ScreenState._green,
          _coaches(coaches, d['trackingSince'] as String?,
              (d['unassigned'] as num?)?.toInt() ?? 0),
        ),

        // ── Members' orders ─────────────────────────────────────────────
        _section(
          L.t('What members bought', 'مشتريات الأعضاء'),
          PhosphorIconsDuotone.shoppingBag,
          _Club360ScreenState._blue,
          Column(
            children: [
              _salesRow(
                L.t('Meal orders', 'طلبات الوجبات'),
                _Club360ScreenState._n(sales, 'mealOrdersCur'),
                _Club360ScreenState._n(sales, 'mealOrdersPrev'),
                _Club360ScreenState._n(sales, 'mealAmountCur'),
              ),
              _salesRow(
                L.t('Store orders', 'طلبات المتجر'),
                _Club360ScreenState._n(sales, 'shopOrdersCur'),
                _Club360ScreenState._n(sales, 'shopOrdersPrev'),
                _Club360ScreenState._n(sales, 'shopAmountCur'),
                last: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  /// "+12%" / "−5%" / "new" against the previous period.
  Widget? _delta(num? cur, num? prev) {
    if (cur == null || prev == null) return null;
    if (prev == 0 && cur == 0) return null;
    String text;
    Color c;
    if (prev == 0) {
      text = L.t('new', 'جديد');
      c = _Club360ScreenState._green;
    } else {
      final pct = ((cur - prev) * 100 / prev).round();
      if (pct == 0) {
        text = '0%';
        c = _Club360ScreenState._muted;
      } else {
        text = pct > 0 ? '▲ $pct%' : '▼ ${pct.abs()}%';
        c = pct > 0 ? _Club360ScreenState._green : _Club360ScreenState._red;
      }
    }
    return Text(
      text,
      style: TextStyle(color: c, fontSize: 13.sp, fontWeight: FontWeight.w800),
    );
  }

  Widget _kpi(String label, String value, num? cur, num? prev, Color accent,
      {String? foot}) {
    final delta = _delta(cur, prev);
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: _Club360ScreenState._card,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: _Club360ScreenState._muted,
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 0.6.h),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: TextStyle(
                        color: accent,
                        fontSize: 24.sp,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                if (delta != null) ...[
                  SizedBox(width: 2.w),
                  Padding(
                    padding: EdgeInsets.only(bottom: 0.6.h),
                    child: delta,
                  ),
                ],
              ],
            ),
            if (foot != null)
              Text(
                foot,
                style: TextStyle(color: Hp.inkSoft, fontSize: 12.5.sp),
              ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, DuoIcon icon, Color c, Widget child) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: _Club360ScreenState._card,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph(icon, color: c, size: 16.sp),
              SizedBox(width: 2.w),
              Text(
                title,
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
          child,
        ],
      ),
    );
  }

  Widget _line(String label, String value,
      {String? sub, Color color = Hp.ink, bool last = false}) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 1.2.h),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: Hp.ink,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (sub != null)
                  Text(sub, style: TextStyle(color: _Club360ScreenState._muted, fontSize: 13.sp)),
              ],
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bars(List<int> weeks) {
    if (weeks.isEmpty || weeks.every((w) => w == 0)) {
      return Text(
        L.t('No sign-ups in the last 12 weeks.', 'ما في تسجيل بآخر 12 أسبوع.'),
        style: TextStyle(color: _Club360ScreenState._muted, fontSize: 12.5.sp),
      );
    }
    final max = weeks.reduce((a, b) => a > b ? a : b);
    return Column(
      children: [
        SizedBox(
          height: 14.h,
          // Oldest week on the start side, newest on the end side — in RTL
          // that reads right-to-left, like the rest of the screen.
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < weeks.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 0.6.w),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (weeks[i] > 0)
                          Text(
                            '${weeks[i]}',
                            style: TextStyle(
                              color: Hp.inkSoft,
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        SizedBox(height: 0.3.h),
                        Container(
                          height: max == 0 ? 0 : (10.h * weeks[i] / max),
                          decoration: BoxDecoration(
                            color: i == weeks.length - 1 ? _Club360ScreenState._blue : _Club360ScreenState._raised,
                            borderRadius: BorderRadius.circular(1.w),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: 0.6.h),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(L.t('12 weeks ago', 'قبل 12 أسبوع'),
                style: TextStyle(color: _Club360ScreenState._muted, fontSize: 12.5.sp)),
            Text(L.t('this week', 'هالأسبوع'),
                style: TextStyle(color: _Club360ScreenState._muted, fontSize: 12.5.sp)),
          ],
        ),
      ],
    );
  }
}
