import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gym/models/exercise_model.dart';
import '../../../profile/data/body_data.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/cycle_review_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/weekly_review_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/workout_plan_engine.dart';
import 'training_profile_form.dart';

/// The cycle review sheet for block [block] (see cycle_review_provider.dart).
Future<void> showCycleReviewSheet(BuildContext context, int block) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _CycleReviewSheet(block: block),
  );
}

class _CycleReviewSheet extends ConsumerStatefulWidget {
  const _CycleReviewSheet({required this.block});

  final int block;

  @override
  ConsumerState<_CycleReviewSheet> createState() => _CycleReviewSheetState();
}

class _CycleReviewSheetState extends ConsumerState<_CycleReviewSheet> {
  String? _progress; // 'yes' | 'some' | 'no'
  bool? _timeChanged;
  final Set<String> _swap = {};
  String? _goal;
  int? _step; // the player's choice; null = the recommendation
  bool _saving = false;

  static const _maxSwaps = 4;

  /// The assistance exercises of the player's own plan (the first exercise
  /// of each muscle in a day is its main lift — that one stays).
  List<String> _assistance() {
    final result = ref.read(workoutPlanResultProvider);
    final routines = ref.read(generatedRoutinesProvider);
    final catalog =
        ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    final muscleOf = <String, String>{
      for (final e in catalog.entries)
        for (final ex in e.value) ex.name: e.key,
    };
    final out = <String>[];
    final seenIds = <String>{};
    for (final d in result.days) {
      final id = d.assignedRoutineId;
      if (d.isRest || id == null || !seenIds.add(id)) continue;
      final r = routines[id];
      if (r == null) continue;
      final firstOf = <String>{};
      for (final e in r.exercises) {
        final m = muscleOf[e.name] ?? e.muscleGroup ?? '';
        if (firstOf.add(m)) continue; // the main lift of this muscle
        if (!out.contains(e.name)) out.add(e.name);
      }
    }
    return out;
  }

  Future<void> _save(CycleSummary s, int step, bool coachPlan) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null || _progress == null) return;
    setState(() => _saving = true);
    final setup = ref.read(splitSetupDataProvider).value;
    final goalNext = _goal ??
        canonicalBodyGoal((setup?.trainingGoal ?? '').isNotEmpty
            ? setup!.trainingGoal
            : ref.read(bodyMetricsProvider).asData?.value.goal);
    try {
      await ref.read(cycleReviewRepositoryProvider).save(
            uid,
            block: widget.block,
            summary: s,
            goalProgress: _progress!,
            timeChanged: _timeChanged ?? false,
            swapOut: coachPlan ? const [] : _swap.toList(),
            goalNext: goalNext,
            volumeStep: coachPlan ? 0 : step,
          );
      if (!coachPlan) {
        ref.read(splitSetupDataProvider.notifier).applyCycleReview(
              volumeStep: step,
              swapOut: _swap.toList(),
              swapBlock: widget.block + 1,
              // The goal is the one on the body data now (below); any old
              // separate training goal is cleared.
              trainingGoal: '',
            );
      }
      if (_goal != null) {
        await ref.read(bodyMetricsProvider.notifier).updateMetrics(goal: _goal);
      }
      if (!mounted) return;
      AppSnackbar.success(
        context,
        coachPlan
            ? L.t('Saved — your coach will see it.', 'انحفظت — مدربك رح يشوفها.')
            : L.t('Your next block is ready.', 'دورتك الجاية جاهزة.'),
      );
      Navigator.of(context).pop();
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.cycle_review_sheet');
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.error(
          context, L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(splitSetupDataProvider).value ?? SplitSetupData();
    final coachPlan =
        ref.watch(planSourceProvider).asData?.value.isCoach ?? false;
    final range = blockRange(setup.blockAnchor, widget.block);
    final summary = cycleSummaryOf(
      history: ref.watch(workoutHistoryProvider),
      reviews: ref.watch(recentWeeklyReviewsProvider).asData?.value ?? const [],
      start: range.start,
      end: range.end,
      plannedPerWeek: coachPlan ? 0 : setup.daysPerWeek,
    );
    final recommended =
        _progress == null ? 0 : recommendedVolumeStep(_progress!, summary);
    final step = _step ?? recommended;
    final assistance = coachPlan ? const <String>[] : _assistance();
    String d(DateTime x) => '${x.day}/${x.month}';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.92,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        children: [
          Text(
            L.t('Block ${widget.block + 1} review', 'مراجعة الدورة ${widget.block + 1}'),
            style: Ax.title,
          ),
          Text(
            '${d(range.start)} – ${d(range.end.subtract(const Duration(days: 1)))}',
            style: Ax.caption,
          ),
          SizedBox(height: 1.6.h),
          _summaryCard(summary),

          _q(L.t('Did you get closer to your goal?', 'قرّبت من هدفك هالدورة؟')),
          _chips<String>(
            selected: _progress,
            options: {
              'yes': L.t('Yes, clearly', 'أكيد'),
              'some': L.t('A little', 'شوي'),
              'no': L.t('Not really', 'لا'),
            },
            onTap: (v) => setState(() {
              _progress = v;
              _step = null; // back to the recommendation for the new answer
            }),
          ),

          _q(L.t('Has your time or your days changed?',
              'تغيّر وقتك أو أيامك؟')),
          _chips<bool>(
            selected: _timeChanged,
            options: {
              false: L.t('No', 'لا'),
              true: L.t('Yes', 'آه'),
            },
            onTap: (v) => setState(() => _timeChanged = v),
          ),
          if (_timeChanged ?? false) ...[
            SizedBox(height: 1.2.h),
            Text(L.t('Time per session', 'وقت الحصة'),
                style: Ax.body.copyWith(fontWeight: FontWeight.w800)),
            SizedBox(height: 0.6.h),
            _chips<int>(
              selected: setup.sessionMinutes,
              options: {
                30: L.t('30 min', '30 د'),
                45: L.t('45 min', '45 د'),
                60: L.t('60 min', '60 د'),
                90: L.t('90 min', '90 د'),
                0: L.t('No limit', 'بلا حد'),
              },
              onTap: (v) => ref
                  .read(splitSetupDataProvider.notifier)
                  .setSessionMinutes(v),
            ),
            SizedBox(height: 1.h),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const TrainingProfileScreen()),
                ),
                icon: const AppGlyph(PhosphorIconsDuotone.calendarBlank),
                label: Text(L.t('Change your free days', 'عدّل أيامك الفاضية')),
              ),
            ),
          ],

          if (!coachPlan && assistance.isNotEmpty) ...[
            _q(L.t('Swap any exercises for the next block?',
                'بدك تبدّل تمارين بالدورة الجاية؟')),
            Text(
              L.t(
                'Up to $_maxSwaps. The main lifts stay so your progress shows; assistance exercises change every block anyway.',
                'لحد $_maxSwaps. التمارين الأساسية بتضل عشان يبيّن تقدّمك، والمساعدة أصلاً بتتغيّر كل دورة.',
              ),
              style: Ax.caption.copyWith(height: 1.45),
            ),
            SizedBox(height: 0.8.h),
            for (final n in assistance)
              CheckboxListTile(
                value: _swap.contains(n),
                activeColor: Ax.orange,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(cleanExerciseName(n), style: Ax.body),
                onChanged: (on) => setState(() {
                  if ((on ?? false) && _swap.length < _maxSwaps) {
                    _swap.add(n);
                  } else {
                    _swap.remove(n);
                  }
                }),
              ),
          ],

          _q(L.t('Your goal for the next block', 'هدفك للدورة الجاية')),
          _chips<String>(
            selected: _goal ??
                canonicalBodyGoal(setup.trainingGoal.isNotEmpty
                    ? setup.trainingGoal
                    : ref.watch(bodyMetricsProvider).asData?.value.goal),
            options: {for (final g in kBodyGoals) g: bodyGoalLabel(g)},
            onTap: (v) => setState(() => _goal = v),
          ),

          if (!coachPlan && _progress != null) ...[
            _q(L.t('Volume for the next block', 'الحجم بالدورة الجاية')),
            Container(
              padding: EdgeInsets.all(3.6.w),
              decoration: BoxDecoration(
                color: Ax.blueBg,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              child: Text(
                _why(recommended, summary),
                style: Ax.caption.copyWith(
                  color: Ax.blueText,
                  fontWeight: FontWeight.w700,
                  height: 1.5,
                ),
              ),
            ),
            SizedBox(height: 1.h),
            _chips<int>(
              selected: step,
              options: {
                -1: L.t('A bit lighter', 'أخف شوي'),
                0: L.t('The same', 'نفس الشي'),
                1: L.t('A bit more', 'أكثر شوي'),
              },
              onTap: (v) => setState(() => _step = v),
            ),
          ],
          if (coachPlan) ...[
            SizedBox(height: 2.h),
            Text(
              L.t('Your coach builds your plan — they\'ll see these answers.',
                  'مدربك هو اللي ببني خطتك — رح يشوف أجوبتك.'),
              style: Ax.caption,
            ),
          ],
          SizedBox(height: 3.h),
          ElevatedButton(
            onPressed: _progress != null && !_saving
                ? () => _save(summary, step, coachPlan)
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: Ax.orange,
              disabledBackgroundColor: Ax.line,
              elevation: 0,
              padding: EdgeInsets.symmetric(vertical: 2.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: Text(
              coachPlan
                  ? L.t('Save', 'احفظ')
                  : L.t('Start the next block', 'جهّز الدورة الجاية'),
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: _progress != null ? Ax.onOrange : Ax.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _why(int recommended, CycleSummary s) => switch (recommended) {
        -1 => L.t(
            'Suggested: a bit lighter — ${s.fatiguedWeeks} of your weeks were hard. Recovering is what lets the next block work.',
            'المقترح: أخف شوي — ${s.fatiguedWeeks} من أسابيعك كانت متعبة. التعافي هو اللي بيخلّي الدورة الجاية تنفع.',
          ),
        1 => L.t(
            'Suggested: a bit more — you trained, slept and recovered well, and the goal still isn\'t moving enough. One more set on each muscle\'s main exercise.',
            'المقترح: أكثر شوي — تمرّنت ونمت وتعافيت منيح، والهدف لسا مش ماشي كفاية. جولة زيادة على التمرين الأساسي لكل عضلة.',
          ),
        _ => L.t(
            'Suggested: the same — keep what is working.',
            'المقترح: نفس الشي — كمّل على اللي ماشي.',
          ),
      };

  Widget _summaryCard(CycleSummary s) {
    String pct(double c) {
      final p = (c * 100).round();
      return p >= 0 ? '+$p%' : '$p%';
    }

    return Container(
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Ax.fill,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.planned > 0
                ? L.t('${s.done} of ${s.planned} sessions',
                    '${s.done} من ${s.planned} حصة')
                : L.t('${s.done} sessions', '${s.done} حصة'),
            style: Ax.heading,
          ),
          SizedBox(height: 0.6.h),
          if (s.lifts.isEmpty)
            Text(
              L.t('Not enough sessions to compare the lifts yet.',
                  'ما في جلسات كفاية لنقارن الأوزان.'),
              style: Ax.caption,
            )
          else ...[
            Text(
              L.t('${s.liftsUp} lifts went up, ${s.liftsDown} slipped',
                  '${s.liftsUp} تمارين طلعت، ${s.liftsDown} نزلت'),
              style: Ax.caption,
            ),
            SizedBox(height: 0.6.h),
            for (final (n, c) in s.lifts.take(3))
              Text(
                '${cleanExerciseName(n)}  \u2066${pct(c)}\u2069',
                style: Ax.body.copyWith(fontWeight: FontWeight.w700),
              ),
          ],
          if (s.reviewedWeeks > 0) ...[
            SizedBox(height: 0.6.h),
            Text(
              L.t('Hard weeks: ${s.fatiguedWeeks} of ${s.reviewedWeeks} checked in',
                  'أسابيع متعبة: ${s.fatiguedWeeks} من ${s.reviewedWeeks} راجعتها'),
              style: Ax.caption,
            ),
          ],
        ],
      ),
    );
  }

  Widget _q(String text) => Padding(
        padding: EdgeInsets.only(top: 2.4.h, bottom: 1.h),
        child: Text(text, style: Ax.heading),
      );

  Widget _chips<T>({
    required T? selected,
    required Map<T, String> options,
    required ValueChanged<T> onTap,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final e in options.entries)
          GestureDetector(
            onTap: () => onTap(e.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: selected == e.key ? Ax.orange : Ax.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                e.value,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: selected == e.key ? Ax.onOrange : Ax.inkSoft,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
