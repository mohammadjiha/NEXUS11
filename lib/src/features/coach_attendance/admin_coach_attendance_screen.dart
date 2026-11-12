import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../../core/utils/report_error.dart';
import '../../core/widgets/app_snackbar.dart';
import '../admin/data/admin_repository.dart';
import '../auth/data/auth_repository.dart';
import '../user/models/user_model.dart';
import 'coach_attendance_data.dart';

/// The owner's entry point, on the admin «المزيد» tab.
class CoachAttendanceTile extends StatelessWidget {
  const CoachAttendanceTile({super.key, required this.gymId});
  final String gymId;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        width: 10.w,
        height: 10.w,
        decoration: BoxDecoration(color: Hp.blueBg, borderRadius: BorderRadius.circular(12)),
        child: const AppGlyph(PhosphorIconsDuotone.clockUser, color: Hp.blueText),
      ),
      title: Text(
        L.t('Coach attendance', 'حضور المدربين'),
        style: TextStyle(color: Hp.ink, fontSize: 14.sp, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        L.t('Shift hours, check-in and check-out by gym location',
            'ساعات الدوام، الحضور والانصراف حسب موقع النادي'),
        style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
      ),
      trailing: const AppGlyph(PhosphorIconsDuotone.caretRight,
          matchTextDirection: true, color: Hp.faint),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AdminCoachAttendanceScreen(gymId: gymId),
        ),
      ),
    );
  }
}

enum _Status { dayOff, noShift, notYet, absent, present, late, done }

_Status _statusOf(CoachAttendanceRecord? rec, CoachShift? shift, DateTime day) {
  if (rec != null) {
    if (rec.checkedOut) return _Status.done;
    return rec.lateMinutes() > 0 ? _Status.late : _Status.present;
  }
  if (shift == null) return _Status.noShift;
  if (!shift.worksOn(day)) return _Status.dayOff;
  final (start, _) = shift.on(day);
  final grace = start.add(const Duration(minutes: kLateGraceMinutes));
  return DateTime.now().isBefore(grace) ? _Status.notYet : _Status.absent;
}

(String, Color, Color) _statusChip(_Status s) => switch (s) {
      _Status.present => (L.t('In', 'حاضر'), Hp.goodText, Hp.goodBg),
      _Status.late => (L.t('Late', 'متأخر'), Hp.warn, Hp.warnBg),
      _Status.done => (L.t('Checked out', 'انصرف'), Hp.inkSoft, Hp.fill),
      _Status.absent => (L.t('Absent', 'غايب'), Hp.danger, Hp.dangerBg),
      _Status.notYet => (L.t('Not yet', 'لسا ما وصل'), Hp.muted, Hp.fill),
      _Status.dayOff => (L.t('Day off', 'عطلة'), Hp.muted, Hp.fill),
      _Status.noShift => (L.t('No hours set', 'بدون دوام محدد'), Hp.muted, Hp.fill),
    };

/// Every coach's attendance for one day, live, with each coach's shift.
class AdminCoachAttendanceScreen extends ConsumerStatefulWidget {
  const AdminCoachAttendanceScreen({super.key, required this.gymId});
  final String gymId;

  @override
  ConsumerState<AdminCoachAttendanceScreen> createState() =>
      _AdminCoachAttendanceScreenState();
}

class _AdminCoachAttendanceScreenState extends ConsumerState<AdminCoachAttendanceScreen> {
  late DateTime _day;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _day = DateTime(n.year, n.month, n.day);
  }

  bool get _isToday {
    final n = DateTime.now();
    return _day.year == n.year && _day.month == n.month && _day.day == n.day;
  }

  void _shift(int days) {
    final next = _day.add(Duration(days: days));
    if (next.isAfter(DateTime.now())) return;
    setState(() => _day = next);
  }

  String _dayLabel() {
    if (_isToday) return L.t('Today', 'اليوم');
    final y = DateTime.now().subtract(const Duration(days: 1));
    if (_day.year == y.year && _day.month == y.month && _day.day == y.day) {
      return L.t('Yesterday', 'مبارح');
    }
    return '${_day.day}/${_day.month}/${_day.year}';
  }

  @override
  Widget build(BuildContext context) {
    final gymId = widget.gymId;
    final dateKey = coachAttendanceDayKey(_day);
    final coachesAsync = ref.watch(adminCoachesProvider(gymId));
    final shifts = ref.watch(coachShiftsProvider(gymId)).asData?.value ?? const {};
    final recsAsync = ref.watch(coachAttendanceDayProvider((gymId: gymId, dateKey: dateKey)));
    final recs = {
      for (final r in recsAsync.asData?.value ?? const <CoachAttendanceRecord>[])
        r.coachUid: r,
    };

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Hp.ink),
        title: Text(
          L.t('Coach attendance', 'حضور المدربين'),
          style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink),
        ),
      ),
      body: coachesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: Hp.orange)),
        error: (e, _) => Center(
          child: Text(L.t('Could not load coaches.', 'ما قدرنا نحمّل المدربين.'),
              style: Hp.caption),
        ),
        data: (coaches) {
          // Coaches who checked in but are no longer on the list still show.
          final known = {for (final c in coaches) c.uid};
          final orphans = recs.values.where((r) => !known.contains(r.coachUid)).toList();
          final statuses = [
            for (final c in coaches) _statusOf(recs[c.uid], shifts[c.uid], _day),
            for (final _ in orphans) _Status.done,
          ];
          int count(Set<_Status> s) => statuses.where(s.contains).length;

          return ListView(
            padding: EdgeInsets.fromLTRB(4.w, 1.h, 4.w, 6.h),
            children: [
              _DayBar(
                label: _dayLabel(),
                onPrev: () => _shift(-1),
                onNext: _isToday ? null : () => _shift(1),
              ),
              SizedBox(height: 1.2.h),
              Row(
                children: [
                  _Count(L.t('Present', 'حضروا'),
                      count({_Status.present, _Status.late, _Status.done}), Hp.goodText),
                  SizedBox(width: 2.w),
                  _Count(L.t('Late', 'تأخّروا'), _lateCount(recs.values), Hp.warn),
                  SizedBox(width: 2.w),
                  _Count(L.t('Absent', 'غابوا'), count({_Status.absent}), Hp.danger),
                ],
              ),
              SizedBox(height: 1.6.h),
              if (coaches.isEmpty && orphans.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: 4.h),
                  child: Center(
                    child: Text(L.t('No coaches in this gym yet.', 'ما في مدربين بالنادي لسا.'),
                        style: Hp.caption),
                  ),
                ),
              for (final c in coaches)
                _CoachRow(
                  name: _nameOf(c),
                  shift: shifts[c.uid],
                  rec: recs[c.uid],
                  status: _statusOf(recs[c.uid], shifts[c.uid], _day),
                  onTap: () => _openCoach(c, shifts[c.uid]),
                ),
              for (final r in orphans)
                _CoachRow(
                  name: r.coachName,
                  shift: r.shift,
                  rec: r,
                  status: _Status.done,
                ),
              SizedBox(height: 1.h),
              Text(
                L.t(
                  'Coaches check in from their home screen, only inside the gym '
                      '(the location set under «Gym location»). Tap a coach to set '
                      'their hours. A check-in more than $kLateGraceMinutes minutes '
                      'after the shift starts counts as late.',
                  'المدرب بيسجّل حضوره من شاشته الرئيسية، وبس وهو جوّا النادي '
                      '(حسب «موقع النادي»). اكبس على أي مدرب لتحدد ساعات دوامه. '
                      'الحضور بعد بداية الدوام بأكثر من $kLateGraceMinutes دقائق بينحسب تأخير.',
                ),
                style: Hp.caption,
              ),
            ],
          );
        },
      ),
    );
  }

  int _lateCount(Iterable<CoachAttendanceRecord> recs) =>
      recs.where((r) => r.lateMinutes() > 0).length;

  void _openCoach(UserModel coach, CoachShift? shift) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _CoachShiftSheet(
        gymId: widget.gymId,
        coachUid: coach.uid,
        coachName: _nameOf(coach),
        initial: shift,
      ),
    );
  }
}

String _nameOf(UserModel u) {
  final n = '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim();
  return n.isEmpty ? u.email : n;
}

class _DayBar extends StatelessWidget {
  const _DayBar({required this.label, required this.onPrev, required this.onNext});
  final String label;
  final VoidCallback onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: Hp.card,
      padding: EdgeInsets.symmetric(horizontal: 1.w, vertical: 0.4.h),
      child: Row(
        children: [
          IconButton(
            onPressed: onPrev,
            tooltip: L.t('Previous day', 'اليوم اللي قبل'),
            icon: const AppGlyph(PhosphorIconsDuotone.caretLeft,
                matchTextDirection: true, color: Hp.ink),
          ),
          Expanded(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
            ),
          ),
          IconButton(
            onPressed: onNext,
            tooltip: L.t('Next day', 'اليوم اللي بعد'),
            icon: AppGlyph(PhosphorIconsDuotone.caretRight,
                matchTextDirection: true, color: onNext == null ? Hp.faint : Hp.ink),
          ),
        ],
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value, this.color);
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        decoration: Hp.card,
        padding: EdgeInsets.symmetric(vertical: 1.2.h),
        child: Column(
          children: [
            Text('$value',
                style: TextStyle(fontSize: 18.sp, fontWeight: FontWeight.w900, color: color)),
            Text(label, style: TextStyle(fontSize: 11.5.sp, color: Hp.muted)),
          ],
        ),
      ),
    );
  }
}

class _CoachRow extends StatelessWidget {
  const _CoachRow({
    required this.name,
    required this.shift,
    required this.rec,
    required this.status,
    this.onTap,
  });

  final String name;
  final CoachShift? shift;
  final CoachAttendanceRecord? rec;
  final _Status status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (label, fg, bg) = _statusChip(status);
    final r = rec;
    final inAt = r?.checkInAt;
    final outAt = r?.checkOutAt;
    final late = r?.lateMinutes() ?? 0;
    final early = r?.earlyLeaveMinutes() ?? 0;
    final lines = <(String, Color)>[
      if (inAt != null)
        (
          L.t('In ${formatDateTimeClock(inAt)}', 'حضور ${formatDateTimeClock(inAt)}') +
              (late > 0 ? L.t(' · $late min late', ' · متأخر $late د') : ''),
          late > 0 ? Hp.warn : Hp.inkSoft,
        ),
      if (outAt != null)
        (
          L.t('Out ${formatDateTimeClock(outAt)}', 'انصراف ${formatDateTimeClock(outAt)}') +
              (early > 0 ? L.t(' · left $early min early', ' · طلع قبل بـ $early د') : ''),
          early > 0 ? Hp.warn : Hp.inkSoft,
        ),
      if (outAt != null && r?.checkOutInside == false)
        (
          L.t('Checked out from outside the gym', 'سجّل الانصراف من برّا النادي'),
          Hp.danger,
        ),
      if (r != null && inAt != null)
        (
          L.t('Worked ${formatDuration(r.worked())}', 'مدة الدوام ${formatDuration(r.worked())}'),
          Hp.muted,
        ),
    ];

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
                        name,
                        style: TextStyle(
                            fontSize: 14.sp, fontWeight: FontWeight.w800, color: Hp.ink),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.4.h),
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(label,
                          style: TextStyle(
                              fontSize: 11.5.sp, fontWeight: FontWeight.w800, color: fg)),
                    ),
                  ],
                ),
                SizedBox(height: 0.4.h),
                Text(
                  shift != null
                      ? L.t('Shift ${shift!.label}', 'الدوام ${shift!.label}')
                      : L.t('No hours set — tap to set them', 'ما في ساعات دوام — اكبس لتحددها'),
                  style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                ),
                for (final (text, color) in lines) ...[
                  SizedBox(height: 0.3.h),
                  Text(text,
                      style: TextStyle(
                          fontSize: 12.5.sp, fontWeight: FontWeight.w600, color: color)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Set a coach's hours, and see their last 30 days.
class _CoachShiftSheet extends ConsumerStatefulWidget {
  const _CoachShiftSheet({
    required this.gymId,
    required this.coachUid,
    required this.coachName,
    required this.initial,
  });

  final String gymId;
  final String coachUid;
  final String coachName;
  final CoachShift? initial;

  @override
  ConsumerState<_CoachShiftSheet> createState() => _CoachShiftSheetState();
}

class _CoachShiftSheetState extends ConsumerState<_CoachShiftSheet> {
  late TimeOfDay _start;
  late TimeOfDay _end;
  late Set<int> _days;
  bool _saving = false;
  late final Stream<List<CoachAttendanceRecord>> _history;

  // Saturday first, as the week runs in the region.
  static const _week = [6, 7, 1, 2, 3, 4, 5];

  static String _dayName(int d) => switch (d) {
        1 => L.t('Mon', 'اثنين'),
        2 => L.t('Tue', 'ثلاثاء'),
        3 => L.t('Wed', 'أربعاء'),
        4 => L.t('Thu', 'خميس'),
        5 => L.t('Fri', 'جمعة'),
        6 => L.t('Sat', 'سبت'),
        _ => L.t('Sun', 'أحد'),
      };

  @override
  void initState() {
    super.initState();
    final s = widget.initial;
    _start = s?.start ?? const TimeOfDay(hour: 9, minute: 0);
    _end = s?.end ?? const TimeOfDay(hour: 17, minute: 0);
    _days = {...?s?.days};
    if (_days.isEmpty) _days = {..._week};
    final now = DateTime.now();
    _history = ref.read(coachAttendanceRepositoryProvider).watchCoachRange(
          widget.gymId,
          widget.coachUid,
          coachAttendanceDayKey(now.subtract(const Duration(days: 30))),
          coachAttendanceDayKey(now),
        );
  }

  Future<void> _pick(bool start) async {
    final t = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (t == null || !mounted) return;
    setState(() => start ? _start = t : _end = t);
  }

  Future<void> _save() async {
    if (_days.isEmpty) {
      AppSnackbar.auto(context, L.t('Pick at least one day.', 'اختار يوم واحد عالأقل.'));
      return;
    }
    final me = ref.read(currentUserModelProvider).asData?.value;
    setState(() => _saving = true);
    try {
      await ref.read(coachAttendanceRepositoryProvider).setShift(
            widget.gymId,
            widget.coachUid,
            CoachShift(
              start: _start,
              end: _end,
              // All seven days are stored as "every day".
              days: _days.length == 7 ? const [] : (_days.toList()..sort()),
            ),
            setBy: me?.uid ?? '',
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppSnackbar.auto(context, L.t('Hours saved ✅', 'تم حفظ ساعات الدوام ✅'));
    } catch (e, st) {
      reportSilentError(e, st, 'coachAttendance.setShift');
      if (mounted) {
        AppSnackbar.auto(context, L.t('Could not save. Try again.', 'ما قدرنا نحفظ. جرّب كمان مرة.'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _timeBox(String label, TimeOfDay t, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(3.w),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: 1.2.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(3.w),
            ),
            child: Column(
              children: [
                Text(label, style: TextStyle(fontSize: 11.5.sp, color: Hp.muted)),
                SizedBox(height: 0.3.h),
                Text(formatClock(t),
                    style: TextStyle(
                        fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 2.h + MediaQuery.viewInsetsOf(context).bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: 85.h),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.coachName,
                    style: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w900, color: Hp.ink)),
                SizedBox(height: 0.4.h),
                Text(L.t('Working hours', 'ساعات الدوام'), style: Hp.caption),
                SizedBox(height: 1.5.h),
                Row(
                  children: [
                    _timeBox(L.t('From', 'من'), _start, () => _pick(true)),
                    SizedBox(width: 3.w),
                    _timeBox(L.t('To', 'لـ'), _end, () => _pick(false)),
                  ],
                ),
                SizedBox(height: 1.5.h),
                Wrap(
                  spacing: 2.w,
                  runSpacing: 1.h,
                  children: [
                    for (final d in _week)
                      FilterChip(
                        label: Text(_dayName(d)),
                        selected: _days.contains(d),
                        showCheckmark: false,
                        selectedColor: Hp.orangeBg,
                        labelStyle: TextStyle(
                          color: _days.contains(d) ? Hp.orangeText : Hp.muted,
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (v) =>
                            setState(() => v ? _days.add(d) : _days.remove(d)),
                      ),
                  ],
                ),
                SizedBox(height: 2.h),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _saving ? null : _save,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Hp.orange,
                          foregroundColor: Hp.onOrange,
                          elevation: 0,
                          padding: EdgeInsets.symmetric(vertical: 1.3.h),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.w)),
                        ),
                        child: Text(L.t('Save hours', 'احفظ الدوام'),
                            style: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w900)),
                      ),
                    ),
                    if (widget.initial != null) ...[
                      SizedBox(width: 2.w),
                      TextButton(
                        onPressed: _saving
                            ? null
                            : () async {
                                await ref
                                    .read(coachAttendanceRepositoryProvider)
                                    .clearShift(widget.gymId, widget.coachUid);
                                if (context.mounted) Navigator.of(context).pop();
                              },
                        child: Text(L.t('Remove', 'شيل الدوام'),
                            style: const TextStyle(color: Hp.danger)),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: 2.5.h),
                Text(L.t('Last 30 days', 'آخر 30 يوم'), style: Hp.title),
                SizedBox(height: 1.h),
                StreamBuilder<List<CoachAttendanceRecord>>(
                  stream: _history,
                  builder: (context, snap) {
                    final list = snap.data;
                    if (list == null) {
                      return const Center(
                          child: CircularProgressIndicator(color: Hp.orange));
                    }
                    if (list.isEmpty) {
                      return Text(L.t('No attendance recorded yet.', 'ما في حضور مسجّل لسا.'),
                          style: Hp.caption);
                    }
                    final lateDays = list.where((r) => r.lateMinutes() > 0).length;
                    final total = list.fold<Duration>(
                        Duration.zero, (a, r) => a + (r.checkedOut ? r.worked() : Duration.zero));
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          L.t(
                            '${list.length} days · $lateDays late · ${formatDuration(total)} total',
                            '${list.length} يوم حضور · $lateDays تأخير · المجموع ${formatDuration(total)}',
                          ),
                          style: TextStyle(
                              fontSize: 12.5.sp, fontWeight: FontWeight.w700, color: Hp.inkSoft),
                        ),
                        SizedBox(height: 1.h),
                        for (final r in list) _HistoryLine(rec: r),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HistoryLine extends StatelessWidget {
  const _HistoryLine({required this.rec});
  final CoachAttendanceRecord rec;

  @override
  Widget build(BuildContext context) {
    final late = rec.lateMinutes();
    final inT = rec.checkInAt != null ? formatDateTimeClock(rec.checkInAt!) : '—';
    final outT = rec.checkOutAt != null ? formatDateTimeClock(rec.checkOutAt!) : '—';
    final d = DateTime.tryParse(rec.dateKey);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.6.h),
      child: Row(
        children: [
          SizedBox(
            width: 18.w,
            child: Text(d == null ? rec.dateKey : '${d.day}/${d.month}',
                style: TextStyle(fontSize: 12.5.sp, fontWeight: FontWeight.w800, color: Hp.ink)),
          ),
          Expanded(
            child: Text('$inT → $outT',
                textDirection: TextDirection.ltr,
                style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft)),
          ),
          if (late > 0)
            Text(L.t('+$late min', '+$late د'),
                style: TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w800, color: Hp.warn)),
          if (rec.checkOutInside == false)
            Padding(
              padding: EdgeInsetsDirectional.only(start: 1.w),
              child: const AppGlyph(PhosphorIconsDuotone.warning, color: Hp.danger),
            ),
        ],
      ),
    );
  }
}
