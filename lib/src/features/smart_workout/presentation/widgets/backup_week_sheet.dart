import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../models/routine_model.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/week_pool_provider.dart';
import '../../services/backup_week.dart';
import '../../services/plan_explainer.dart' show routineMinutes;
import '../../services/week_pool_engine.dart' show weekStartSaturday;

String weekdayLabel(DateTime d) => L.t(
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][d.weekday - 1],
      const ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'][
          d.weekday - 1],
    );

/// «الجدول الاحتياطي» — fewer days this week: pick how many, see the merged
/// sessions, take it. [remaining] — the workouts still to do; [openDays] —
/// the days left to do them in.
Future<void> openBackupWeek(
  BuildContext context, {
  required List<RoutineModel> remaining,
  required List<DateTime> openDays,
}) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(6.w)),
      ),
      builder: (_) =>
          _BackupWeekSheet(remaining: remaining, openDays: openDays),
    );

class _BackupWeekSheet extends ConsumerStatefulWidget {
  const _BackupWeekSheet({required this.remaining, required this.openDays});
  final List<RoutineModel> remaining;
  final List<DateTime> openDays;

  @override
  ConsumerState<_BackupWeekSheet> createState() => _BackupWeekSheetState();
}

class _BackupWeekSheetState extends ConsumerState<_BackupWeekSheet> {
  int? _days;

  int get _max => [widget.openDays.length, widget.remaining.length - 1]
      .reduce((a, b) => a < b ? a : b);

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(splitSetupDataProvider).value;
    final now = DateTime.now();
    final max = _max;
    final busy = setup?.busyWeekDays ?? 0;
    final days = (_days ?? (busy > 0 ? busy : max)).clamp(1, max < 1 ? 1 : max);
    final start = weekStartSaturday(now);
    final week = max < 1
        ? null
        : backupWeekOf(
            remaining: widget.remaining,
            openDays: widget.openDays,
            days: days,
            sessionMinutes: setup?.sessionMinutesOn(now) ?? 0,
            idSuffix:
                '${start.year}${start.month.toString().padLeft(2, '0')}${start.day.toString().padLeft(2, '0')}',
          );

    void take() {
      if (week == null) return;
      final all = ref.read(weekRoutinesProvider);
      final left = {for (final r in widget.remaining) r.id};
      ref.read(splitSetupDataProvider.notifier).setBackupWeek({
        'weekStart': start.toIso8601String(),
        'keepIds': [
          for (final r in all)
            if (!left.contains(r.id)) r.id,
        ],
        'sessions': [for (final r in week.sessions) r.toJson()],
        'days': [for (final d in week.days) d.toIso8601String()],
        'left': week.left,
      });
      if (busy == 0) {
        ref.read(splitSetupDataProvider.notifier).setBusyWeekDays(days);
      }
      AppSnackbar.success(
        context,
        L.t('Backup week on — next week your usual plan is back.',
            'الجدول الاحتياطي شغّال — الأسبوع الجاي بترجع خطتك العادية.'),
      );
      Navigator.pop(context);
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(5.w, 2.4.h, 5.w, 3.h),
        children: [
          Text(
            L.t('A busy week', 'أسبوع مشغول'),
            style: TextStyle(
                fontSize: 18.sp, fontWeight: FontWeight.w900, color: Ax.ink),
          ),
          SizedBox(height: 0.5.h),
          Text(
            L.t(
              '${widget.remaining.length} workouts left, ${widget.openDays.length} days. How many days can you come?',
              'باقي ${widget.remaining.length} تمارين و${widget.openDays.length} أيام. كم يوم بتقدر تجي؟',
            ),
            style: TextStyle(fontSize: 13.5.sp, color: Ax.muted, height: 1.45),
          ),
          SizedBox(height: 1.6.h),
          if (max < 1)
            Text(
              L.t('No days left this week.', 'ما ضل أيام هالأسبوع.'),
              style: TextStyle(fontSize: 14.sp, color: Ax.ink),
            )
          else
            Wrap(
              spacing: 2.w,
              children: [
                for (var n = 1; n <= max; n++)
                  ChoiceChip(
                    selected: n == days,
                    selectedColor: Ax.orangeBg,
                    label: Text(
                      L.t('$n ${n == 1 ? 'day' : 'days'}',
                          n == 1 ? 'يوم واحد' : n == 2 ? 'يومين' : '$n أيام'),
                      style: TextStyle(
                          fontSize: 14.sp, fontWeight: FontWeight.w800),
                    ),
                    onSelected: (_) => setState(() => _days = n),
                  ),
              ],
            ),
          if (week != null) ...[
            SizedBox(height: 2.h),
            Text(
              L.t(
                'The key exercises of the missed workouts move into these — never two sessions a day, within your session time, and no muscle two days in a row.',
                'أهم تمارين الحصص اللي ما رح تلحقها بتنضاف لهدول — بدون حصتين بيوم، على قد وقت حصتك، وبدون نفس العضلة يومين ورا بعض.',
              ),
              style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.45),
            ),
            SizedBox(height: 1.4.h),
            for (final (i, r) in week.sessions.indexed)
              _SessionCard(
                day: week.days[i],
                routine: r,
                moved: week.moved[r.id] ?? const [],
              ),
            if (week.left.isNotEmpty) ...[
              SizedBox(height: 0.6.h),
              Text(
                L.t('Left out this week: ', 'بيضلّوا هالأسبوع: ') +
                    week.left.map(cleanExerciseName).join(L.isAr ? '، ' : ', '),
                style:
                    TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.45),
              ),
            ],
            SizedBox(height: 2.h),
            FilledButton(
              onPressed: take,
              style: FilledButton.styleFrom(
                backgroundColor: Ax.orange,
                padding: EdgeInsets.symmetric(vertical: 1.7.h),
              ),
              child: Text(
                L.t('Use this backup week', 'اعتمد الجدول الاحتياطي'),
                style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.onOrange),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.day,
    required this.routine,
    required this.moved,
  });
  final DateTime day;
  final RoutineModel routine;
  final List<String> moved;

  @override
  Widget build(BuildContext context) => Container(
        margin: EdgeInsets.only(bottom: 1.h),
        padding: EdgeInsets.all(3.5.w),
        decoration: BoxDecoration(
          color: Ax.fill,
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    routine.routineName,
                    style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.ink),
                  ),
                ),
                Text(
                  '${weekdayLabel(day)} · ${L.t('~${routineMinutes(routine)} min', '~${routineMinutes(routine)} د')}',
                  style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Ax.muted),
                ),
              ],
            ),
            SizedBox(height: 0.4.h),
            Text(
              L.t('${routine.exercises.length} exercises',
                  '${routine.exercises.length} تمارين'),
              style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
            ),
            if (moved.isNotEmpty)
              Text(
                '+ ${moved.map(cleanExerciseName).join(L.isAr ? '، ' : ', ')}',
                style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Ax.orangeText,
                    height: 1.4),
              ),
          ],
        ),
      );
}
