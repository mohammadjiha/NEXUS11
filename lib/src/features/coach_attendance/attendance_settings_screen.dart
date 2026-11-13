import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/home_palette.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import '../spotter/gym_location_picker_screen.dart';
import 'coach_attendance_data.dart';

/// The club's attendance rules, set by its owner/admin (or a super admin).
/// The server reads them on every sample and clamps each value.
class AttendanceSettingsScreen extends ConsumerStatefulWidget {
  const AttendanceSettingsScreen({super.key, required this.gymId});
  final String gymId;

  @override
  ConsumerState<AttendanceSettingsScreen> createState() =>
      _AttendanceSettingsScreenState();
}

class _AttendanceSettingsScreenState
    extends ConsumerState<AttendanceSettingsScreen> {
  AttendanceSettings? _s;
  bool _saving = false;

  Future<void> _save() async {
    final s = _s;
    if (s == null) return;
    setState(() => _saving = true);
    try {
      await ref.read(attendanceRepositoryProvider).setSettings(widget.gymId, s);
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Saved', 'انحفظت الإعدادات'));
      Navigator.of(context).pop();
    } on Exception catch (e) {
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Could not save: $e', 'ما انحفظت: $e'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(attendanceSettingsProvider(widget.gymId));
    final s = _s ?? loaded.asData?.value;
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(title: Text(L.t('Attendance rules', 'إعدادات الحضور'))),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.all(4.w),
              children: [
                _Section(L.t('Club location', 'موقع النادي'), [
                  Text(
                    L.t(
                      'Attendance is measured against the club location and '
                          'radius set on the map.',
                      'الحضور بينحسب حسب موقع النادي ونصف القطر اللي على الخريطة.',
                    ),
                    style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      icon: const Icon(Icons.map_rounded),
                      label: Text(
                        L.t(
                          'Set location and radius',
                          'حدّد الموقع ونصف القطر',
                        ),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              GymLocationPickerScreen(gymId: widget.gymId),
                        ),
                      ),
                    ),
                  ),
                ]),
                _Section(L.t('Club opening hours', 'ساعات فتح النادي'), [
                  ListTile(
                    title: Text(
                      L.t(
                        'Set weekly opening hours',
                        'حدّد ساعات فتح وإغلاق النادي',
                      ),
                    ),
                    subtitle: Text(
                      L.t(
                        'Separate from each coach’s shift.',
                        'مستقلة عن جدول دوام كل كوتش.',
                      ),
                    ),
                    trailing: const Icon(Icons.schedule),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ScheduleEditorScreen(
                          gymId: widget.gymId,
                          coachUid: '',
                          coachName: '',
                          clubOpeningHours: true,
                        ),
                      ),
                    ),
                  ),
                ]),
                _Section(L.t('Coaches', 'المدربين'), [
                  _MinutesField(
                    label: L.t(
                      'Minutes inside to confirm arrival',
                      'دقائق البقاء لتأكيد الدخول',
                    ),
                    value: s.coachEntryConfirmMin,
                    min: 1,
                    max: 60,
                    onChanged: (v) => setState(() => _s = _copy(s, entry: v)),
                  ),
                  _MinutesField(
                    label: L.t(
                      'Grace after leaving (same shift if back)',
                      'مهلة الخروج المؤقت (إذا رجع بيضل نفس الدوام)',
                    ),
                    value: s.coachExitGraceMin,
                    min: 5,
                    max: 240,
                    onChanged: (v) => setState(() => _s = _copy(s, grace: v)),
                  ),
                  _MinutesField(
                    label: L.t('Late grace', 'سماحية التأخير'),
                    value: s.lateGraceMin,
                    min: 0,
                    max: 60,
                    onChanged: (v) => setState(() => _s = _copy(s, late: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      L.t(
                        'Time away inside the shift is paid',
                        'وقت الخروج المؤقت بينحسب من الدوام',
                      ),
                    ),
                    value: s.breakPaid,
                    onChanged: (v) =>
                        setState(() => _s = _copy(s, breakPaid: v)),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      L.t(
                        'Count all time outside the shift as overtime',
                        'كل الوقت خارج الدوام بينحسب إضافي',
                      ),
                    ),
                    subtitle: Text(
                      L.t(
                        'Off: overtime counts only when you approve it.',
                        'إذا مطفي: الإضافي بينحسب بس لما توافق عليه.',
                      ),
                    ),
                    value: s.overtimeCountAll,
                    onChanged: (v) =>
                        setState(() => _s = _copy(s, overtimeAll: v)),
                  ),
                ]),
                _Section(L.t('Players', 'اللاعبين'), [
                  _MinutesField(
                    label: L.t(
                      'Continuous minutes inside for attendance',
                      'دقائق البقاء المتواصل لتسجيل الحضور',
                    ),
                    value: s.playerConfirmMin,
                    min: 5,
                    max: 120,
                    onChanged: (v) => setState(() => _s = _copy(s, player: v)),
                  ),
                  _MinutesField(
                    label: L.t(
                      'Grace after a player leaves',
                      'مهلة خروج اللاعب',
                    ),
                    value: s.playerExitGraceMin,
                    min: 2,
                    max: 60,
                    onChanged: (v) =>
                        setState(() => _s = _copy(s, playerGrace: v)),
                  ),
                ]),
                SizedBox(height: 2.h),
                ElevatedButton(
                  onPressed: _saving || _s == null ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    foregroundColor: Hp.onOrange,
                    padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  ),
                  child: Text(L.t('Save', 'حفظ')),
                ),
              ],
            ),
    );
  }

  AttendanceSettings _copy(
    AttendanceSettings s, {
    int? entry,
    int? grace,
    int? late,
    int? player,
    int? playerGrace,
    bool? breakPaid,
    bool? overtimeAll,
  }) => AttendanceSettings(
    coachEntryConfirmMin: entry ?? s.coachEntryConfirmMin,
    coachExitGraceMin: grace ?? s.coachExitGraceMin,
    lateGraceMin: late ?? s.lateGraceMin,
    playerConfirmMin: player ?? s.playerConfirmMin,
    playerExitGraceMin: playerGrace ?? s.playerExitGraceMin,
    breakPaid: breakPaid ?? s.breakPaid,
    overtimeCountAll: overtimeAll ?? s.overtimeCountAll,
  );
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.8.h),
          ...children,
        ],
      ),
    );
  }
}

/// A number of minutes with − / + steps.
class _MinutesField extends StatelessWidget {
  const _MinutesField({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });
  final String label;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  int get _step => max > 60 ? 5 : 1;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.4.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5.sp, color: Hp.inkSoft),
            ),
          ),
          IconButton(
            tooltip: L.t('Less', 'أقل'),
            onPressed: value > min
                ? () => onChanged((value - _step).clamp(min, max))
                : null,
            icon: const Icon(Icons.remove_circle_outline),
          ),
          SizedBox(
            width: 16.w,
            child: Text(
              formatMinutes(value),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
          ),
          IconButton(
            tooltip: L.t('More', 'أكثر'),
            onPressed: value < max
                ? () => onChanged((value + _step).clamp(min, max))
                : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
    );
  }
}

/// A coach's weekly hours: for each day, zero or more periods. Set by the
/// club's owner/admin; attendance, lateness and early leave are computed
/// against these hours.
class ScheduleEditorScreen extends ConsumerStatefulWidget {
  const ScheduleEditorScreen({
    super.key,
    required this.gymId,
    required this.coachUid,
    required this.coachName,
    this.clubOpeningHours = false,
  });
  final String gymId;
  final String coachUid;
  final String coachName;
  final bool clubOpeningHours;

  @override
  ConsumerState<ScheduleEditorScreen> createState() =>
      _ScheduleEditorScreenState();
}

class _ScheduleEditorScreenState extends ConsumerState<ScheduleEditorScreen> {
  Map<int, List<ShiftPeriod>>? _days;
  bool _saving = false;

  Map<int, List<ShiftPeriod>> _copyOf(WeeklySchedule s) => {
    for (var w = 1; w <= 7; w++) w: [...s.on(w)],
  };

  Future<ShiftPeriod?> _pickPeriod(ShiftPeriod? current) async {
    final start = await showTimePicker(
      context: context,
      helpText: L.t('Shift starts', 'بداية الدوام'),
      initialTime: current?.start ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (start == null || !mounted) return null;
    final end = await showTimePicker(
      context: context,
      helpText: L.t('Shift ends', 'نهاية الدوام'),
      initialTime: current?.end ?? const TimeOfDay(hour: 17, minute: 0),
    );
    if (end == null) return null;
    if (start == end) return null;
    return ShiftPeriod(start, end);
  }

  Future<void> _add(int w) async {
    final limit = widget.clubOpeningHours ? 2 : 4;
    if ((_days?[w]?.length ?? 0) >= limit) {
      AppSnackbar.auto(
        context,
        L.t('Up to $limit periods per day', 'أقصى عدد فترات باليوم: $limit'),
      );
      return;
    }
    final p = await _pickPeriod(null);
    if (p == null || !mounted) return;
    setState(() => _days![w] = [..._days![w]!, p]);
  }

  Future<void> _edit(int w, int i) async {
    final p = await _pickPeriod(_days![w]![i]);
    if (p == null || !mounted) return;
    setState(() => _days![w]![i] = p);
  }

  void _copyToAll(int w) {
    setState(() {
      for (var d = 1; d <= 7; d++) {
        if (d != w) _days![d] = [..._days![w]!];
      }
    });
  }

  Future<void> _save() async {
    final days = _days;
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (days == null || me == null) return;
    if (WeeklySchedule(days).hasOverlap) {
      AppSnackbar.auto(
        context,
        L.t(
          'Periods overlap; check overnight hours too.',
          'في تداخل بين الفترات؛ تأكد كمان من الدوام بعد نص الليل.',
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.clubOpeningHours) {
        await ref
            .read(attendanceRepositoryProvider)
            .setOpeningHours(widget.gymId, WeeklySchedule(days), setBy: me.uid);
      } else {
        await ref
            .read(attendanceRepositoryProvider)
            .setSchedule(
              widget.gymId,
              widget.coachUid,
              WeeklySchedule(days),
              setBy: me.uid,
            );
      }
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Hours saved', 'انحفظت ساعات الدوام'));
      Navigator.of(context).pop();
    } on Exception catch (e) {
      if (!mounted) return;
      AppSnackbar.auto(context, L.t('Could not save: $e', 'ما انحفظت: $e'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = widget.clubOpeningHours
        ? ref.watch(clubOpeningHoursProvider(widget.gymId))
        : ref.watch(
            coachScheduleProvider((gymId: widget.gymId, uid: widget.coachUid)),
          );
    if (_days == null && loaded.hasValue) {
      _days = _copyOf(loaded.requireValue);
    }
    final days = _days;
    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        title: Text(
          widget.clubOpeningHours
              ? L.t('Club opening hours', 'ساعات فتح النادي')
              : L.t(
                  'Hours — ${widget.coachName}',
                  'ساعات دوام ${widget.coachName}',
                ),
        ),
      ),
      body: days == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.all(4.w),
              children: [
                Text(
                  L.t(
                    'Add one or more periods per day. A day with none is a day '
                        'off. A period that ends before it starts runs past '
                        'midnight.',
                    'ضيف فترة أو أكثر لكل يوم. اليوم الفاضي عطلة. إذا الفترة '
                        'بتخلص قبل ما تبلش يعني بتكمّل بعد نص الليل.',
                  ),
                  style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                ),
                SizedBox(height: 1.2.h),
                for (final w in kWeekOrder)
                  Container(
                    margin: EdgeInsets.only(bottom: 1.h),
                    padding: EdgeInsets.symmetric(
                      horizontal: 3.w,
                      vertical: 1.h,
                    ),
                    decoration: Hp.card,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                weekdayName(w),
                                style: TextStyle(
                                  fontSize: 13.5.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Hp.ink,
                                ),
                              ),
                            ),
                            if (days[w]!.isNotEmpty)
                              IconButton(
                                tooltip: L.t(
                                  'Copy to every day',
                                  'انسخ لكل الأيام',
                                ),
                                onPressed: () => _copyToAll(w),
                                icon: const Icon(Icons.copy_all_rounded),
                              ),
                            IconButton(
                              tooltip: L.t('Add period', 'ضيف فترة'),
                              onPressed: () => _add(w),
                              icon: const Icon(Icons.add_rounded),
                            ),
                          ],
                        ),
                        if (days[w]!.isEmpty)
                          Text(
                            L.t('Day off', 'عطلة'),
                            style: TextStyle(fontSize: 12.sp, color: Hp.muted),
                          ),
                        for (var i = 0; i < days[w]!.length; i++)
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => _edit(w, i),
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      vertical: 0.6.h,
                                    ),
                                    child: Text(
                                      days[w]![i].label +
                                          (days[w]![i].overnight
                                              ? L.t(
                                                  ' (next day)',
                                                  ' (لليوم اللي بعده)',
                                                )
                                              : ''),
                                      style: TextStyle(
                                        fontSize: 13.sp,
                                        fontWeight: FontWeight.w700,
                                        color: Hp.inkSoft,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: L.t('Remove', 'احذف'),
                                onPressed: () =>
                                    setState(() => days[w]!.removeAt(i)),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Hp.danger,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                SizedBox(height: 1.h),
                ElevatedButton(
                  onPressed: _saving ? null : _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
                    foregroundColor: Hp.onOrange,
                    padding: EdgeInsets.symmetric(vertical: 1.6.h),
                  ),
                  child: Text(L.t('Save hours', 'احفظ ساعات الدوام')),
                ),
              ],
            ),
    );
  }
}
