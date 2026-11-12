import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/design/nexus_tokens.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../../smart_workout/models/routine_model.dart';
import '../../../smart_workout/presentation/screens/workout_log_screen.dart';
import '../../../smart_workout/providers/coach_plan_provider.dart';
import '../../../smart_workout/providers/workout_history_provider.dart';
import '../../../user/models/user_model.dart';
import '../../providers/coach_monitoring_provider.dart';

const _weekdays = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];

String _dayLabel(String code) => switch (code) {
  'MON' => L.t('Mon', 'الإثنين'),
  'TUE' => L.t('Tue', 'الثلاثاء'),
  'WED' => L.t('Wed', 'الأربعاء'),
  'THU' => L.t('Thu', 'الخميس'),
  'FRI' => L.t('Fri', 'الجمعة'),
  'SAT' => L.t('Sat', 'السبت'),
  'SUN' => L.t('Sun', 'الأحد'),
  _ => code,
};

String _playerName(UserModel p) {
  final n = '${p.firstName ?? ''} ${p.lastName ?? ''}'.trim();
  return n.isEmpty ? p.email : n;
}

/// «شو ماشي عليه اللاعب هلأ؟» — the plan the player actually trains from,
/// whoever made it, with every day's exercises as the player sees them.
///
/// The training tab used to show the plan's settings and the coach's own
/// day slots only. A player on their own plan (built in «جهّز خطتك», a
/// custom split, or edited exercise by exercise) had no exercises on their
/// coach's screen at all, and a player who edited the coach's plan showed the
/// coach's original. This reads the same sources the player's app does:
/// - coach plan → appData/coach_plan with the player's edits on top
/// - own plan → their setup + the plan engine + their edits
/// - AI Tracking week (aiTracking/ai_plan), when they built one.
class CoachPlayerFollowedPlan extends ConsumerWidget {
  final UserModel player;

  const CoachPlayerFollowedPlan({super.key, required this.player});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = player.uid;
    final prefs =
        ref.watch(playerPlanSourceProvider(uid)).asData?.value ??
        const PlanPrefs();
    final setup = ref.watch(playerSplitSetupProvider(uid)).asData?.value;
    final mods =
        ref.watch(playerRoutineModificationsProvider(uid)).asData?.value ??
        const <String, RoutineModel>{};
    final aiPlan = ref.watch(playerAiTrackingPlanProvider(uid)).asData?.value;

    final days = <_PlanDay>[];
    if (prefs.isCoach) {
      final plan = ref.watch(playerEffectiveCoachPlanProvider(uid));
      for (final code in _weekdays) {
        final r = plan?.routineFor(code);
        if (r == null) continue;
        days.add(
          _PlanDay(
            _dayLabel(code),
            r.routineName,
            r,
            edited: mods.containsKey(r.id),
          ),
        );
      }
    } else if ((setup?.splitType ?? '').isNotEmpty) {
      final plan =
          ref.watch(playerGeneratedPlanProvider(uid)).asData?.value ?? const [];
      final routines = ref.watch(playerShownRoutinesProvider(uid));
      for (final d in plan.take(7)) {
        if (d.isRest) {
          days.add(_PlanDay(d.dayName, L.t('Rest', 'راحة'), null));
          continue;
        }
        final r = routines[d.assignedRoutineId];
        days.add(
          _PlanDay(
            d.dayName,
            r?.routineName ?? d.title,
            r,
            edited:
                d.assignedRoutineId != null &&
                mods.containsKey(d.assignedRoutineId),
          ),
        );
      }
    }

    final String sourceTitle;
    final String sourceNote;
    if (prefs.isCoach) {
      sourceTitle = L.t('Following your plan', 'ماشي على خطتك إلو');
      sourceNote = [
        if ((prefs.templateName ?? '').isNotEmpty)
          L.t(
            'Template: ${prefs.templateName}',
            'القالب: ${prefs.templateName}',
          ),
        prefs.lockedByCoach
            ? L.t(
                "Locked: they can't change it",
                'مقفولة: ما بيقدر يعدّل عليها',
              )
            : L.t(
                'They can edit it; their edits show below',
                'بيقدر يعدّل عليها، وتعديلاته بتبين تحت',
              ),
      ].join(' · ');
    } else if (days.isNotEmpty) {
      sourceTitle = L.t('Following their own plan', 'ماشي على خطة بناها لحاله');
      sourceNote = L.t(
        'Built by the player in the app — the exact exercises they see.',
        'بناها اللاعب من التطبيق — هاي نفس التمارين اللي بتطلعله.',
      );
    } else {
      sourceTitle = L.t('No plan yet', 'ما عنده خطة لسا');
      sourceNote = L.t(
        "They haven't set up their own plan and aren't on yours. Their logged workouts still show in the workout log.",
        'ما جهّز خطة لحاله ومش ماشي على خطتك. التمارين اللي بيسجلها بتبين بسجل التمارين.',
      );
    }

    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(4.w, 1.5.h, 4.w, 0.5.h),
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph(
                prefs.isCoach
                    ? PhosphorIconsDuotone.headset
                    : PhosphorIconsDuotone.userCircle,
                size: 18.sp,
                color: Hp.ink,
              ),
              SizedBox(width: 2.w),
              Expanded(child: Text(sourceTitle, style: Hp.title)),
            ],
          ),
          SizedBox(height: 0.6.h),
          Text(
            sourceNote,
            style: NxType.caption.copyWith(color: Hp.muted, height: 1.4),
          ),
          if (days.isNotEmpty) ...[
            SizedBox(height: 1.2.h),
            for (final d in days) _PlanDayTile(day: d),
          ],
          if (aiPlan != null && !aiPlan.isEmpty) ...[
            SizedBox(height: 1.6.h),
            Text(
              L.t('Their AI Tracking week', 'أسبوعه من «تتبّع الذكاء»'),
              style: Hp.title,
            ),
            SizedBox(height: 0.4.h),
            Text(
              L.t(
                'A separate week the player made on the AI Tracking page. Sessions trained from it show in the log too.',
                'أسبوع منفصل عمله اللاعب من صفحة تتبّع الذكاء. التمارين اللي بيلعبها منه بتبين بالسجل كمان.',
              ),
              style: NxType.caption.copyWith(color: Hp.muted, height: 1.4),
            ),
            SizedBox(height: 1.h),
            for (final code in _weekdays)
              if (aiPlan.routineFor(code) case final r?)
                _PlanDayTile(day: _PlanDay(_dayLabel(code), r.routineName, r)),
          ],
        ],
      ),
    );
  }
}

class _PlanDay {
  final String day;
  final String title;
  final RoutineModel? routine;
  final bool edited;
  const _PlanDay(this.day, this.title, this.routine, {this.edited = false});
}

class _PlanDayTile extends ConsumerWidget {
  final _PlanDay day;
  const _PlanDayTile({required this.day});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = day.routine;
    final unit = ref.watch(weightUnitProvider);
    final header = Row(
      children: [
        SizedBox(
          width: 18.w,
          child: Text(
            day.day,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.caption.copyWith(
              color: Hp.muted,
              fontWeight: NxType.emphasis,
            ),
          ),
        ),
        Expanded(
          child: Text(
            day.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: r == null ? Hp.muted : Hp.ink,
            ),
          ),
        ),
        if (day.edited)
          Container(
            margin: EdgeInsetsDirectional.only(start: 1.w),
            padding: EdgeInsets.symmetric(horizontal: 2.w, vertical: 0.2.h),
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: NxRadius.pillAll,
            ),
            child: Text(
              L.t('Edited by player', 'عدّلها اللاعب'),
              style: NxType.caption.copyWith(
                color: Hp.orangeText,
                fontWeight: NxType.emphasis,
              ),
            ),
          ),
        if (r != null)
          Padding(
            padding: EdgeInsetsDirectional.only(start: 1.w),
            child: Text(
              '${r.exercises.length}',
              style: NxType.caption.copyWith(color: Hp.muted),
            ),
          ),
      ],
    );
    if (r == null || r.exercises.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 1.h),
        child: header,
      );
    }
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Material(
        type: MaterialType.transparency,
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsetsDirectional.only(start: 18.w, bottom: 1.h),
          iconColor: Hp.muted,
          collapsedIconColor: Hp.muted,
          title: header,
          children: [
            for (final ex in r.exercises)
              Padding(
                padding: EdgeInsets.only(bottom: 0.6.h),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        ex.shownName,
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${ex.sets} × ${ex.reps}'
                      '${ex.weight > 0 ? ' · ${unit.show(ex.weight)} ${unit.word}' : ''}',
                      style: NxType.caption.copyWith(color: Hp.muted),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The player's training record on their coach's screen: the last 30 days in
/// numbers, the latest workouts from either plan, and the way into the full
/// log. Replaces a placeholder that only said "Activity History Area".
class CoachPlayerRecentWorkouts extends ConsumerWidget {
  final UserModel player;

  const CoachPlayerRecentWorkouts({super.key, required this.player});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(playerWorkoutHistoryProvider(player.uid));
    final history = [...?async.asData?.value]
      ..sort((a, b) => (b.timestampIso ?? '').compareTo(a.timestampIso ?? ''));
    final denied = '${async.error}'.contains('permission-denied');

    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final month = history
        .where((s) => s.timestamp != null && s.timestamp!.isAfter(cutoff))
        .toList();
    final fromCoach = month.where((s) => s.isFromCoach).length;
    final sets = month.fold<int>(0, (n, s) => n + s.completedSets);
    final planned = month.fold<int>(0, (n, s) => n + s.totalSets);
    final pain = month.where((s) => s.painExercises.isNotEmpty).length;

    void openLog() => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => WorkoutLogScreen(
          playerId: player.uid,
          playerName: _playerName(player),
        ),
      ),
    );

    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: NxType.heading.copyWith(
              color: Hp.ink,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: NxType.caption.copyWith(color: Hp.muted),
          ),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.5.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (async.isLoading && !async.hasValue)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator(color: Hp.orange)),
            )
          else if (denied)
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(3.w),
              decoration: BoxDecoration(
                color: Hp.warnBg,
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Text(
                L.t(
                  "This player isn't assigned to you. Their workout log is visible to their own coach only.",
                  'هذا اللاعب مش مسند إلك. سجل تمارينه بيشوفه كوتشه المسؤول بس.',
                ),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.ink,
                  height: 1.4,
                ),
              ),
            )
          else ...[
            Container(
              padding: EdgeInsets.all(4.w),
              decoration: Hp.card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(L.t('Last 30 days', 'آخر 30 يوم'), style: Hp.title),
                  SizedBox(height: 1.2.h),
                  Row(
                    children: [
                      stat('${month.length}', L.t('Workouts', 'تمارين')),
                      stat(
                        planned == 0
                            ? '-'
                            : '${(sets * 100 / planned).round()}%',
                        L.t('Sets done', 'الجولات المنجزة'),
                      ),
                      stat(
                        '$fromCoach/${month.length - fromCoach}',
                        L.t('Yours / own', 'خطتك / خطته'),
                      ),
                      stat('$pain', L.t('With pain', 'فيها ألم')),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(height: 2.h),
            Text(L.t('Latest workouts', 'آخر التمارين'), style: Hp.title),
            SizedBox(height: 1.h),
            if (history.isEmpty)
              Text(
                L.t('No workouts logged yet.', 'ما سجّل ولا تمرين لسا.'),
                style: NxType.caption.copyWith(color: Hp.muted),
              )
            else
              for (final s in history.take(5)) _sessionRow(context, s),
          ],
          SizedBox(height: 1.5.h),
          GestureDetector(
            onTap: denied ? null : openLog,
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(vertical: 1.6.h),
              decoration: BoxDecoration(
                color: denied ? Hp.fill : Hp.ink,
                borderRadius: BorderRadius.circular(3.w),
              ),
              alignment: Alignment.center,
              child: Text(
                L.t('Open the full workout log', 'افتح سجل التمارين كامل'),
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: denied ? Hp.muted : Colors.white,
                ),
              ),
            ),
          ),
          SizedBox(height: 4.h),
        ],
      ),
    );
  }

  Widget _sessionRow(BuildContext context, CompletedSession s) {
    final t = s.timestamp;
    final date = t == null
        ? s.date
        : DateFormat(
            'EEE d MMM',
            Localizations.localeOf(context).languageCode,
          ).format(t);
    final notes = [
      date,
      '${s.completedSets}/${s.totalSets} ${L.t('sets', 'جولة')}',
      '${s.durationMinutes} ${L.t('min', 'د')}',
      ?sessionFeelLabel(s.feedbackRating),
    ].join(' · ');
    return Container(
      margin: EdgeInsets.only(bottom: 1.h),
      padding: EdgeInsets.all(3.w),
      decoration: Hp.card,
      child: Row(
        children: [
          Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: s.isFromCoach ? Hp.orangeBg : Hp.fill,
              borderRadius: BorderRadius.circular(3.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(
              s.isFromCoach
                  ? PhosphorIconsDuotone.headset
                  : PhosphorIconsDuotone.barbell,
              size: 15.sp,
              color: s.isFromCoach ? Hp.orangeText : Hp.ink,
            ),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.routineName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                  ),
                ),
                Text(
                  notes,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NxType.caption.copyWith(color: Hp.muted),
                ),
                if (s.painExercises.isNotEmpty)
                  Text(
                    '${L.t('Pain in', 'ألم في')}: '
                    '${s.painExercises.map(cleanExerciseName).join('، ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NxType.caption.copyWith(
                      color: Hp.danger,
                      fontWeight: NxType.emphasis,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
