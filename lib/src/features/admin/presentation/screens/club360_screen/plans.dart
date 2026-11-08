part of '../club360_screen.dart';

extension _Club360ScreenStatePlans on _Club360ScreenState {
  Widget _plans(Map<String, dynamic> p, int total) {
    final coach = _Club360ScreenState._n(p, 'coach').toInt();
    final self = _Club360ScreenState._n(p, 'self').toInt();
    final none = _Club360ScreenState._n(p, 'none').toInt();
    final sum = coach + self + none;
    Widget seg(int v, Color c) => v == 0
        ? const SizedBox.shrink()
        : Expanded(flex: v, child: Container(height: 1.4.h, color: c));
    Widget legend(String label, int v, Color c) => Padding(
      padding: EdgeInsets.only(bottom: 0.6.h),
      child: Row(
        children: [
          Container(
            width: 2.4.w,
            height: 2.4.w,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(label,
                style: TextStyle(color: Hp.ink, fontSize: 13.sp)),
          ),
          Text(
            sum == 0 ? '$v' : '$v · ${(v * 100 / sum).round()}%',
            style: TextStyle(
              color: Hp.ink,
              fontSize: 13.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sum > 0)
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: Row(
              children: [
                seg(coach, _Club360ScreenState._green),
                seg(self, _Club360ScreenState._blue),
                seg(none, _Club360ScreenState._raised),
              ],
            ),
          ),
        SizedBox(height: 1.2.h),
        legend(L.t('On a coach\'s workout plan', 'على خطة تمرين من المدرب'), coach, _Club360ScreenState._green),
        legend(L.t('On their own plan', 'على خطته الخاصة'), self, _Club360ScreenState._blue),
        legend(L.t('No plan chosen yet', 'ما اختار خطة لسا'), none, _Club360ScreenState._raised),
        SizedBox(height: 0.8.h),
        _line(
          L.t('Coach nutrition plans', 'خطط تغذية من المدرب'),
          total == 0
              ? '${_Club360ScreenState._n(p, 'coachNutrition')}'
              : '${_Club360ScreenState._n(p, 'coachNutrition')} · ${(_Club360ScreenState._n(p, 'coachNutrition') * 100 / total).round()}%',
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                L.t('Sessions logged', 'جلسات مسجّلة'),
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _delta(_Club360ScreenState._n(p, 'sessionsCur'), _Club360ScreenState._n(p, 'sessionsPrev')) ?? const SizedBox.shrink(),
            SizedBox(width: 2.w),
            Text(
              '${_Club360ScreenState._n(p, 'sessionsCur')}',
              style: TextStyle(
                color: Hp.ink,
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _actionLabel(String k) => switch (k) {
    'messages' => L.t('messages', 'رسائل'),
    'planEdits' => L.t('plan edits', 'تعديل خطط'),
    'nutritionEdits' => L.t('nutrition', 'تغذية'),
    'sessions' => L.t('sessions set', 'جلسات محددة'),
    'notes' => L.t('report notes', 'ملاحظات تقارير'),
    'decisions' => L.t('suggestions', 'قرارات اقتراحات'),
    _ => k,
  };

  Widget _coaches(List<Map<String, dynamic>> coaches, String? since,
      int unassigned) {
    if (coaches.isEmpty) {
      return Text(
        L.t('No coaches in this gym.', 'ما في مدربين بهالنادي.'),
        style: TextStyle(color: _Club360ScreenState._muted, fontSize: 12.5.sp),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          since == null
              ? L.t('Coach activity is counted from today on.',
                  'نشاط المدربين بينعدّ من اليوم وطالع.')
              : L.t('Coach activity counted since $since.',
                  'نشاط المدربين بينعدّ من $since.'),
          style: TextStyle(color: _Club360ScreenState._muted, fontSize: 13.sp),
        ),
        SizedBox(height: 1.2.h),
        for (final c in coaches) _coachRow(c),
        if (unassigned > 0)
          Padding(
            padding: EdgeInsets.only(top: 0.4.h),
            child: Text(
              L.t('$unassigned members have no coach assigned',
                  '$unassigned عضو بدون مدرب'),
              style: TextStyle(
                color: _Club360ScreenState._amber,
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _coachRow(Map<String, dynamic> c) {
    final players = _Club360ScreenState._n(c, 'players').toInt();
    final trained = _Club360ScreenState._n(c, 'trainingPlayers').toInt();
    final acts = _Club360ScreenState._deepMap(c['actions']);
    final prev = _Club360ScreenState._deepMap(c['actionsPrev']);
    final total = _Club360ScreenState._actionKeys.fold<num>(0, (s, k) => s + _Club360ScreenState._n(acts, k));
    final prevTotal = _Club360ScreenState._actionKeys.fold<num>(0, (s, k) => s + _Club360ScreenState._n(prev, k));
    final pct = players == 0 ? null : (trained * 100 / players).round();

    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: _Club360ScreenState._raised,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (c['name'] as String?)?.isNotEmpty ?? false
                      ? c['name'] as String
                      : L.t('Coach', 'مدرب'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Hp.ink,
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                L.t('$players players', '$players لاعب'),
                style: TextStyle(color: Hp.inkSoft, fontSize: 12.sp),
              ),
            ],
          ),
          SizedBox(height: 0.6.h),
          Row(
            children: [
              Expanded(
                child: Text(
                  pct == null
                      ? L.t('No players assigned', 'ما عنده لاعبين')
                      : L.t('$trained of $players trained ($pct%) · ${_Club360ScreenState._n(c, 'sessions')} sessions',
                          '$trained من $players تمرّنوا ($pct%) · ${_Club360ScreenState._n(c, 'sessions')} جلسة'),
                  style: TextStyle(
                    color: pct == null
                        ? _Club360ScreenState._muted
                        : pct >= 60
                        ? _Club360ScreenState._green
                        : pct >= 35
                        ? _Club360ScreenState._amber
                        : _Club360ScreenState._red,
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          Row(
            children: [
              Text(
                L.t('$total actions', '$total إجراء'),
                style: TextStyle(
                  color: Hp.ink,
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(width: 2.w),
              _delta(total, prevTotal) ?? const SizedBox.shrink(),
            ],
          ),
          if (total > 0) ...[
            SizedBox(height: 0.6.h),
            Wrap(
              spacing: 1.6.w,
              runSpacing: 0.5.h,
              children: [
                for (final k in _Club360ScreenState._actionKeys)
                  if (_Club360ScreenState._n(acts, k) > 0)
                    Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 2.2.w, vertical: 0.3.h),
                      decoration: BoxDecoration(
                        color: Hp.fill,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${_Club360ScreenState._n(acts, k)} ${_actionLabel(k)}',
                        style: TextStyle(
                          color: Hp.inkSoft,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _salesRow(String label, num orders, num prevOrders, num amount,
      {bool last = false}) {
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
                Text(
                  L.t('${_Club360ScreenState._money(amount)} JD spent by members',
                      '${_Club360ScreenState._money(amount)} د.أ صرفها الأعضاء'),
                  style: TextStyle(color: _Club360ScreenState._muted, fontSize: 13.sp),
                ),
              ],
            ),
          ),
          _delta(orders, prevOrders) ?? const SizedBox.shrink(),
          SizedBox(width: 2.w),
          Text(
            '$orders',
            style: TextStyle(
              color: Hp.ink,
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
