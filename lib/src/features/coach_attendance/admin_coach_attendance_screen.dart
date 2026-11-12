import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/home_palette.dart';
import '../admin/data/admin_repository.dart';
import '../user/models/user_model.dart';
import 'attendance_history_screen.dart';
import 'attendance_settings_screen.dart';
import 'attendance_widgets.dart';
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
        decoration: BoxDecoration(
          color: Hp.blueBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const AppGlyph(
          PhosphorIconsDuotone.clockUser,
          color: Hp.blueText,
        ),
      ),
      title: Text(
        L.t('Attendance (automatic)', 'الحضور والانصراف (تلقائي)'),
        style: TextStyle(
          color: Hp.ink,
          fontSize: 14.sp,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        L.t(
          'Coaches now, shifts, hours, players',
          'المدربين هلأ، الدوامات، الساعات، اللاعبين',
        ),
        style: TextStyle(color: Hp.muted, fontSize: 12.5.sp),
      ),
      trailing: const AppGlyph(
        PhosphorIconsDuotone.caretRight,
        matchTextDirection: true,
        color: Hp.faint,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AdminCoachAttendanceScreen(gymId: gymId),
        ),
      ),
    );
  }
}

String _nameOf(UserModel u) {
  final n = '${u.firstName ?? ''} ${u.lastName ?? ''}'.trim();
  return n.isEmpty ? u.email : n;
}

/// The club's attendance, for its owner/admin (and the super admin, who
/// opens it for any club): who is in now, each coach's record over a day,
/// week or month, and the players' check-ins. Rules: gyms/{gymId} only.
class AdminCoachAttendanceScreen extends StatelessWidget {
  const AdminCoachAttendanceScreen({super.key, required this.gymId});
  final String gymId;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Hp.ground,
        appBar: AppBar(
          backgroundColor: Hp.ground,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          iconTheme: const IconThemeData(color: Hp.ink),
          title: Text(
            L.t('Attendance', 'الحضور والانصراف'),
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Hp.ink,
            ),
          ),
          actions: [
            IconButton(
              tooltip: L.t('Attendance settings', 'إعدادات الحضور'),
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AttendanceSettingsScreen(gymId: gymId),
                ),
              ),
            ),
          ],
          bottom: TabBar(
            labelColor: Hp.ink,
            indicatorColor: Hp.orange,
            tabs: [
              Tab(text: L.t('Now', 'هلأ')),
              Tab(text: L.t('Coaches record', 'سجل المدربين')),
              Tab(text: L.t('Players', 'اللاعبين')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _NowTab(gymId: gymId),
            _RecordTab(gymId: gymId),
            _PlayersTab(gymId: gymId),
          ],
        ),
      ),
    );
  }
}

void _openCoach(BuildContext context, String gymId, UserModel c) {
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              _nameOf(c),
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.sp),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.calendar_month_rounded),
            title: Text(L.t('Working hours', 'ساعات الدوام')),
            onTap: () {
              Navigator.pop(sheet);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ScheduleEditorScreen(
                    gymId: gymId,
                    coachUid: c.uid,
                    coachName: _nameOf(c),
                  ),
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.history_rounded),
            title: Text(L.t('Attendance record', 'سجل الحضور')),
            onTap: () {
              Navigator.pop(sheet);
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AttendanceHistoryScreen(
                    gymId: gymId,
                    uid: c.uid,
                    name: _nameOf(c),
                    canCorrect: true,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}

// ── Now ─────────────────────────────────────────────────────────────────────

class _NowTab extends ConsumerWidget {
  const _NowTab({required this.gymId});
  final String gymId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coaches = ref.watch(adminCoachesProvider(gymId));
    final now = {
      for (final p
          in ref.watch(coachesNowProvider(gymId)).asData?.value ??
              const <PresenceNow>[])
        p.uid: p,
    };
    final today = dayKey(DateTime.now());
    final days = {
      for (final d
          in ref
                  .watch(attendanceDayProvider((gymId: gymId, dateKey: today)))
                  .asData
                  ?.value ??
              const <AttendanceDay>[])
        d.userId: d,
    };
    final schedules =
        ref.watch(coachSchedulesProvider(gymId)).asData?.value ?? const {};
    final settings =
        ref.watch(attendanceSettingsProvider(gymId)).asData?.value ??
        const AttendanceSettings();

    return coaches.when(
      loading: () =>
          const Center(child: CircularProgressIndicator(color: Hp.orange)),
      error: (e, _) => Center(
        child: Text(L.t('Could not load coaches.', 'ما قدرنا نحمّل المدربين.')),
      ),
      data: (list) {
        String statusOf(UserModel c) {
          final d = days[c.uid];
          if (d != null) return d.status;
          return _scheduledStatus(schedules[c.uid], settings);
        }

        int count(bool Function(UserModel c) f) => list.where(f).length;
        final inside = count((c) => now[c.uid]?.phase == 'Inside');
        final stepped = count((c) => now[c.uid]?.phase == 'ExitPending');
        final unverified = count(
          (c) =>
              now[c.uid]?.phase == 'LocationUnverified' ||
              statusOf(c) == 'unverified',
        );
        final late = count(
          (c) => statusOf(c) == 'late' || (days[c.uid]?.lateMin ?? 0) > 0,
        );
        final missing = count(
          (c) => const {'not_arrived', 'absent'}.contains(statusOf(c)),
        );
        final left = count(
          (c) =>
              now[c.uid]?.phase != 'Inside' &&
              (days[c.uid]?.periods.isNotEmpty ?? false) &&
              !(days[c.uid]?.open ?? false),
        );

        return ListView(
          padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 6.h),
          children: [
            Row(
              children: [
                AttendanceStat(
                  L.t('Inside now', 'جوّا النادي'),
                  '$inside',
                  color: Hp.goodText,
                ),
                SizedBox(width: 2.w),
                AttendanceStat(
                  L.t('Stepped out', 'طالعين مؤقتاً'),
                  '$stepped',
                  color: Hp.warn,
                ),
                SizedBox(width: 2.w),
                AttendanceStat(L.t('Left', 'غادروا'), '$left'),
              ],
            ),
            SizedBox(height: 1.h),
            Row(
              children: [
                AttendanceStat(L.t('Late', 'متأخرين'), '$late', color: Hp.warn),
                SizedBox(width: 2.w),
                AttendanceStat(
                  L.t('Not arrived', 'ما وصلوا'),
                  '$missing',
                  color: Hp.danger,
                ),
                SizedBox(width: 2.w),
                AttendanceStat(
                  L.t('Unverified', 'غير متحقق'),
                  '$unverified',
                  color: Hp.danger,
                ),
              ],
            ),
            SizedBox(height: 1.6.h),
            if (list.isEmpty)
              Center(
                child: Text(
                  L.t(
                    'No coaches in this gym yet.',
                    'ما في مدربين بالنادي لسا.',
                  ),
                  style: Hp.caption,
                ),
              ),
            for (final c in list)
              _NowRow(
                name: _nameOf(c),
                presence: now[c.uid],
                day: days[c.uid],
                schedule: schedules[c.uid] ?? WeeklySchedule.empty,
                status: statusOf(c),
                onTap: () => _openCoach(context, gymId, c),
              ),
            SizedBox(height: 1.h),
            Text(
              L.t(
                'Arrival is confirmed after ${settings.coachEntryConfirmMin} min inside the gym; '
                    'a coach who steps out has ${settings.coachExitGraceMin} min to come back before '
                    'the exit is confirmed. Tap a coach for their hours and record.',
                'الوصول بيتأكد بعد ${settings.coachEntryConfirmMin} د جوّا النادي، واللي بيطلع '
                    'إله ${settings.coachExitGraceMin} د يرجع قبل ما يتأكد خروجه. '
                    'اكبس على أي مدرب لساعات دوامه وسجله.',
              ),
              style: Hp.caption,
            ),
          ],
        );
      },
    );
  }
}

/// Status for a coach with no record today, from their hours alone.
String _scheduledStatus(WeeklySchedule? s, AttendanceSettings settings) {
  final now = DateTime.now();
  final periods = s?.on(now.weekday) ?? const <ShiftPeriod>[];
  if (periods.isEmpty) return 'day_off';
  final first = periods.first.start;
  final start = DateTime(
    now.year,
    now.month,
    now.day,
    first.hour,
    first.minute,
  );
  if (now.isBefore(start.add(Duration(minutes: settings.lateGraceMin)))) {
    return 'not_yet';
  }
  final last = periods.last;
  var end = DateTime(
    now.year,
    now.month,
    now.day,
    last.end.hour,
    last.end.minute,
  );
  if (last.overnight) end = end.add(const Duration(days: 1));
  return now.isBefore(end) ? 'not_arrived' : 'absent';
}

class _NowRow extends StatelessWidget {
  const _NowRow({
    required this.name,
    required this.presence,
    required this.day,
    required this.schedule,
    required this.status,
    required this.onTap,
  });

  final String name;
  final PresenceNow? presence;
  final AttendanceDay? day;
  final WeeklySchedule schedule;
  final String status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (pText, pColor) = phaseLabel(presence?.phase ?? 'Outside');
    final (sText, sColor) = dayStatusLabel(status);
    final periods = schedule.on(DateTime.now().weekday);
    final d = day;
    final lines = <String>[
      periods.isEmpty
          ? (schedule.isEmpty
                ? L.t('No hours set', 'ما في ساعات دوام')
                : L.t('Day off', 'عطلة'))
          : L.t('Shift ', 'الدوام ') + periods.map((p) => p.label).join(' · '),
      if (d != null && d.periods.isNotEmpty)
        [
          L.t(
            'In ${formatMs(d.periods.first.start)}',
            'دخل ${formatMs(d.periods.first.start)}',
          ),
          if (d.lateMin > 0)
            L.t('${d.lateMin} min late', 'متأخر ${d.lateMin} د'),
          if (presence?.phase == 'ExitPending' && presence?.exitAt != null)
            L.t(
              'out since ${formatMs(presence!.exitAt)}',
              'طالع من ${formatMs(presence!.exitAt)}',
            ),
          if (d.lastOutAt != null && !d.open)
            L.t(
              'left ${formatMs(d.lastOutAt)}',
              'غادر ${formatMs(d.lastOutAt)}',
            ),
          L.t(
            'present ${formatMinutes(d.presenceMin)}',
            'وجود ${formatMinutes(d.presenceMin)}',
          ),
        ].join(' · '),
      if (presence?.mockSeen ?? false)
        L.t('⚠ Mock location detected', '⚠ تم كشف موقع وهمي'),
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
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                    ),
                    AttendanceChip(pText, pColor),
                  ],
                ),
                SizedBox(height: 0.5.h),
                AttendanceChip(sText, sColor),
                for (final l in lines) ...[
                  SizedBox(height: 0.4.h),
                  Text(
                    l,
                    style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Record ──────────────────────────────────────────────────────────────────

class _RecordTab extends ConsumerStatefulWidget {
  const _RecordTab({required this.gymId});
  final String gymId;

  @override
  ConsumerState<_RecordTab> createState() => _RecordTabState();
}

class _RecordTabState extends ConsumerState<_RecordTab> {
  AttendanceRange _range = AttendanceRange.week;
  late DateTime _anchor;
  String? _coach;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _anchor = DateTime(n.year, n.month, n.day);
  }

  (DateTime, DateTime) get _bounds => switch (_range) {
    AttendanceRange.day => (_anchor, _anchor),
    AttendanceRange.week => () {
      final back = (_anchor.weekday - DateTime.saturday) % 7;
      final f = DateTime(_anchor.year, _anchor.month, _anchor.day - back);
      return (f, DateTime(f.year, f.month, f.day + 6));
    }(),
    AttendanceRange.month => (
      DateTime(_anchor.year, _anchor.month),
      DateTime(_anchor.year, _anchor.month + 1, 0),
    ),
  };

  void _move(int dir) => setState(() {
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

  @override
  Widget build(BuildContext context) {
    final gymId = widget.gymId;
    final b = _bounds;
    final coaches =
        ref.watch(adminCoachesProvider(gymId)).asData?.value ??
        const <UserModel>[];
    final schedules =
        ref.watch(coachSchedulesProvider(gymId)).asData?.value ?? const {};
    final daysAsync = ref.watch(
      attendanceRangeProvider((
        gymId: gymId,
        from: dayKey(b.$1),
        to: dayKey(b.$2),
      )),
    );
    final shown = _coach == null
        ? coaches
        : coaches.where((c) => c.uid == _coach).toList();
    final now = DateTime.now();

    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 6.h),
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
        Row(
          children: [
            IconButton(
              onPressed: () => _move(-1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(
                _range == AttendanceRange.month
                    ? '${b.$1.month}/${b.$1.year}'
                    : _range == AttendanceRange.day
                    ? '${weekdayName(b.$1.weekday)} ${b.$1.day}/${b.$1.month}'
                    : '${b.$1.day}/${b.$1.month} – ${b.$2.day}/${b.$2.month}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
            ),
            IconButton(
              onPressed: b.$2.isBefore(DateTime(now.year, now.month, now.day))
                  ? () => _move(1)
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        DropdownButtonFormField<String?>(
          initialValue: _coach,
          decoration: InputDecoration(labelText: L.t('Coach', 'المدرب')),
          items: [
            DropdownMenuItem(
              child: Text(L.t('All coaches', 'كل المدربين')),
            ),
            for (final c in coaches)
              DropdownMenuItem(value: c.uid, child: Text(_nameOf(c))),
          ],
          onChanged: (v) => setState(() => _coach = v),
        ),
        SizedBox(height: 1.5.h),
        daysAsync.when(
          loading: () =>
              const Center(child: CircularProgressIndicator(color: Hp.orange)),
          error: (e, _) => Text(
            L.t('Could not load the record.', 'ما قدرنا نحمّل السجل.'),
            style: Hp.caption,
          ),
          data: (all) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final c in shown)
                _CoachTotals(
                  name: _nameOf(c),
                  totals: PeriodTotals(
                    all.where((d) => d.userId == c.uid).toList(),
                    schedule: schedules[c.uid] ?? WeeklySchedule.empty,
                    from: b.$1,
                    to: b.$2,
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AttendanceHistoryScreen(
                        gymId: gymId,
                        uid: c.uid,
                        name: _nameOf(c),
                        canCorrect: true,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CoachTotals extends StatelessWidget {
  const _CoachTotals({
    required this.name,
    required this.totals,
    required this.onTap,
  });
  final String name;
  final PeriodTotals totals;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = totals;
    Widget kv(String k, String v, [Color? c]) => Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$k: ',
            style: TextStyle(color: Hp.muted, fontSize: 12.sp),
          ),
          TextSpan(
            text: v,
            style: TextStyle(
              color: c ?? Hp.ink,
              fontSize: 12.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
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
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.6.h),
                Wrap(
                  spacing: 3.w,
                  runSpacing: 0.4.h,
                  children: [
                    kv(L.t('Present', 'الوجود'), formatMinutes(t.presenceMin)),
                    kv(
                      L.t('Credited', 'المعتمد'),
                      formatMinutes(t.creditedMin),
                      Hp.goodText,
                    ),
                    kv(
                      L.t('Days', 'أيام الحضور'),
                      '${t.presentDays}/${t.scheduledDays}',
                    ),
                    kv(
                      L.t('Absent', 'غياب'),
                      '${t.absentDays}',
                      t.absentDays > 0 ? Hp.danger : null,
                    ),
                    kv(
                      L.t('Late', 'تأخير'),
                      '${t.lateDays} · ${formatMinutes(t.lateMin)}',
                      t.lateDays > 0 ? Hp.warn : null,
                    ),
                    if (t.earlyLeaveMin > 0)
                      kv(
                        L.t('Left early', 'مغادرة مبكرة'),
                        formatMinutes(t.earlyLeaveMin),
                        Hp.warn,
                      ),
                    if (t.overtimeCandidateMin > 0)
                      kv(
                        L.t('Outside shift', 'خارج الدوام'),
                        formatMinutes(t.overtimeCandidateMin),
                      ),
                    if (t.unverifiedDays > 0)
                      kv(
                        L.t('Unverified days', 'أيام غير متحققة'),
                        '${t.unverifiedDays}',
                        Hp.danger,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Players ─────────────────────────────────────────────────────────────────

class _PlayersTab extends ConsumerStatefulWidget {
  const _PlayersTab({required this.gymId});
  final String gymId;

  @override
  ConsumerState<_PlayersTab> createState() => _PlayersTabState();
}

class _PlayersTabState extends ConsumerState<_PlayersTab> {
  late DateTime _day;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _day = DateTime(n.year, n.month, n.day);
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(
      playerCheckinsProvider((gymId: widget.gymId, dateKey: dayKey(_day))),
    );
    final now = DateTime.now();
    final isToday =
        _day.year == now.year && _day.month == now.month && _day.day == now.day;
    return ListView(
      padding: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 6.h),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(
                () => _day = DateTime(_day.year, _day.month, _day.day - 1),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(
                isToday
                    ? L.t('Today', 'اليوم')
                    : '${weekdayName(_day.weekday)} ${_day.day}/${_day.month}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
            ),
            IconButton(
              onPressed: isToday
                  ? null
                  : () => setState(
                      () =>
                          _day = DateTime(_day.year, _day.month, _day.day + 1),
                    ),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        list.when(
          loading: () =>
              const Center(child: CircularProgressIndicator(color: Hp.orange)),
          error: (e, _) => Text(
            L.t('Could not load check-ins.', 'ما قدرنا نحمّل الحضور.'),
            style: Hp.caption,
          ),
          data: (rows) {
            if (rows.isEmpty) {
              return Padding(
                padding: EdgeInsets.only(top: 4.h),
                child: Text(
                  L.t(
                    'No player check-ins this day.',
                    'ما في حضور لاعبين هاليوم.',
                  ),
                  textAlign: TextAlign.center,
                  style: Hp.caption,
                ),
              );
            }
            DateTime? t(Map<String, dynamic> r) =>
                DateTime.tryParse('${r['checkedInAt'] ?? ''}')?.toLocal();
            rows.sort(
              (a, b) => (t(a) ?? DateTime(0)).compareTo(t(b) ?? DateTime(0)),
            );
            return Column(
              children: [
                Text(
                  L.t('${rows.length} players', '${rows.length} لاعب'),
                  style: Hp.title,
                ),
                for (final r in rows)
                  ListTile(
                    dense: true,
                    title: Text('${r['playerName'] ?? ''}'),
                    subtitle: Text(
                      [
                        if (t(r) != null)
                          L.t('Arrived ', 'وصل ') +
                              formatClock(TimeOfDay.fromDateTime(t(r)!)),
                        r['auto'] == true
                            ? L.t('automatic (location)', 'تلقائي (الموقع)')
                            : L.t('by reception', 'من الاستقبال'),
                      ].join(' · '),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
