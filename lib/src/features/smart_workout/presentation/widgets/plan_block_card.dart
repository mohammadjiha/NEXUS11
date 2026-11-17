import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/design/home_palette.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/progression_engine.dart' show LighterWeekReason;
import '../../services/training_conditions.dart';
import '../../services/workout_plan_engine.dart';
import 'temporary_modes_sheet.dart';

/// Where the player is in their training block — "Block 2 · week 3 of 5",
/// the lighter week when it comes, what the block is about (muscle or
/// heavy) — and, once they have trained long and often enough and their
/// lifts went up, an offer to move up a level. Under it, the temporary
/// situations (sick, travelling, Ramadan).
///
/// Only for the app's own plan: a coach's plan follows the coach.
///
/// [embedded] draws it without a card of its own, as the top of the
/// workout tab's «خطتك» card (PlanOverviewCard).
class PlanBlockCard extends ConsumerStatefulWidget {
  const PlanBlockCard({super.key, this.embedded = false});

  final bool embedded;

  /// Whether it has anything to show — the same test its build makes.
  static bool shows(WidgetRef ref) {
    final prefs = ref.watch(planSourceProvider).asData?.value;
    if (prefs != null && prefs.isCoach) return false;
    final setup = ref.watch(splitSetupDataProvider).value;
    return setup != null &&
        setup.planStartDate != null &&
        setup.experienceLevel.isNotEmpty;
  }

  @override
  ConsumerState<PlanBlockCard> createState() => _PlanBlockCardState();
}

class _PlanBlockCardState extends ConsumerState<PlanBlockCard> {
  /// Weeks on the plan and sessions logged before a level-up is offered —
  /// and the lifts must have gone up over the last three blocks
  /// (liftsProgressed).
  static const _levelUpRules = {
    'beginner': (next: 'intermediate', weeks: 12, sessions: 30),
    'intermediate': (next: 'advanced', weeks: 40, sessions: 110),
  };

  /// "Not yet" for [level], recently (it comes back kLevelOfferAgainDays
  /// later). Kept with the setup, so it holds on every phone.
  bool _dismissed(SplitSetupData setup, String level, DateTime now) {
    final at = setup.levelUpDismissedAt;
    return setup.levelUpDismissedFor == level &&
        at != null &&
        now.difference(at).inDays < kLevelOfferAgainDays;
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

    // Level-up: long enough on the plan, trained often enough, the lifts
    // went up — and not while stepped down for a while (that has its own
    // way back) or coming back from a break.
    final level = WorkoutPlanEngine.normalizeLevel(setup.experienceLevel);
    final rule = _levelUpRules[level];
    var offerLevelUp = false;
    if (rule != null &&
        setup.levelBefore.isEmpty &&
        ref.watch(comebackProvider) == null &&
        !_dismissed(setup, level, now)) {
      final weeks = now.difference(start).inDays ~/ 7;
      if (weeks >= rule.weeks) {
        final history = ref.watch(workoutHistoryProvider);
        final sessions = history
            .where((s) => s.timestamp?.isAfter(start) ?? false)
            .length;
        offerLevelUp =
            sessions >= rule.sessions && liftsProgressed(history, now);
      }
    }
    // Over the months (intermediate and advanced): muscle and heavy blocks
    // take turns, and the main lifts move on every few blocks.
    final emphasis = WorkoutPlanEngine.blockEmphasis(pos.block, level,
        ref.watch(trainingProfileProvider).normalizedGoal);
    final liftsNew = WorkoutPlanEngine.mainLiftsChange(pos.block, level);

    final weekNo = pos.week + 1;
    // Weeks the block was extended (block_progress.dart): the training week
    // and the calendar week differ by that much.
    final extended = SplitSetupDataNotifier.extensionsNow(setup, now);
    // The 5th week is the review point: the sets are cut only when the
    // block calls for it (lighterWeekReason), and the player can choose
    // either way.
    final fullDeload = !pos.deload || ref.watch(lighterWeekNeededProvider);
    final why = pos.deload ? ref.watch(lighterWeekReasonProvider) : null;
    final keptGoing = pos.deload && setup.keepGoingBlock == pos.block;
    final whyLine = switch (why) {
      LighterWeekReason.sick => L.t('Why: a sick day this block.',
          'السبب: يوم مرض بهالدورة.'),
      LighterWeekReason.tired => L.t('Why: your weekly check-in said tired.',
          'السبب: المراجعة الأسبوعية قالت إنك تعبان.'),
      LighterWeekReason.pain => L.t('Why: pain on a set this block.',
          'السبب: ألم بجولة بهالدورة.'),
      LighterWeekReason.formBreak => L.t(
          'Why: form slipped on sets this block.',
          'السبب: الأداء تراجع بجولات بهالدورة.'),
      LighterWeekReason.plateau => L.t(
          'Why: a lift stopped moving this block.',
          'السبب: تمرين وقف تقدّمه بهالدورة.'),
      LighterWeekReason.notEnoughData => L.t(
          'Why: not enough in this block yet to say it is going well.',
          'السبب: ما في بيانات كفاية بهالدورة لنقول إنها ماشية منيح.'),
      null => '',
    };
    final title = pos.deload
        ? (fullDeload
            ? L.t('Lighter week', 'أسبوع خفيف')
            : L.t('Easier week', 'أسبوع أهدى'))
        : L.t('Block ${pos.block + 1} · training week $weekNo of ${WorkoutPlanEngine.blockWeeks}',
            'الدورة ${pos.block + 1} · أسبوع التمرين $weekNo من ${WorkoutPlanEngine.blockWeeks}');
    final calendarLine = extended == 0
        ? ''
        : L.t(
            'Calendar week ${weekNo + extended} of the block: extended by $extended week${extended == 1 ? '' : 's'} because a week had fewer than half its sessions. Nothing to make up.',
            'أسبوع التقويم ${weekNo + extended} من الدورة: انمدّت $extended أسبوع لأن أسبوع كان فيه أقل من نص حصصه. ما في شي تعوّضه.');
    final blockLine = [
      if (calendarLine.isNotEmpty) calendarLine,
      if (emphasis == 'heavy')
        L.t('A heavy block: each main lift at 4-6 reps, with longer rest.',
            'دورة قوة: كل تمرين أساسي 4-6 تكرارات أثقل، وراحة أطول.'),
      if (emphasis == 'muscle' && pos.block > 0)
        L.t('A muscle block: the usual ranges, more reps.',
            'دورة تضخيم: التكرارات المعتادة، عدد أكثر.'),
      if (liftsNew)
        L.t('New main lifts this block — start light and find your weights.',
            'تمارين أساسية جديدة هالدورة — ابدأ خفيف ولاقي أوزانك.'),
    ].join(' ');
    final sub = pos.deload && !fullDeload
        ? L.t(
            keptGoing
                ? 'You chose to train as usual this week, one more rep in reserve on each set. A new block starts next week.'
                : 'Same sets this week, one more rep in reserve on each — no sign of fatigue, pain or a plateau this block, so no need to cut sets. A new block starts next week.',
            keptGoing
                ? 'اخترت تكمّل عادي هالأسبوع، مع تكرار زيادة بالاحتياط بكل جولة. الأسبوع الجاي بتبلّش دورة جديدة.'
                : 'نفس الجولات هالأسبوع، بس خلّي تكرار زيادة بالاحتياط بكل جولة — ما في علامات تعب أو ألم أو ثبات بهالدورة، فما في داعي تنقّص جولات. الأسبوع الجاي بتبلّش دورة جديدة.')
        : pos.deload
        ? L.t(
            'Fewer sets this week, same exercises and weights — your body catches up and comes back stronger. A new block starts next week.',
            'جولات أقل هالأسبوع بنفس التمارين والأوزان — جسمك بيتعافى وبيرجع أقوى. الأسبوع الجاي بتبلّش دورة جديدة.')
        : pos.week == WorkoutPlanEngine.blockWeeks - 2
            ? L.t('Last building week — next week is lighter.',
                'آخر أسبوع قوي — الأسبوع الجاي خفيف.')
            : L.t(
                'Main lifts stay the same so your progress shows; the other exercises change every new block.',
                'التمارين الأساسية بتضل نفسها عشان يبيّن تقدّمك، والباقي بيتغيّر مع كل دورة جديدة.');

    final body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: pos.deload ? Ax.blueBg : Hp.blueBg,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: pos.deload
                    ? AppGlyph(
                        PhosphorIconsDuotone.flowerLotus,
                        size: 15.sp,
                        color: Ax.blueText,
                      )
                    : AppIcon(AppIcons.planCycle, size: 7.w, tintable: false),
              ),
              SizedBox(width: 2.8.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Ax.ink,
                      ),
                    ),
                    Text(
                      _levelName(level),
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w700,
                        color: Ax.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 1.4.h),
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
                              ? (pos.deload ? Ax.blue : Hp.blue)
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
          if (pos.deload && fullDeload && whyLine.isNotEmpty) ...[
            SizedBox(height: 0.6.h),
            Text(
              whyLine,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: Ax.inkSoft,
                height: 1.4,
              ),
            ),
          ],
          // Not offered after pain or a sick day: those are reasons to ease
          // off, not preferences.
          if (pos.deload &&
              ((fullDeload &&
                      why != LighterWeekReason.pain &&
                      why != LighterWeekReason.sick) ||
                  keptGoing))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => ref
                    .read(splitSetupDataProvider.notifier)
                    .keepGoingThisBlock(on: !keptGoing),
                child: Text(
                  keptGoing
                      ? L.t('Back to the lighter week', 'رجّعني للأسبوع الخفيف')
                      : L.t('I feel good — train as usual this week',
                          'حاسس حالي منيح — بكمّل عادي هالأسبوع'),
                ),
              ),
            ),
          if (blockLine.isNotEmpty && !pos.deload) ...[
            SizedBox(height: 0.6.h),
            Text(
              blockLine,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w800,
                color: Ax.inkSoft,
                height: 1.4,
              ),
            ),
          ],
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
                      'You have trained steadily for a while and your lifts went up. Moving up brings more volume and more exercise choices — a new block starts.',
                      'إلك فترة ملتزم وأوزانك طلعت. المستوى الأعلى بيعطيك حجم أكبر وتمارين أكثر — وبتبلّش دورة جديدة.',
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
                              .levelUp(rule.next),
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
                        onPressed: () => ref
                            .read(splitSetupDataProvider.notifier)
                            .dismissLevelUp(level),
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
          SizedBox(height: 1.8.h),
          const TemporaryModesRow(),
        ],
      );
    if (widget.embedded) return body;
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: pos.deload ? Ax.blue : Ax.line),
      ),
      child: body,
    );
  }
}
