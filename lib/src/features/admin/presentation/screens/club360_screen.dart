import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../auth/data/auth_repository.dart';

/// Club 360 — where the club gains or loses: money, members, renewals, how
/// the plans are used, what each coach does, and what members buy.
///
/// Every figure comes from the club360Stats callable for the chosen period,
/// next to the period before it of the same length.
class Club360Screen extends ConsumerStatefulWidget {
  const Club360Screen({super.key, this.gymId});

  /// Set when the Super Admin opens another gym's numbers; otherwise the
  /// signed-in admin's own gym.
  final String? gymId;

  @override
  ConsumerState<Club360Screen> createState() => _Club360ScreenState();
}

class _Club360ScreenState extends ConsumerState<Club360Screen> {
  // The admin area's own dark palette.
  static const _bg = Color(0xFF0A0A0F);
  static const _card = Color(0xFF1C1C1E);
  static const _raised = Color(0xFF2C2C2E);
  static const _muted = Colors.white54;
  static const _green = Color(0xFF34C759);
  static const _red = Color(0xFFFF453A);
  static const _amber = Color(0xFFFF9500);
  static const _blue = Color(0xFF64A0FF);
  static const _orange = Color(0xFFF97316);

  String _period = 'month';
  final Map<String, Future<Map<String, dynamic>>> _cache = {};

  Future<Map<String, dynamic>> _load(String gymId, String period,
      {bool force = false}) {
    if (!force && _cache.containsKey(period)) return _cache[period]!;
    final f = FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(
          'club360Stats',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
        )
        .call(<String, dynamic>{'gymId': gymId, 'period': period})
        .then((r) => _deepMap(r.data));
    _cache[period] = f;
    return f;
  }

  static Map<String, dynamic> _deepMap(Object? v) =>
      Map<String, dynamic>.from((v as Map?) ?? const {});

  static num _n(Map m, String k) => (m[k] as num?) ?? 0;

  static String _money(num v) {
    final d = v.toDouble();
    if (d >= 10000) return '${(d / 1000).toStringAsFixed(1)}k';
    return d % 1 == 0 ? d.toInt().toString() : d.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final gymId = widget.gymId ?? ref.watch(currentGymIdProvider);
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          'Club 360',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (gymId != null)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () {
                _load(gymId, _period, force: true);
                setState(() {});
              },
            ),
        ],
      ),
      body: gymId == null
          ? _message(L.t('No gym selected', 'ما في نادي محدّد'))
          : Column(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(4.w, 0.6.h, 4.w, 1.2.h),
                  child: _periodPicker(),
                ),
                Expanded(
                  child: FutureBuilder<Map<String, dynamic>>(
                    future: _load(gymId, _period),
                    builder: (context, snap) {
                      if (snap.connectionState != ConnectionState.done) {
                        return const Center(
                          child: CircularProgressIndicator(color: _orange),
                        );
                      }
                      if (snap.hasError || snap.data == null) {
                        return _message(L.t(
                          'Could not load the numbers. Pull to try again.',
                          'تعذّر تحميل الأرقام. جرّب كمان مرة.',
                        ));
                      }
                      return RefreshIndicator(
                        color: _orange,
                        onRefresh: () async {
                          final f = _load(gymId, _period, force: true);
                          setState(() {});
                          await f;
                        },
                        child: _body(snap.data!),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _message(String text) => Center(
    child: Padding(
      padding: EdgeInsets.all(8.w),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: _muted, fontSize: 14.sp, height: 1.5),
      ),
    ),
  );

  Widget _periodPicker() {
    Widget seg(String key, String label) {
      final on = _period == key;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _period = key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.symmetric(vertical: 1.1.h),
            decoration: BoxDecoration(
              color: on ? _orange : Colors.transparent,
              borderRadius: BorderRadius.circular(99),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: on ? const Color(0xFF0B1B3F) : Colors.white70,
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
        color: _card,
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
    final win = _deepMap(d['window']);
    final members = _deepMap(d['members']);
    final ren = _deepMap(d['renewals']);
    final money = _deepMap(d['money']);
    final plans = _deepMap(d['plans']);
    final sales = _deepMap(d['sales']);
    final coaches = ((d['coaches'] as List?) ?? const [])
        .map((e) => _deepMap(e))
        .toList();

    final active = _n(members, 'active').toInt();
    final training = _n(members, 'trainingCur').toInt();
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
          style: TextStyle(color: _muted, fontSize: 11.5.sp),
        ),
        SizedBox(height: 1.4.h),

        // ── Headline numbers ────────────────────────────────────────────
        Row(
          children: [
            _kpi(
              L.t('Collected (JD)', 'المحصّل (د.أ)'),
              _money(_n(money, 'collectedCur')),
              _n(money, 'collectedCur'),
              _n(money, 'collectedPrev'),
              _green,
            ),
            SizedBox(width: 2.w),
            _kpi(
              L.t('New members', 'أعضاء جداد'),
              '${_n(members, 'newCur')}',
              _n(members, 'newCur'),
              _n(members, 'newPrev'),
              _blue,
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
              _n(members, 'trainingPrev'),
              _orange,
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
                  ? Colors.white
                  : rate >= 0.7
                  ? _green
                  : rate >= 0.4
                  ? _amber
                  : _red,
              foot: L.t(
                '${_n(ren, 'renewedCur')} renewed · ${_n(ren, 'lapsedCur')} lapsed',
                '${_n(ren, 'renewedCur')} جدّدوا · ${_n(ren, 'lapsedCur')} ما جدّدوا',
              ),
            ),
          ],
        ),
        SizedBox(height: 2.h),

        // ── Money at risk ───────────────────────────────────────────────
        _section(
          L.t('Money at risk', 'فلوس بخطر'),
          Icons.warning_amber_rounded,
          _amber,
          Column(
            children: [
              _line(
                L.t('Outstanding dues', 'مبالغ متأخرة'),
                '${_money(_n(money, 'overdueTotal'))} ${L.t('JD', 'د.أ')}',
                sub: L.t('${_n(money, 'overdueCount')} members',
                    '${_n(money, 'overdueCount')} عضو'),
                color: _n(money, 'overdueTotal') > 0 ? _red : Colors.white,
              ),
              _line(
                L.t('…of which subscription already ended',
                    '…منها اشتراكهم منتهي'),
                '${_money(_n(money, 'overdueExpiredTotal'))} ${L.t('JD', 'د.أ')}',
                sub: L.t('${_n(money, 'overdueExpiredCount')} members',
                    '${_n(money, 'overdueExpiredCount')} عضو'),
                color: _n(money, 'overdueExpiredTotal') > 0 ? _red : Colors.white,
              ),
              _line(
                L.t('Subscriptions ending in 7 days', 'اشتراكات بتخلص خلال 7 أيام'),
                '${_n(ren, 'endingSoon')}',
                color: _n(ren, 'endingSoon') > 0 ? _amber : Colors.white,
                last: true,
              ),
            ],
          ),
        ),

        // ── Sign-ups trend ──────────────────────────────────────────────
        _section(
          L.t('Sign-ups · last 12 weeks', 'التسجيل · آخر 12 أسبوع'),
          Icons.trending_up_rounded,
          _blue,
          _bars(((members['signupsWeekly'] as List?) ?? const [])
              .map((e) => (e as num).toInt())
              .toList()),
        ),

        // ── Plans ───────────────────────────────────────────────────────
        _section(
          L.t('How the plans are used', 'استخدام الخطط'),
          Icons.fitness_center_rounded,
          _orange,
          _plans(plans, _n(members, 'total').toInt()),
        ),

        // ── Coaches ─────────────────────────────────────────────────────
        _section(
          L.t('Coaches', 'المدربين'),
          Icons.sports_rounded,
          _green,
          _coaches(coaches, d['trackingSince'] as String?,
              (d['unassigned'] as num?)?.toInt() ?? 0),
        ),

        // ── Members' orders ─────────────────────────────────────────────
        _section(
          L.t('What members bought', 'مشتريات الأعضاء'),
          Icons.shopping_bag_rounded,
          _blue,
          Column(
            children: [
              _salesRow(
                L.t('Meal orders', 'طلبات الوجبات'),
                _n(sales, 'mealOrdersCur'),
                _n(sales, 'mealOrdersPrev'),
                _n(sales, 'mealAmountCur'),
              ),
              _salesRow(
                L.t('Store orders', 'طلبات المتجر'),
                _n(sales, 'shopOrdersCur'),
                _n(sales, 'shopOrdersPrev'),
                _n(sales, 'shopAmountCur'),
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
      c = _green;
    } else {
      final pct = ((cur - prev) * 100 / prev).round();
      if (pct == 0) {
        text = '0%';
        c = _muted;
      } else {
        text = pct > 0 ? '▲ $pct%' : '▼ ${pct.abs()}%';
        c = pct > 0 ? _green : _red;
      }
    }
    return Text(
      text,
      style: TextStyle(color: c, fontSize: 11.5.sp, fontWeight: FontWeight.w800),
    );
  }

  Widget _kpi(String label, String value, num? cur, num? prev, Color accent,
      {String? foot}) {
    final delta = _delta(cur, prev);
    return Expanded(
      child: Container(
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(4.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: _muted,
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
                style: TextStyle(color: Colors.white70, fontSize: 11.sp),
              ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, IconData icon, Color c, Widget child) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: c, size: 16.sp),
              SizedBox(width: 2.w),
              Text(
                title,
                style: TextStyle(
                  color: Colors.white,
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
      {String? sub, Color color = Colors.white, bool last = false}) {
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
                    color: Colors.white,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (sub != null)
                  Text(sub, style: TextStyle(color: _muted, fontSize: 11.5.sp)),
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
        style: TextStyle(color: _muted, fontSize: 12.5.sp),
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
                              color: Colors.white70,
                              fontSize: 10.sp,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        SizedBox(height: 0.3.h),
                        Container(
                          height: max == 0 ? 0 : (10.h * weeks[i] / max),
                          decoration: BoxDecoration(
                            color: i == weeks.length - 1 ? _blue : _raised,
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
                style: TextStyle(color: _muted, fontSize: 10.5.sp)),
            Text(L.t('this week', 'هالأسبوع'),
                style: TextStyle(color: _muted, fontSize: 10.5.sp)),
          ],
        ),
      ],
    );
  }

  Widget _plans(Map<String, dynamic> p, int total) {
    final coach = _n(p, 'coach').toInt();
    final self = _n(p, 'self').toInt();
    final none = _n(p, 'none').toInt();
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
                style: TextStyle(color: Colors.white, fontSize: 13.sp)),
          ),
          Text(
            sum == 0 ? '$v' : '$v · ${(v * 100 / sum).round()}%',
            style: TextStyle(
              color: Colors.white,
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
                seg(coach, _green),
                seg(self, _blue),
                seg(none, _raised),
              ],
            ),
          ),
        SizedBox(height: 1.2.h),
        legend(L.t('On a coach\'s workout plan', 'على خطة تمرين من المدرب'), coach, _green),
        legend(L.t('On their own plan', 'على خطته الخاصة'), self, _blue),
        legend(L.t('No plan chosen yet', 'ما اختار خطة لسا'), none, _raised),
        SizedBox(height: 0.8.h),
        _line(
          L.t('Coach nutrition plans', 'خطط تغذية من المدرب'),
          total == 0
              ? '${_n(p, 'coachNutrition')}'
              : '${_n(p, 'coachNutrition')} · ${(_n(p, 'coachNutrition') * 100 / total).round()}%',
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                L.t('Sessions logged', 'جلسات مسجّلة'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            _delta(_n(p, 'sessionsCur'), _n(p, 'sessionsPrev')) ?? const SizedBox.shrink(),
            SizedBox(width: 2.w),
            Text(
              '${_n(p, 'sessionsCur')}',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static const _actionKeys = [
    'messages', 'planEdits', 'nutritionEdits', 'sessions', 'notes', 'decisions',
  ];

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
        style: TextStyle(color: _muted, fontSize: 12.5.sp),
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
          style: TextStyle(color: _muted, fontSize: 11.5.sp),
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
                color: _amber,
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _coachRow(Map<String, dynamic> c) {
    final players = _n(c, 'players').toInt();
    final trained = _n(c, 'trainingPlayers').toInt();
    final acts = _deepMap(c['actions']);
    final prev = _deepMap(c['actionsPrev']);
    final total = _actionKeys.fold<num>(0, (s, k) => s + _n(acts, k));
    final prevTotal = _actionKeys.fold<num>(0, (s, k) => s + _n(prev, k));
    final pct = players == 0 ? null : (trained * 100 / players).round();

    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        color: _raised,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  (c['name'] as String?)?.isNotEmpty == true
                      ? c['name'] as String
                      : L.t('Coach', 'مدرب'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                L.t('$players players', '$players لاعب'),
                style: TextStyle(color: Colors.white70, fontSize: 12.sp),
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
                      : L.t('$trained of $players trained ($pct%) · ${_n(c, 'sessions')} sessions',
                          '$trained من $players تمرّنوا ($pct%) · ${_n(c, 'sessions')} جلسة'),
                  style: TextStyle(
                    color: pct == null
                        ? _muted
                        : pct >= 60
                        ? _green
                        : pct >= 35
                        ? _amber
                        : _red,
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
                  color: Colors.white,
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
                for (final k in _actionKeys)
                  if (_n(acts, k) > 0)
                    Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 2.2.w, vertical: 0.3.h),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${_n(acts, k)} ${_actionLabel(k)}',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 11.sp,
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
                    color: Colors.white,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  L.t('${_money(amount)} JD spent by members',
                      '${_money(amount)} د.أ صرفها الأعضاء'),
                  style: TextStyle(color: _muted, fontSize: 11.5.sp),
                ),
              ],
            ),
          ),
          _delta(orders, prevOrders) ?? const SizedBox.shrink(),
          SizedBox(width: 2.w),
          Text(
            '$orders',
            style: TextStyle(
              color: Colors.white,
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
