import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/providers/shared_preferences_provider.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/workout_plan_engine.dart';

/// Where the player is in their training block — "Block 2 · week 3 of 5",
/// the lighter week when it comes — and, once they have trained long and
/// often enough, an offer to move up a level.
///
/// Only for the app's own plan: a coach's plan follows the coach.
class PlanBlockCard extends ConsumerStatefulWidget {
  const PlanBlockCard({super.key});

  @override
  ConsumerState<PlanBlockCard> createState() => _PlanBlockCardState();
}

class _PlanBlockCardState extends ConsumerState<PlanBlockCard> {
  static const _dismissKey = 'level_up_dismissed_';

  /// Weeks on the plan and sessions logged before a level-up is offered.
  static const _levelUpRules = {
    'beginner': (next: 'intermediate', weeks: 12, sessions: 30),
    'intermediate': (next: 'advanced', weeks: 40, sessions: 110),
  };

  bool _dismissed(String level) {
    try {
      return ref.read(sharedPreferencesProvider).getBool('$_dismissKey$level') ??
          false;
    } catch (_) {
      return false;
    }
  }

  void _dismiss(String level) {
    try {
      ref.read(sharedPreferencesProvider).setBool('$_dismissKey$level', true);
    } catch (_) {}
    setState(() {});
  }

  String _levelName(String level) => switch (level) {
        'intermediate' => L.t('Intermediate', 'متوسط'),
        'advanced' => L.t('Advanced', 'متقدم'),
        _ => L.t('Beginner', 'مبتدئ'),
      };

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(planSourceProvider).asData?.value;
    if (prefs != null && prefs.isCoach) return const SizedBox.shrink();
    final setup = ref.watch(splitSetupDataProvider).value;
    final start = setup?.planStartDate;
    if (setup == null || start == null || setup.experienceLevel.isEmpty) {
      return const SizedBox.shrink();
    }
    final now = DateTime.now();
    final pos = WorkoutPlanEngine.blockOf(setup.blockAnchor, now);

    // Level-up: long enough on the plan, and trained often enough.
    final level = WorkoutPlanEngine.normalizeLevel(setup.experienceLevel);
    final rule = _levelUpRules[level];
    var offerLevelUp = false;
    if (rule != null && !_dismissed(level)) {
      final weeks = now.difference(start).inDays ~/ 7;
      if (weeks >= rule.weeks) {
        final sessions = ref
            .watch(workoutHistoryProvider)
            .where((s) => s.timestamp?.isAfter(start) ?? false)
            .length;
        offerLevelUp = sessions >= rule.sessions;
      }
    }

    final weekNo = pos.week + 1;
    final title = pos.deload
        ? L.t('Lighter week', 'أسبوع خفيف')
        : L.t('Block ${pos.block + 1} · week $weekNo of ${WorkoutPlanEngine.blockWeeks}',
            'الدورة ${pos.block + 1} · الأسبوع $weekNo من ${WorkoutPlanEngine.blockWeeks}');
    final sub = pos.deload
        ? L.t(
            'Fewer sets this week, same exercises and weights — your body catches up and comes back stronger. A new block starts next week.',
            'جولات أقل هالأسبوع بنفس التمارين والأوزان — جسمك بيتعافى وبيرجع أقوى. الأسبوع الجاي بتبلّش دورة جديدة.')
        : pos.week == WorkoutPlanEngine.blockWeeks - 2
            ? L.t('Last building week — next week is lighter.',
                'آخر أسبوع قوي — الأسبوع الجاي خفيف.')
            : L.t(
                'Main lifts stay the same so your progress shows; the other exercises change every new block.',
                'التمارين الأساسية بتضل نفسها عشان يبيّن تقدّمك، والباقي بيتغيّر مع كل دورة جديدة.');

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: pos.deload ? Ax.blue : Ax.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                pos.deload ? Icons.spa_rounded : Icons.stacked_line_chart_rounded,
                size: 17.sp,
                color: pos.deload ? Ax.blueText : Ax.orangeText,
              ),
              SizedBox(width: 2.4.w),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Ax.ink,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.h),
          // The block's five weeks, the current one filled.
          Row(
            children: [
              for (int w = 0; w < WorkoutPlanEngine.blockWeeks; w++) ...[
                Expanded(
                  child: Container(
                    height: 0.7.h,
                    decoration: BoxDecoration(
                      color: w < pos.week
                          ? Ax.ink
                          : w == pos.week
                              ? (pos.deload ? Ax.blue : Ax.orange)
                              : Ax.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
                if (w < WorkoutPlanEngine.blockWeeks - 1) SizedBox(width: 1.w),
              ],
            ],
          ),
          SizedBox(height: 1.h),
          Text(
            sub,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w600,
              color: Ax.muted,
              height: 1.4,
            ),
          ),
          if (offerLevelUp && rule != null) ...[
            SizedBox(height: 1.6.h),
            Container(
              padding: EdgeInsets.all(3.4.w),
              decoration: BoxDecoration(
                color: Ax.goodBg,
                borderRadius: BorderRadius.circular(3.4.w),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    L.t('Ready for ${_levelName(rule.next)}?',
                        'صرت جاهز لمستوى ${_levelName(rule.next)}؟'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.goodText,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  Text(
                    L.t(
                      'You have trained steadily for a while. Moving up brings more volume and more exercise choices.',
                      'إلك فترة ملتزم بالتمرين. المستوى الأعلى بيعطيك حجم أكبر وتمارين أكثر.',
                    ),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: Ax.inkSoft,
                      height: 1.4,
                    ),
                  ),
                  SizedBox(height: 1.2.h),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () => ref
                              .read(splitSetupDataProvider.notifier)
                              .setExperienceLevel(rule.next),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Ax.ink,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.symmetric(vertical: 1.3.h),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3.w),
                            ),
                          ),
                          child: Text(
                            L.t('Move me up', 'نقّلني'),
                            style: TextStyle(
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 2.w),
                      TextButton(
                        onPressed: () => _dismiss(level),
                        style: TextButton.styleFrom(
                          foregroundColor: Ax.muted,
                        ),
                        child: Text(
                          L.t('Not yet', 'لسا'),
                          style: TextStyle(
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
