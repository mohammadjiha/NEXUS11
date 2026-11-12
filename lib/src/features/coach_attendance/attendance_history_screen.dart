import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../../core/utils/report_error.dart';
import '../../core/widgets/app_snackbar.dart';
import 'attendance_widgets.dart';
import 'coach_attendance_data.dart';

enum AttendanceRange { day, week, month }

/// A coach's attendance record: a day, a week or a month, with totals.
///
/// The coach sees only their own (Firestore rules) and can change nothing.
/// The club's owner/admin opens it with [canCorrect] and can make an audited
/// correction — the original record is kept.
class AttendanceHistoryScreen extends ConsumerStatefulWidget {
  const AttendanceHistoryScreen({
    super.key,
    required this.gymId,
    required this.uid,
    required this.name,
    this.canCorrect = false,
  });

  final String gymId;
  final String uid;
  final String name;
  final bool canCorrect;

  @override
  ConsumerState<AttendanceHistoryScreen> createState() =>
      _AttendanceHistoryScreenState();
}

class _AttendanceHistoryScreenState
    extends ConsumerState<AttendanceHistoryScreen> {
  AttendanceRange _range = AttendanceRange.week;
  late DateTime _anchor;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _anchor = DateTime(n.year, n.month, n.day);
  }

  (DateTime, DateTime) get _bounds {
    switch (_range) {
      case AttendanceRange.day:
        return (_anchor, _anchor);
      case AttendanceRange.week:
        // The week starts on Saturday.
        final back = (_anchor.weekday - DateTime.saturday) % 7;
        final from = DateTime(_anchor.year, _anchor.month, _anchor.day - back);
        return (from, DateTime(from.year, from.month, from.day + 6));
      case AttendanceRange.month:
        return (
          DateTime(_anchor.year, _anchor.month),
          DateTime(_anchor.year, _anchor.month + 1, 0),
        );
    }
  }

  void _move(int dir) {
    setState(() {
      _anchor = switch (_range) {
        AttendanceRange.day => DateTime(
          _anchor.year,
          _anchor.month,
          _anchor.day + dir,
        ),
        AttendanceRange.week => DateTime(
          _anchor.year,
          _anchor.month,
          _anchor.day + 7 * dir,
        ),
        AttendanceRange.month => DateTime(_anchor.year, _anchor.month + dir),
      };
    });
  }

  String _label((DateTime, DateTime) b) {
    final (f, t) = b;
    return switch (_range) {
      AttendanceRange.day =>
        '${weekdayName(f.weekday)} ${f.day}/${f.month}/${f.year}',
      AttendanceRange.week => '${f.day}/${f.month} – ${t.day}/${t.month}',
      AttendanceRange.month => '${f.month}/${f.year}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final b = _bounds;
    final key = (
      gymId: widget.gymId,
      uid: widget.uid,
      from: dayKey(b.$1),
      to: dayKey(b.$2),
    );
    final async = ref.watch(userAttendanceRangeProvider(key));
    final schedule =
        ref
            .watch(
              coachScheduleProvider((gymId: widget.gymId, uid: widget.uid)),
            )
            .asData
            ?.value ??
        WeeklySchedule.empty;
    final now = DateTime.now();
    final canNext = b.$2.isBefore(DateTime(now.year, now.month, now.day));

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          widget.canCorrect ? widget.name : L.t('My attendance', 'سجل دوامي'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w900,
            color: Hp.ink,
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
        children: [
          SegmentedButton<AttendanceRange>(
            segments: [
              ButtonSegment(
                value: AttendanceRange.day,
                label: Text(L.t('Day', 'يومي')),
              ),
              ButtonSegment(
                value: AttendanceRange.week,
                label: Text(L.t('Week', 'أسبوعي')),
              ),
              ButtonSegment(
                value: AttendanceRange.month,
                label: Text(L.t('Month', 'شهري')),
              ),
            ],
            selected: {_range},
            onSelectionChanged: (s) => setState(() => _range = s.first),
          ),
          SizedBox(height: 1.h),
          Row(
            children: [
              IconButton(
                onPressed: () => _move(-1),
                icon: const Icon(Icons.chevron_left_rounded),
                tooltip: L.t('Earlier', 'قبل'),
              ),
              Expanded(
                child: Text(
                  _label(b),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
              ),
              IconButton(
                onPressed: canNext ? () => _move(1) : null,
                icon: const Icon(Icons.chevron_right_rounded),
                tooltip: L.t('Later', 'بعد'),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          async.when(
            loading: () => Padding(
              padding: EdgeInsets.only(top: 6.h),
              child: const Center(
                child: CircularProgressIndicator(color: Hp.orange),
              ),
            ),
            error: (e, _) => Text(
              L.t('Could not load the record.', 'ما قدرنا نحمّل السجل.'),
              style: Hp.caption,
            ),
            data: (days) {
              final t = PeriodTotals(
                days,
                schedule: schedule,
                from: b.$1,
                to: b.$2,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      AttendanceStat(
                        L.t('Present', 'الوجود'),
                        formatMinutes(t.presenceMin),
                      ),
                      SizedBox(width: 2.w),
                      AttendanceStat(
                        L.t('Credited', 'المعتمد'),
                        formatMinutes(t.creditedMin),
                        color: Hp.goodText,
                      ),
                      SizedBox(width: 2.w),
                      AttendanceStat(
                        L.t('Late', 'التأخير'),
                        formatMinutes(t.lateMin),
                        color: t.lateMin > 0 ? Hp.warn : null,
                      ),
                    ],
                  ),
                  SizedBox(height: 1.h),
                  Row(
                    children: [
                      AttendanceStat(
                        L.t('Days present', 'أيام الحضور'),
                        '${t.presentDays}',
                      ),
                      SizedBox(width: 2.w),
                      AttendanceStat(
                        L.t('Absent', 'أيام الغياب'),
                        '${t.absentDays}',
                        color: t.absentDays > 0 ? Hp.danger : null,
                      ),
                      SizedBox(width: 2.w),
                      AttendanceStat(
                        L.t('Left early', 'مغادرة مبكرة'),
                        formatMinutes(t.earlyLeaveMin),
                        color: t.earlyLeaveMin > 0 ? Hp.warn : null,
                      ),
                    ],
                  ),
                  SizedBox(height: 1.6.h),
                  if (days.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 3.h),
                      child: Text(
                        L.t(
                          'No attendance recorded in this period.',
                          'ما في حضور مسجّل بهالفترة.',
                        ),
                        textAlign: TextAlign.center,
                        style: Hp.caption,
                      ),
                    ),
                  for (final d in days)
                    AttendanceDayCard(
                      day: d,
                      onCorrectPeriod: widget.canCorrect
                          ? (p) => _correctPeriod(d, p)
                          : null,
                      onApproveOvertime: widget.canCorrect
                          ? () => _approveOvertime(d)
                          : null,
                    ),
                  if (widget.canCorrect)
                    _CorrectionsLog(gymId: widget.gymId, uid: widget.uid),
                  SizedBox(height: 1.h),
                  Text(
                    L.t(
                      'Times are recorded automatically from the gym\'s location. '
                          '"Estimated" means the exact moment could not be measured. '
                          'Only the club\'s management can correct a record, and every '
                          'correction is logged with its reason.',
                      'الأوقات بتنسجّل تلقائياً حسب موقع النادي. «تقديري» يعني ما قدرنا '
                          'نقيس اللحظة بالضبط. التصحيح بس من إدارة النادي، وكل تصحيح '
                          'بينحفظ مع سببه.',
                    ),
                    style: Hp.caption,
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _correctPeriod(AttendanceDay day, AttendancePeriod p) async {
    final r = await showModalBottomSheet<_Correction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CorrectionSheet(period: p),
    );
    if (r == null || !mounted) return;
    await _send(
      () => ref
          .read(attendanceRepositoryProvider)
          .correct(
            gymId: widget.gymId,
            field: r.field,
            value: r.value,
            reason: r.reason,
            sessionId: p.sessionId,
          ),
    );
  }

  Future<void> _approveOvertime(AttendanceDay day) async {
    final minutes = TextEditingController(text: '${day.overtimeCandidateMin}');
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(L.t('Approve overtime', 'اعتماد ساعات إضافية')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              L.t(
                'Present outside the shift: ${formatMinutes(day.overtimeCandidateMin)}',
                'موجود خارج الدوام: ${formatMinutes(day.overtimeCandidateMin)}',
              ),
            ),
            TextField(
              controller: minutes,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: L.t('Minutes to approve', 'الدقائق المعتمدة'),
              ),
            ),
            TextField(
              controller: reason,
              decoration: InputDecoration(labelText: L.t('Reason', 'السبب')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(L.t('Save', 'حفظ')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _send(
      () => ref
          .read(attendanceRepositoryProvider)
          .correct(
            gymId: widget.gymId,
            field: 'approvedOvertimeMin',
            value: int.tryParse(minutes.text.trim()) ?? 0,
            reason: reason.text.trim(),
            userId: day.userId,
            dateKey: day.dateKey,
          ),
    );
  }

  Future<void> _send(Future<void> Function() call) async {
    try {
      await call();
      if (mounted) {
        AppSnackbar.auto(
          context,
          L.t('Correction saved ✅', 'تم حفظ التصحيح ✅'),
        );
      }
    } catch (e, st) {
      reportSilentError(e, st, 'attendance.correct');
      if (mounted) {
        AppSnackbar.auto(
          context,
          L.t(
            'Could not save. Write a reason (3+ letters) and try again.',
            'ما انحفظ. اكتب سبب (3 أحرف عالأقل) وجرّب كمان مرة.',
          ),
        );
      }
    }
  }
}

class _Correction {
  const _Correction(this.field, this.value, this.reason);
  final String field;
  final Object value;
  final String reason;
}

class _CorrectionSheet extends StatefulWidget {
  const _CorrectionSheet({required this.period});
  final AttendancePeriod period;

  @override
  State<_CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<_CorrectionSheet> {
  String _field = 'exitDetectedAt';
  DateTime? _time;
  final _reason = TextEditingController();

  DateTime get _base => DateTime.fromMillisecondsSinceEpoch(
    _field == 'entryDetectedAt'
        ? widget.period.start
        : (widget.period.end ?? widget.period.start),
  );

  Future<void> _pickTime() async {
    final base = _time ?? _base;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
    );
    if (t == null || !mounted) return;
    setState(
      () => _time = DateTime(base.year, base.month, base.day, t.hour, t.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isVoid = _field == 'void';
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          5.w,
          2.h,
          5.w,
          2.h + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t('Correct this period', 'تصحيح هالفترة'),
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 0.5.h),
            Text(
              L.t(
                'The original record is kept. Your name, the time and the reason are logged.',
                'السجل الأصلي ما بيتغيّر. اسمك والوقت والسبب بينحفظوا بسجل التدقيق.',
              ),
              style: Hp.caption,
            ),
            SizedBox(height: 1.5.h),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'entryDetectedAt',
                  label: Text(L.t('Entry', 'الدخول')),
                ),
                ButtonSegment(
                  value: 'exitDetectedAt',
                  label: Text(L.t('Exit', 'الخروج')),
                ),
                ButtonSegment(value: 'void', label: Text(L.t('Void', 'إلغاء'))),
              ],
              selected: {_field},
              onSelectionChanged: (s) => setState(() {
                _field = s.first;
                _time = null;
              }),
            ),
            SizedBox(height: 1.5.h),
            if (!isVoid)
              OutlinedButton(
                onPressed: _pickTime,
                child: Text(
                  L.t('Time: ', 'الوقت: ') +
                      formatClock(TimeOfDay.fromDateTime(_time ?? _base)),
                ),
              ),
            TextField(
              controller: _reason,
              maxLength: 300,
              decoration: InputDecoration(
                labelText: L.t('Reason (required)', 'السبب (مطلوب)'),
                hintText: L.t(
                  'e.g. phone was off, confirmed by reception',
                  'مثلاً: الجوال كان طافي، والاستقبال أكّد وجوده',
                ),
              ),
            ),
            SizedBox(height: 1.h),
            FilledButton(
              onPressed: () {
                final reason = _reason.text.trim();
                if (reason.length < 3) return;
                if (!isVoid && _time == null) return;
                Navigator.pop(
                  context,
                  _Correction(
                    _field,
                    isVoid ? true : _time!.millisecondsSinceEpoch,
                    reason,
                  ),
                );
              },
              child: Text(L.t('Save correction', 'احفظ التصحيح')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every correction to this coach's records: who, when, why, before, after.
class _CorrectionsLog extends ConsumerWidget {
  const _CorrectionsLog({required this.gymId, required this.uid});
  final String gymId;
  final String uid;

  static String _fieldName(String f) => switch (f) {
    'entryDetectedAt' => L.t('entry time', 'وقت الدخول'),
    'exitDetectedAt' => L.t('exit time', 'وقت الخروج'),
    'void' => L.t('voided period', 'إلغاء فترة'),
    'approvedOvertimeMin' => L.t('approved overtime', 'إضافي معتمد'),
    _ => f,
  };

  static String _value(String f, Object? v) {
    if (v == null) return '—';
    if (f == 'approvedOvertimeMin' && v is num) return formatMinutes(v);
    if (v is num) return formatMs(v);
    if (v is bool) return v ? L.t('yes', 'نعم') : L.t('no', 'لا');
    return '$v';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list =
        ref
            .watch(attendanceCorrectionsProvider((gymId: gymId, uid: uid)))
            .asData
            ?.value ??
        const [];
    if (list.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.only(top: 1.h),
      padding: EdgeInsets.all(3.6.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(L.t('Corrections log', 'سجل التصحيحات'), style: Hp.title),
          for (final c in list.take(30)) ...[
            SizedBox(height: 0.8.h),
            Text(
              '${c.dateKey} · ${_fieldName(c.field)}: ${_value(c.field, c.before)} → ${_value(c.field, c.after)}',
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.ink,
              ),
            ),
            Text(
              '${c.byName} · ${c.at == null ? '' : '${c.at!.day}/${c.at!.month} ${formatClock(TimeOfDay.fromDateTime(c.at!))}'} · ${c.reason}',
              style: TextStyle(fontSize: 11.5.sp, color: Hp.muted),
            ),
          ],
        ],
      ),
    );
  }
}
