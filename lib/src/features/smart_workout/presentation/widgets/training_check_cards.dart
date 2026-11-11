import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/presentation/widgets/body_data_sheet.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../../user/data/user_repository.dart';
import '../../models/injury_catalog.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/cycle_review_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/weekly_review_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/return_guide.dart';
import '../../services/training_conditions.dart';
import '../../services/workout_plan_engine.dart';
import 'cycle_review_sheet.dart';
import 'plan_suggestions_panel.dart' show muscleReliefProvider;
import 'quick_check_sheets.dart';
import 'temporary_modes_sheet.dart' show travelKitLabel;
import 'training_profile_form.dart';

part 'training_check_cards/check_card.dart';

/// The three training check-ins on the workout home, in the order they
/// matter: the automatic plan on hold for the coach, the training profile
/// still to fill in, and the weekly check-in when one is open.
class TrainingCheckCards extends ConsumerWidget {
  const TrainingCheckCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final setup = ref.watch(splitSetupDataProvider).value;
    final prefs =
        ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();
    final ownPlan = !prefs.isCoach &&
        setup != null &&
        setup.experienceLevel.isNotEmpty;
    final onHold = ref.watch(autoPlanOnHoldProvider);
    final health = ref.watch(healthScreenProvider).asData?.value;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final injuries = health?.knownInjuryAreas ?? const <String>[];
    final injuryNames = [
      for (final id in injuries) injuryLabel(id, ar: isAr),
    ].join(isAr ? '، ' : ', ');
    // How it went in the weekly check-ins since it was reported.
    final reviews =
        ref.watch(recentWeeklyReviewsProvider).asData?.value ?? const [];
    final since = health?.at;
    final latest = reviews.isEmpty ? null : reviews.first;
    final latestAt = latest?.createdAt;
    final injuryWorse = injuries.isNotEmpty &&
        latest?.injuryStatus == 'worse' &&
        !(since != null && latestAt != null && latestAt.isBefore(since));
    final injuryBetter =
        injuries.isNotEmpty && injuryBetterTwice(reviews, since);
    // Healed lately: its movements are back, lighter, for two weeks.
    final returning = health?.returningInjuries() ?? const <String>[];
    final returnUntil = health?.healedAt
        ?.add(const Duration(days: kInjuryReturnDays));
    final reviewWeek = ref.watch(weeklyReviewDueProvider);
    final cycleBlock = ref.watch(cycleReviewDueProvider);
    // Kept loaded so a session started from here already knows which
    // muscles are on a lighter week.
    ref.watch(muscleReliefProvider);

    // The plan questionnaire — the body basics and the training profile as
    // one (plan_questionnaire_provider.dart). One card while something is
    // missing, a card for a sore area reported since, and once it is
    // complete a quiet line with when it was last updated.
    final q = ref.watch(planQuestionnaireProvider);
    final qMissing = q.loaded && q.hasPlan && !q.complete;
    final qPain = q.loaded && q.hasPlan && q.review == QReview.pain;

    // ── Over the months (training_conditions.dart) ──
    final now = DateTime.now();
    // The setup, or an empty one (every card below needs ownPlan, which
    // means there is a setup).
    final st = setup ?? SplitSetupData();
    final comeback = ownPlan ? ref.watch(comebackProvider) : null;
    final notifier = ref.read(splitSetupDataProvider.notifier);
    if (ownPlan) {
      // Back after a break: the way back starts a block of its own. And
      // what has run out (Ramadan past its day) is put away.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (comeback?.pending ?? false) notifier.startNewBlockToday();
        notifier.settleExpired();
        // The block moves on by the weeks trained, not the calendar alone
        // (block_progress.dart). Only once the log has loaded: an empty
        // list is "not loaded yet" as much as "nothing done".
        final times = sessionTimes(ref.read(workoutHistoryProvider));
        if (times.isNotEmpty) notifier.settleBlock(times);
      });
    }
    final level = WorkoutPlanEngine.normalizeLevel(st.experienceLevel);
    bool recently(DateTime? at) =>
        at != null && now.difference(at).inDays < kLevelOfferAgainDays;
    final block = WorkoutPlanEngine.blockOf(st.blockAnchor, now).block;
    final steppedDown = st.levelBefore.isNotEmpty;
    final offerRestore =
        ownPlan && steppedDown && block > st.levelDownBlock;
    final offerDownBreak = ownPlan &&
        level != 'beginner' &&
        !steppedDown &&
        (comeback?.longBreak ?? false) &&
        !recently(st.levelDownDismissedAt);
    final planStart = st.planStartDate;
    final planDays = planStart == null ? 0 : now.difference(planStart).inDays;
    final completion =
        ownPlan ? recentCompletion(ref.watch(workoutHistoryProvider)) : null;
    final offerDownHeavy = ownPlan &&
        !offerDownBreak &&
        level != 'beginner' &&
        !steppedDown &&
        comeback == null &&
        planDays >= 70 &&
        completion != null &&
        completion < kLowCompletion &&
        !recently(st.levelDownDismissedAt);
    final lowerLevel = level == 'advanced' ? 'intermediate' : 'beginner';
    // Plain values for the texts below (no null checks inside them).
    final monthsAway = (comeback?.gapDays ?? 0) ~/ 30;
    final completionPct = ((completion ?? 0) * 100).round();
    String until(DateTime d) => '${d.day}/${d.month}';
    final sick = ownPlan && st.sickOn(now);
    final travel = ownPlan && st.travelOn(now);
    final ramadan = ownPlan && st.ramadanOn(now);
    // «رجعت بعد انقطاع؟» — a week or more since the last session, and not
    // yet answered for this break (the answers carry its first day).
    final times = ownPlan
        ? sessionTimes(ref.watch(workoutHistoryProvider))
        : const <DateTime>[];
    final lastDay = times.isEmpty ? null : DateUtils.dateOnly(times.first);
    final idle =
        lastDay == null ? 0 : DateUtils.dateOnly(now).difference(lastDay).inDays;
    final askBack = ownPlan &&
        !sick &&
        lastDay != null &&
        idle >= kToldBreakDays &&
        !(st.comebackFrom != null &&
            DateUtils.isSameDay(st.comebackFrom, lastDay));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sick)
          _CheckCard(
            icon: PhosphorIconsDuotone.thermometer,
            tone: _Tone.warn,
            title: L.t('You are sick — rest', 'إنت مريض — ارتاح'),
            body: L.t(
              'No training until ${until(st.sickUntil!)}. The week after comes back lighter (85 % of your weights). Fever or a chest infection: no training at all.',
              'ما في تمرين لحد ${until(st.sickUntil!)}. الأسبوع اللي بعده بيرجع أخف (85% من أوزانك). إذا عندك حرارة أو التهاب بالصدر، لا تتمرّن أبداً.',
            ),
            action: L.t("I'm better", 'طبت'),
            onTap: notifier.endSick,
          ),
        if (askBack)
          _CheckCard(
            icon: PhosphorIconsDuotone.handWaving,
            tone: _Tone.blue,
            title: L.t('Back after a break?', 'راجع بعد انقطاع؟'),
            body: L.t(
              '$idle days since your last workout. Two quick questions and the way back fits how you are — lighter at first, or your coach takes a look.',
              'صرلك $idle يوم بدون تمرين. سؤالين سريعين وبنرتّبلك الرجعة على قدّك — أخف بالأول، أو مدربك بيراجعها.',
            ),
            action: L.t('Answer two questions', 'جاوب سؤالين'),
            onTap: () => _answerComeback(context, ref, lastDay, idle),
          ),
        if (comeback != null && !sick && !askBack)
          _CheckCard(
            icon: comeback.fromSick
                ? PhosphorIconsDuotone.bandaids
                : PhosphorIconsDuotone.handWaving,
            tone: _Tone.blue,
            title: comeback.fromSick
                ? L.t('A lighter week after being sick',
                    'أسبوع أخف بعد المرض')
                : comeback.pending
                    ? L.t('Welcome back!', 'أهلاً برجعتك!')
                    : L.t('Coming back gradually until ${until(comeback.until)}',
                        'رجوع تدريجي لحد ${until(comeback.until)}'),
            body: comeback.fromSick
                ? L.t(
                    'Until ${until(comeback.until)} your weights are at 85 % of last time. If the symptoms come back, rest.',
                    'لحد ${until(comeback.until)} أوزانك 85% من آخر مرة. إذا رجعت الأعراض، ارتاح.',
                  )
                : L.t(
                    '${comeback.pending ? 'You were away ${comeback.gapDays} days, so we come back step by step: ' : ''}for two weeks your weights are at ${comeback.percent} % of last time${comeback.setDrop > 0 ? ', one set fewer' : ''}${comeback.rirPlus > 0 ? ', one more rep in reserve' : ''}${comeback.pending ? ', and a new block has started' : ''}. Then the increases come back as usual.',
                    '${comeback.pending ? 'غبت ${comeback.gapDays} يوم، فبنرجع بالتدريج: ' : ''}لأسبوعين أوزانك ${comeback.percent}% من آخر مرة${comeback.setDrop > 0 ? '، وجولة أقل' : ''}${comeback.rirPlus > 0 ? '، وعدّة زيادة بالخزان' : ''}${comeback.pending ? '، وبلّشنا دورة جديدة' : ''}. بعدها بترجع الزيادة عادي.',
                  ),
          ),
        if (offerDownBreak)
          _CheckCard(
            icon: PhosphorIconsDuotone.arrowDown,
            tone: _Tone.orange,
            title: L.t('Start one block at an easier level?',
                'نبلّش دورة بمستوى أسهل؟'),
            body: L.t(
              'After $monthsAway months off, one block at ${_levelName(lowerLevel)} rebuilds the base safely. When it ends, we offer to bring your level back.',
              'بعد $monthsAway شهور غياب، دورة وحدة بمستوى ${_levelName(lowerLevel)} بترجعلك الأساس بأمان. لما تخلص، بنعرض نرجّع مستواك.',
            ),
            action: L.t('Yes, an easier block', 'إيه، دورة أسهل'),
            onTap: notifier.stepDownLevel,
            secondary: L.t('No, keep my level', 'لا، بكمّل بمستواي'),
            onSecondary: notifier.dismissLevelDown,
          ),
        if (offerDownHeavy)
          _CheckCard(
            icon: PhosphorIconsDuotone.slidersHorizontal,
            tone: _Tone.orange,
            title: L.t('Is the plan too much?', 'الخطة تقيلة عليك؟'),
            body: L.t(
              'Your last 8 sessions finished $completionPct % of their sets. ${_levelName(lowerLevel)} may fit better for now — you can go back any time.',
              'آخر 8 حصص خلّصت $completionPct% من جولاتها بس. مستوى ${_levelName(lowerLevel)} ممكن يناسبك أكثر هلّق — وبتقدر ترجع وقت ما بدك.',
            ),
            action: L.t('Try ${_levelName(lowerLevel)}',
                'جرّب ${_levelName(lowerLevel)}'),
            onTap: notifier.stepDownLevel,
            secondary: L.t('No, keep my level', 'لا، بكمّل بمستواي'),
            onSecondary: notifier.dismissLevelDown,
          ),
        if (offerRestore)
          _CheckCard(
            icon: PhosphorIconsDuotone.arrowUp,
            tone: _Tone.orange,
            title: L.t(
                'Back to ${_levelName(st.levelBefore)}?',
                'نرجّع مستواك ${_levelName(st.levelBefore)}؟'),
            body: L.t(
              'You finished a block at ${_levelName(level)}. Ready to go back up? A new block starts at your level.',
              'خلّصت دورة بمستوى ${_levelName(level)}. جاهز ترجع؟ بتبلّش دورة جديدة بمستواك.',
            ),
            action: L.t('Bring it back', 'رجّعه'),
            onTap: notifier.restoreLevel,
            secondary: L.t('After the next block', 'بعد الدورة الجاية'),
            onSecondary: notifier.postponeRestore,
          ),
        if (travel)
          _CheckCard(
            icon: PhosphorIconsDuotone.suitcase,
            tone: _Tone.blue,
            title: L.t('Travel plan until ${until(st.travelUntil!)}',
                'خطة سفر لحد ${until(st.travelUntil!)}'),
            body: L.t(
              'Your exercises use what you have with you (${_kitText(st.travelKit)}). Back to the gym plan when you are back.',
              'تمارينك صارت بالمتوفّر معك (${_kitText(st.travelKit)}). بترجع خطة النادي لما ترجع.',
            ),
            action: L.t("I'm back", 'رجعت'),
            onTap: notifier.endTravel,
          ),
        if (ramadan)
          _CheckCard(
            icon: PhosphorIconsDuotone.moon,
            tone: _Tone.blue,
            title: L.t('Ramadan mode until ${until(st.ramadanUntil!)}',
                'وضع رمضان لحد ${until(st.ramadanUntil!)}'),
            body: L.t(
              'Shorter sessions (45 min), one exercise fewer and a rep more in reserve. Best time: 1½–2 hours after iftar, and drink plenty of water.',
              'حصص أقصر (45 دقيقة)، تمرين أقل وعدّة زيادة بالخزان. أحسن وقت: ساعة ونص لساعتين بعد الإفطار، واشرب مي منيح.',
            ),
            action: L.t('Ramadan is over', 'خلص رمضان'),
            onTap: notifier.endRamadan,
          ),
        if (qMissing)
          _CheckCard(
            icon: PhosphorIconsDuotone.clipboardText,
            tone: _Tone.orange,
            title: L.t('Complete your training questionnaire',
                'كمّل استبيانك التدريبي'),
            body: L.t(
              'Missing: ${q.missingText}. Your plan is built from it — only these are asked, what you answered is kept.',
              'ناقص: ${q.missingText}. خطتك بتنبني منه — بنسألك بس عن الناقص، واللي جاوبته محفوظ.',
            ),
            action: L.t('Complete it', 'كمّله'),
            onTap: () =>
                openPlanQuestionnaire(context, mode: QuestionnaireMode.missing),
          ),
        if (qPain)
          _CheckCard(
            icon: PhosphorIconsDuotone.bandaids,
            tone: _Tone.warn,
            title: L.t('You reported pain — ${q.painArea}',
                'سجّلت ألم — ${q.painArea}'),
            body: L.t(
              'Those movements are already out for two weeks. If it is an injury, update your health check so your coach looks first.',
              'التمارين اللي بتضغط عليه طلعت من خطتك أسبوعين. إذا إصابة، حدّث فحصك الصحي عشان مدربك يراجع أول.',
            ),
            action: L.t('Review', 'راجع'),
            onTap: () =>
                openPlanQuestionnaire(context, mode: QuestionnaireMode.review),
          ),
        // An injury the plan trains around (no hold): what it does about
        // it, how the weekly check-ins say it is going, and how to say it
        // has healed.
        if (ownPlan && !onHold && injuries.isNotEmpty)
          if (injuryBetter)
            _CheckCard(
              icon: PhosphorIconsDuotone.trendUp,
              tone: _Tone.orange,
              title: L.t('Your injury is better two weeks running',
                  'إصابتك أحسن أسبوعين ورا بعض'),
              body: L.t(
                'Bring its movements back gradually? First tell us whether a doctor or physiotherapist checked it: without a check, they wait. ($injuryNames)',
                'نرجّع التمارين تدريجياً؟ أول شي احكيلنا إذا شافها دكتور أو أخصائي علاج طبيعي: بدون فحص بتستنى. ($injuryNames)',
              ),
              action: L.t('Bring them back gradually', 'رجّعها بالتدريج'),
              onTap: () => _confirmHealed(context, ref),
            )
          else if (injuryWorse)
            _CheckCard(
              icon: PhosphorIconsDuotone.firstAid,
              tone: _Tone.warn,
              title: L.t('Your injury got worse — see a doctor',
                  'إصابتك أسوأ — راجع دكتور'),
              body: L.t(
                'You said in your weekly check-in that it is worse ($injuryNames). That needs a doctor or a physiotherapist. Your coach has been told, and your plan keeps working around it.',
                'قلت بمراجعتك الأسبوعية إنها أسوأ ($injuryNames). هاد بدّه دكتور أو أخصائي علاج طبيعي. مدربك وصله تنبيه، وخطتك بتضل ماشية حواليها.',
              ),
              action: L.t('Update my health check', 'حدّث فحصي الصحي'),
              onTap: () => _openProfile(context),
            )
          else
            _CheckCard(
              icon: PhosphorIconsDuotone.bandaids,
              tone: _Tone.blue,
              title: L.t('Training around your injury',
                  'خطتك ماشية حوالين إصابتك'),
              body: L.t(
                '$injuryNames: the movements that load it are out, the muscles around it train lighter (a set fewer, no weight increase, machines first), and those sessions open with a gentle rehab exercise. Your coach has been told.',
                '$injuryNames: التمارين اللي بتضغط عليها طلعت، والعضلات اللي حواليها بتتمرّن أخف (جولة أقل، بلا زيادة وزن، والأجهزة أول)، وهالجلسات بتبلّش بتمرين تأهيل خفيف. ومدربك وصله تنبيه.',
              ),
              action: L.t('It has healed', 'طابت'),
              onTap: () => _confirmHealed(context, ref),
            ),
        if (ownPlan && returning.isNotEmpty && returnUntil != null)
          _CheckCard(
            icon: PhosphorIconsDuotone.arrowCounterClockwise,
            tone: _Tone.blue,
            title: L.t('Coming back gradually', 'رجوع تدريجي'),
            body: returnLine(
              ref.watch(injuryReturnProvider),
              areas: [
                for (final id in returning) injuryLabel(id, ar: L.isAr),
              ].join(L.isAr ? '، ' : ', '),
              until: returnUntil,
              ar: L.isAr,
            ),
            action: L.t('The pain is back', 'رجع الألم'),
            onTap: () => _openProfile(context),
          ),
        // On hold only because an injury has no area yet (answered before
        // the area was asked): the player lifts it — no coach needed.
        if (ownPlan && onHold && (health?.holdsForAreaOnly ?? false))
          _CheckCard(
            icon: PhosphorIconsDuotone.bandaids,
            tone: _Tone.orange,
            title: L.t('Where is your injury?', 'حدّد وين إصابتك'),
            body: L.t(
              'You said you have an injury but not where. Pick the area and your plan carries on without the movements that load it — no need to wait for your coach.',
              'جاوبت إنه عندك إصابة بس ما حددت وين. اختار المكان وخطتك بتكمّل بدون التمارين اللي بتضغط عليه — ما في داعي تستنى المدرب.',
            ),
            action: L.t('Pick the area', 'حدّد المكان'),
            onTap: () => _openProfile(context),
          )
        else if (ownPlan && onHold)
          _CheckCard(
            icon: PhosphorIconsDuotone.firstAidKit,
            tone: _Tone.warn,
            title: L.t('Your plan is a draft — waiting for your coach',
                'خطتك مسودة — بانتظار مدربك'),
            body: L.t(
              'You answered "yes" to: ${_holdWhy(health)}. That needs a person to look first, so your plan stays a draft until your coach reviews it — they have been notified. You can see it; it starts once they approve. If you answered by mistake, change your answer.',
              'جاوبت «نعم» على: ${_holdWhy(health)}. هاد بدّه حدا يراجعه أول، فخطتك بتضل مسودة لحد ما يراجعها مدربك — ووصله تنبيه. بتقدر تشوفها، وبتبلّش أول ما يعتمدها. إذا جاوبت غلط، غيّر جوابك.',
            ),
            action: L.t('Change my answers', 'غيّر جوابي'),
            onTap: () => _openProfile(context),
          ),
        if (cycleBlock != null)
          _CheckCard(
            icon: PhosphorIconsDuotone.flag,
            tone: _Tone.orange,
            title: L.t('Block ${cycleBlock + 1} is ending — review it',
                'الدورة ${cycleBlock + 1} خلصت تقريباً — راجعها'),
            body: L.t(
              'How it went, whether your goal or time changed, which exercises to swap — and the next block is set from it.',
              'كيف مشيت، إذا تغيّر هدفك أو وقتك، وأي تمارين بدك تبدّل — ومنها بتتجهّز الدورة الجاية.',
            ),
            action: L.t('Review the block', 'راجع الدورة'),
            onTap: () => showCycleReviewSheet(context, cycleBlock),
          ),
        if (reviewWeek != null)
          _CheckCard(
            icon: PhosphorIconsDuotone.calendarCheck,
            tone: _Tone.blue,
            title: L.t('How was your week?', 'كيف كان أسبوعك؟'),
            body: L.t(
              'Five quick questions. A hard week makes the next one a bit lighter.',
              'خمس أسئلة سريعة. إذا كان أسبوعك متعب، الأسبوع الجاي بيكون أخف شوي.',
            ),
            action: L.t('Check in', 'راجع أسبوعك'),
            onTap: () => showWeeklyReviewSheet(context, reviewWeek),
          ),
        // «بيانات خطتك · آخر تحديث» lives at the foot of the «خطتك» card
        // now (PlanOverviewCard).
      ],
    );
  }

  static void _openProfile(BuildContext context) {
    openPlanQuestionnaire(context);
  }

  static String _levelName(String level) =>
      switch (WorkoutPlanEngine.normalizeLevel(level)) {
        'intermediate' => L.t('Intermediate', 'متوسط'),
        'advanced' => L.t('Advanced', 'متقدم'),
        _ => L.t('Beginner', 'مبتدئ'),
      };

  static String _kitText(List<String> kit) {
    if (kit.isEmpty) return L.t('bodyweight', 'وزن الجسم');
    return [for (final k in kit) travelKitLabel(k)].join(L.isAr ? '، ' : ', ');
  }

  /// «طابت»: asks once — and whether a specialist assessed it, with their
  /// instructions if any — then records every current injury as healed.
  /// Assessed, the movements come back lighter (an estimate the player can
  /// lower, or the coach's entry of the specialist's start); not assessed,
  /// they stay out and the coach is asked (return_guide.dart).
  static Future<void> _confirmHealed(
      BuildContext context, WidgetRef ref) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    final health = ref.read(healthScreenProvider).asData?.value;
    if (uid == null || health == null) return;
    final note = TextEditingController();
    final assessed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(L.t('Has it healed?', 'طابت إصابتك؟'), style: Hp.heading),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                L.t(
                  'Did a doctor or physiotherapist check it and say you can go back? If they did, the movements come back lighter — a starting estimate you can lower. If not, they stay out for now and your coach is asked to look. No pain alone does not mean it has healed.',
                  'شافها دكتور أو أخصائي علاج طبيعي وسمحلك ترجع؟ إذا إيه، التمارين بترجع أخف — بداية تقديرية بتقدر تنزّلها. إذا لا، بتضل برّا هلق وكوتشك بيتبلّغ يشوف. غياب الألم لحاله مش دليل إنها طابت.',
                ),
                style: Hp.body.copyWith(height: 1.5),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: note,
                maxLines: 3,
                minLines: 1,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: L.t('Their instructions (optional)',
                      'تعليماته (اختياري)'),
                  hintText: L.t('e.g. no overhead pressing for a month',
                      'مثلًا: بلا ضغط فوق الراس لشهر'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(L.t('Not yet', 'لسا'),
                style: const TextStyle(
                    color: Hp.inkSoft, fontWeight: FontWeight.w800)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'unsure'),
            child: Text(L.t('Healed, nobody checked it', 'طابت، بس ما حدا فحصها'),
                style: const TextStyle(
                    color: Hp.ink, fontWeight: FontWeight.w800)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'yes'),
            child: Text(L.t('Healed, a specialist cleared me', 'طابت، ومختص سمحلي'),
                style: const TextStyle(
                    color: Hp.orangeText, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
    final text = note.text;
    note.dispose();
    if (assessed == null) return;
    try {
      await ref
          .read(healthScreenRepositoryProvider)
          .markHealed(uid, health, assessed: assessed, note: text);
      if (!context.mounted) return;
      AppSnackbar.show(
        context,
        assessed == 'yes'
            ? L.t('Great — they are back, lighter for two weeks.',
                'الحمد لله على السلامة — التمارين رجعت، أخف لأسبوعين.')
            : L.t('Saved. Those movements wait for a check — your coach is told.',
                'انحفظت. هالتمارين بتستنى فحص — وكوتشك بيتبلّغ.'),
        type: SnackType.success,
      );
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.training_check_cards');
      if (!context.mounted) return;
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
    }
  }
}
