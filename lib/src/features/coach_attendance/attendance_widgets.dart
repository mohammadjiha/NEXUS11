import 'package:flutter/material.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import 'coach_attendance_data.dart';

/// A small coloured label.
class AttendanceChip extends StatelessWidget {
  const AttendanceChip(this.label, this.color, {super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5.sp,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

/// One labelled number in a row of totals.
class AttendanceStat extends StatelessWidget {
  const AttendanceStat(this.label, this.value, {super.key, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        decoration: Hp.card,
        padding: EdgeInsets.symmetric(vertical: 1.2.h, horizontal: 1.w),
        child: Column(
          children: [
            Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w900,
                color: color ?? Hp.ink,
              ),
            ),
            SizedBox(height: 0.2.h),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.sp, color: Hp.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// A day: its shifts, presence periods with breaks, and the totals.
/// [onCorrectPeriod] / [onApproveOvertime] appear only for the owner/admin.
class AttendanceDayCard extends StatelessWidget {
  const AttendanceDayCard({
    super.key,
    required this.day,
    this.title,
    this.onTap,
    this.onCorrectPeriod,
    this.onApproveOvertime,
  });

  final AttendanceDay day;
  final String? title;
  final VoidCallback? onTap;
  final void Function(AttendancePeriod p)? onCorrectPeriod;
  final VoidCallback? onApproveOvertime;

  @override
  Widget build(BuildContext context) {
    final (label, color) = dayStatusLabel(day.status);
    final d = DateTime.tryParse(day.dateKey);
    final heading =
        title ??
        (d == null
            ? day.dateKey
            : '${weekdayName(d.weekday)} ${d.day}/${d.month}');
    final lines = <(String, Color)>[];
    for (final s in day.shifts) {
      final extra = [
        if (s.lateMin > 0) L.t('${s.lateMin} min late', 'متأخر ${s.lateMin} د'),
        if (s.earlyLeaveMin > 0)
          L.t(
            'left ${s.earlyLeaveMin} min early',
            'غادر قبل بـ ${s.earlyLeaveMin} د',
          ),
      ];
      lines.add((
        L.t('Shift ${s.label}', 'الدوام ${s.label}') +
            (extra.isEmpty ? '' : ' · ${extra.join(' · ')}'),
        extra.isEmpty ? Hp.muted : Hp.warn,
      ));
    }
    if (day.shifts.isEmpty) {
      lines.add((L.t('No shift this day', 'ما في دوام هاليوم'), Hp.muted));
    }

    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        child: InkWell(
          borderRadius: BorderRadius.circular(4.w),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(3.6.w),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        heading,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                    ),
                    if (day.corrected) ...[
                      AttendanceChip(L.t('Corrected', 'مصحّح'), Hp.inkSoft),
                      SizedBox(width: 1.5.w),
                    ],
                    AttendanceChip(label, color),
                  ],
                ),
                for (final (t, c) in lines) ...[
                  SizedBox(height: 0.4.h),
                  Text(
                    t,
                    style: TextStyle(fontSize: 12.sp, color: c),
                  ),
                ],
                SizedBox(height: 0.8.h),
                for (var i = 0; i < day.periods.length; i++)
                  _PeriodLine(
                    index: i + 1,
                    p: day.periods[i],
                    onCorrect: onCorrectPeriod == null
                        ? null
                        : () => onCorrectPeriod!(day.periods[i]),
                  ),
                if (day.periods.isNotEmpty) ...[
                  SizedBox(height: 0.6.h),
                  Wrap(
                    spacing: 3.w,
                    runSpacing: 0.4.h,
                    children: [
                      _kv(
                        L.t('Present', 'الوجود الفعلي'),
                        formatMinutes(day.presenceMin),
                      ),
                      _kv(
                        L.t('Credited', 'المعتمد'),
                        formatMinutes(day.creditedMin),
                      ),
                      if (day.breakMin > 0)
                        _kv(
                          L.t('Away', 'خروج مؤقت'),
                          formatMinutes(day.breakMin),
                        ),
                      if (day.outsideShiftMin > 0)
                        _kv(
                          L.t('Outside shift', 'خارج الدوام'),
                          formatMinutes(day.outsideShiftMin),
                        ),
                      if (day.overtimeCountedMin > 0)
                        _kv(
                          L.t('Overtime', 'إضافي معتمد'),
                          formatMinutes(day.overtimeCountedMin),
                        ),
                      if (day.unverifiedMin > 0)
                        _kv(
                          L.t('Unverified', 'غير متحقق'),
                          formatMinutes(day.unverifiedMin),
                        ),
                    ],
                  ),
                ],
                if (onApproveOvertime != null && day.overtimeCandidateMin > 0)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: onApproveOvertime,
                      child: Text(
                        L.t('Approve overtime', 'اعتماد ساعات إضافية'),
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

  Widget _kv(String k, String v) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$k: ',
          style: TextStyle(color: Hp.muted, fontSize: 12.sp),
        ),
        TextSpan(
          text: v,
          style: TextStyle(
            color: Hp.ink,
            fontSize: 12.sp,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class _PeriodLine extends StatelessWidget {
  const _PeriodLine({required this.index, required this.p, this.onCorrect});
  final int index;
  final AttendancePeriod p;
  final VoidCallback? onCorrect;

  @override
  Widget build(BuildContext context) {
    final end = p.open
        ? L.t('now', 'لهلأ')
        : formatMs(p.end) + (p.estimated ? L.t(' (est.)', ' (تقديري)') : '');
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.3.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${L.t('Period $index: ', 'الفترة $index: ')}${formatMs(p.start)} → $end',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.inkSoft,
                  ),
                ),
                for (final (from, to) in p.breaks)
                  Text(
                    L.t(
                      '  Out ${formatMs(from)} → ${to == null ? 'now' : formatMs(to)}',
                      '  طلع ${formatMs(from)} ورجع ${to == null ? '—' : formatMs(to)}',
                    ),
                    style: TextStyle(fontSize: 11.5.sp, color: Hp.warn),
                  ),
              ],
            ),
          ),
          if (onCorrect != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: L.t('Correct', 'تصحيح'),
              onPressed: onCorrect,
              icon: const Icon(Icons.edit_note_rounded, color: Hp.muted),
            ),
        ],
      ),
    );
  }
}
