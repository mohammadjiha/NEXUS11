import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/presentation/widgets/body_data_sheet.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../models/injury_catalog.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/cycle_review_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/weekly_review_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/training_conditions.dart';
import '../../services/workout_plan_engine.dart';
import 'cycle_review_sheet.dart';
import 'plan_suggestions_panel.dart' show muscleReliefProvider;
import 'quick_check_sheets.dart';
import 'temporary_modes_sheet.dart' show travelKitLabel;
import 'training_profile_form.dart';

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
                'Bring its movements back gradually? They return at 70 % of your last weight for two weeks, then carry on as usual. ($injuryNames)',
                'نرجّع التمارين تدريجياً؟ بترجع بـ70% من آخر وزن لأسبوعين، وبعدها بتكمّل عادي. ($injuryNames)',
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
            body: L.t(
              'The movements kept out for ${[for (final id in returning) injuryLabel(id, ar: false)].join(', ')} are back at 70 % of your last weight until ${returnUntil.day}/${returnUntil.month}. If the pain comes back, update your health check.',
              'التمارين اللي كانت طالعة بسبب ${[for (final id in returning) injuryLabel(id, ar: true)].join('، ')} رجعت بـ70% من آخر وزن لحد ${returnUntil.day}/${returnUntil.month}. إذا رجع الألم، حدّث فحصك الصحي.',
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

  /// «طابت»: asks once, then records every current injury as healed — its
  /// movements come back at 70 % for two weeks.
  static Future<void> _confirmHealed(
      BuildContext context, WidgetRef ref) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    final health = ref.read(healthScreenProvider).asData?.value;
    if (uid == null || health == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(L.t('Has it healed?', 'طابت إصابتك؟'), style: Hp.heading),
        content: Text(
          L.t(
            'The movements come back at 70 % of your last weight for two weeks, then your plan carries on as usual. If the pain comes back, stop and update your health check.',
            'التمارين بترجع بـ70% من آخر وزن لأسبوعين، وبعدها خطتك بتكمّل عادي. إذا رجع الألم، وقّف وحدّث فحصك الصحي.',
          ),
          style: Hp.body.copyWith(height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Not yet', 'لسا'),
                style: const TextStyle(
                    color: Hp.inkSoft, fontWeight: FontWeight.w800)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Yes, it has healed', 'إيه، طابت'),
                style: const TextStyle(
                    color: Hp.orangeText, fontWeight: FontWeight.w900)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(healthScreenRepositoryProvider).markHealed(uid, health);
      if (!context.mounted) return;
      AppSnackbar.show(
        context,
        L.t('Great — they are back, lighter for two weeks.',
            'الحمد لله على السلامة — التمارين رجعت، أخف لأسبوعين.'),
        type: SnackType.success,
      );
    } catch (_) {
      if (!context.mounted) return;
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
    }
  }
}

/// The automatic plan is on hold: say so and don't start the session.
/// Returns true when the session may start.
bool autoPlanMayStart(BuildContext context, WidgetRef ref) {
  // The body data the plan is computed from. Unknown (still loading) never
  // blocks; known-missing opens the sheet instead of the session.
  final body = ref.read(bodyMetricsProvider).asData?.value;
  if (body != null && !body.hasRequiredProfileData) {
    BodyDataSheet.show(context);
    return false;
  }
  // Marked sick: rest. "I'm better" on the card ends it.
  final setup = ref.read(splitSetupDataProvider).value;
  if (setup != null && setup.sickOn(DateTime.now())) {
    AppSnackbar.show(
      context,
      L.t(
        'You marked yourself sick — rest today. Feeling better? Tap "I\'m better" on the card.',
        'معلّم حالك مريض — ارتاح اليوم. إذا طبت، اضغط «طبت» عالكارد.',
      ),
      type: SnackType.warning,
      duration: const Duration(seconds: 4),
    );
    return false;
  }
  if (!ref.read(autoPlanOnHoldProvider)) return true;
  final health = ref.read(healthScreenProvider).asData?.value;
  // Only the injury's area is missing: ask for it right here instead of
  // sending the player to wait for a coach.
  if (health?.holdsForAreaOnly ?? false) {
    AppSnackbar.show(
      context,
      L.t('Pick where your injury is and your plan carries on.',
          'حدّد وين إصابتك وخطتك بتكمّل.'),
      type: SnackType.warning,
    );
    openPlanQuestionnaire(context);
    return false;
  }
  AppSnackbar.show(
    context,
    L.t(
      'Your plan is a draft until your coach reviews it: you answered "yes" to ${_holdWhy(health)}.',
      'خطتك مسودة لحد ما يراجعها مدربك: جاوبت «نعم» على ${_holdWhy(health)}.',
    ),
    type: SnackType.warning,
    duration: const Duration(seconds: 4),
  );
  return false;
}

/// What holds the plan, in a few words: the medical "yes" answers, or an
/// injury somewhere the app can't place.
String _holdWhy(HealthScreen? h) {
  if (h == null) return L.t('the health check', 'الفحص الصحي');
  final parts = [
    // Only what makes it a draft: regular medication doesn't.
    for (final q in h.medicalYes)
      if (HealthScreen.draftQuestions.contains(q))
      switch (q) {
        'heart' => L.t('heart or blood pressure', 'القلب أو الضغط'),
        'symptoms' => L.t('chest pain or dizziness', 'ألم بالصدر أو دوخة'),
        'meds' => L.t('regular medication', 'دوا دائم'),
        _ => L.t('another condition', 'حالة صحية ثانية'),
      },
    if (h.injury && h.injuryAreas.contains(kInjuryOtherArea))
      L.t('an injury not on the list', 'إصابة مش موجودة بالقائمة'),
  ];
  return parts.isEmpty
      ? L.t('the health check', 'الفحص الصحي')
      : parts.join(L.isAr ? '، ' : ', ');
}

enum _Tone { orange, blue, warn }

/// «راجع بعد انقطاع»: the two questions, then what follows — the way back
/// (comebackOf: lighter from a week's break, a notch lighter again when
/// tired), a sore area rested two weeks, and the coach told when something
/// hurts or the break was an injury.
Future<void> _answerComeback(
  BuildContext context,
  WidgetRef ref,
  DateTime lastDay,
  int days,
) async {
  final a = await askComeback(context, days: days);
  if (a == null || !context.mounted) return;
  final me = ref.read(currentUserModelProvider).asData?.value;
  final uid = me?.uid ?? ref.read(authStateProvider).asData?.value?.uid;
  ref.read(splitSetupDataProvider.notifier).answerComeback(
        from: lastDay,
        reason: a.reason,
        tired: a.tired,
        pain: a.pain,
        region: a.region,
      );
  if (a.pain && a.region.isNotEmpty && uid != null) {
    unawaited(ref
        .read(exercisePrefsRepositoryProvider)
        .avoidRegion(uid, a.region)
        .catchError((Object _) {}));
  }
  if (a.coachReview) {
    final where =
        a.region.isEmpty ? '' : ' بـ${painRegionLabelAr(a.region)}';
    unawaited(tellCoach(
      me,
      title: L.t('👋 Back after a break', '👋 رجع بعد انقطاع'),
      body: a.pain
          ? 'رجع بعد $days يوم${a.reason == 'injury' ? ' (إصابة)' : ''} ولسا عنده وجع$where. رجعته بتبلّش أخف${a.region.isEmpty ? '' : ' وهالمنطقة مرتاحة أسبوعين'} — راجع خطته.'
          : 'رجع بعد $days يوم انقطاع بسبب إصابة. رجعته بتبلّش أخف — راجع خطته.',
    ));
  }
  if (!context.mounted) return;
  AppSnackbar.success(
    context,
    a.coachReview
        ? L.t('Your way back starts lighter, and your coach will look at it.',
            'رجعتك بتبلّش أخف، ومدربك وصله خبر يراجعها.')
        : L.t('Welcome back — the first two weeks are lighter.',
            'أهلاً برجعتك — أول أسبوعين أخف.'),
  );
  // A break for an injury: the health check is where its movements are
  // kept out of the plan.
  if (a.reason == 'injury') {
    await openPlanQuestionnaire(context, mode: QuestionnaireMode.review);
  }
}

class _CheckCard extends StatelessWidget {
  const _CheckCard({
    required this.icon,
    required this.tone,
    required this.title,
    required this.body,
    this.action,
    this.onTap,
    this.secondary,
    this.onSecondary,
  });

  final DuoIcon icon;
  final _Tone tone;
  final String title;
  final String body;

  /// The main button; none for a card that only informs.
  final String? action;
  final VoidCallback? onTap;

  /// A quieter second choice under it ("no, keep my level").
  final String? secondary;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      _Tone.orange => (Hp.orangeText, Hp.orangeBg),
      _Tone.blue => (Hp.blueText, Hp.blueBg),
      _Tone.warn => (Hp.warn, Hp.warnBg),
    };
    // Tinted by its tone, so a note reads as a note and not as one more
    // white card in the stack; the buttons are pills under the text.
    return Container(
      margin: EdgeInsets.fromLTRB(4.4.w, 0, 4.4.w, 1.4.h),
      padding: EdgeInsets.all(3.8.w),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: fg.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 9.w,
            height: 9.w,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: AppGlyph(icon, size: 15.sp, color: fg),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  body,
                  style: Hp.caption.copyWith(
                    color: Hp.inkSoft,
                    height: 1.5,
                  ),
                ),
                if (action != null || secondary != null) ...[
                  SizedBox(height: 1.2.h),
                  Wrap(
                    spacing: 2.w,
                    runSpacing: 0.8.h,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (action != null)
                        GestureDetector(
                          onTap: onTap,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4.w,
                              vertical: 0.9.h,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: Hp.line),
                            ),
                            child: Text(
                              action!,
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w900,
                                color: fg,
                              ),
                            ),
                          ),
                        ),
                      if (secondary != null)
                        GestureDetector(
                          onTap: onSecondary,
                          behavior: HitTestBehavior.opaque,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 1.w,
                              vertical: 0.9.h,
                            ),
                            child: Text(
                              secondary!,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.inkSoft,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Weekly check-in ─────────────────────────────────────────────────────────

Future<void> showWeeklyReviewSheet(BuildContext context, DateTime saturday) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _WeeklyReviewSheet(saturday: saturday),
  );
}

class _WeeklyReviewSheet extends ConsumerStatefulWidget {
  const _WeeklyReviewSheet({required this.saturday});

  final DateTime saturday;

  @override
  ConsumerState<_WeeklyReviewSheet> createState() => _WeeklyReviewSheetState();
}

class _WeeklyReviewSheetState extends ConsumerState<_WeeklyReviewSheet> {
  static const _areas = ['chest', 'back', 'shoulders', 'legs', 'arms'];

  int _sleep = -1;
  int _energy = 0;
  final Map<String, int> _sore = {};
  String? _pain; // null = not answered, '' = none
  // «كيف إصابتك؟» — asked while the plan trains around an injury.
  bool _injured = false;
  String _injury = ''; // 'better' | 'same' | 'worse', '' = not answered
  bool _saving = false;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  bool get _ready =>
      _sleep >= 0 &&
      _energy > 0 &&
      _pain != null &&
      (!_injured || _injury.isNotEmpty);

  String _areaLabel(String a) => switch (a) {
        'chest' => L.t('Chest', 'الصدر'),
        'back' => L.t('Back', 'الظهر'),
        'shoulders' => L.t('Shoulders', 'الأكتاف'),
        'legs' => L.t('Legs', 'الأرجل'),
        _ => L.t('Arms', 'الذراعين'),
      };

  Future<void> _save(
    ({int done, String trend, Map<String, MuscleWeek> muscles}) log,
    int planned,
  ) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null || !_ready) return;
    setState(() => _saving = true);
    final soreness = {for (final a in _areas) a: _sore[a] ?? 0};
    final messenger = ScaffoldMessenger.maybeOf(context);
    final nav = Navigator.of(context);
    try {
      await ref.read(weeklyReviewRepositoryProvider).save(
            uid,
            saturday: widget.saturday,
            sleepBucket: _sleep,
            energy: _energy,
            soreness: soreness,
            painRegion: _pain ?? '',
            sessionsDone: log.done,
            sessionsPlanned: planned,
            trend: log.trend,
            muscles: log.muscles,
            injuryStatus: _injured ? _injury : '',
          );
      if ((_pain ?? '').isNotEmpty) {
        await ref.read(exercisePrefsRepositoryProvider).avoidRegion(uid, _pain!);
      }
      final tired = WeeklyReview.isFatigued(
        sleepBucket: _sleep,
        energy: _energy,
        soreness: soreness,
      );
      nav.pop();
      // Worse: the plan can't fix that — a doctor or physio should see it,
      // and the coach has been told (functions: onWeeklyReviewWritten).
      if (_injured && _injury == 'worse') {
        messenger?.showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(L.t(
            'Saved. An injury getting worse needs a doctor or a physiotherapist — please see one. Your coach has been told, and your plan keeps working around it.',
            'انحفظت. إصابة عم تسوء بدها دكتور أو أخصائي علاج طبيعي — راجع حدا لو سمحت. مدربك وصله تنبيه، وخطتك بتضل ماشية حواليها.',
          )),
        ));
        return;
      }
      messenger?.showSnackBar(SnackBar(
        content: Text(tired
            ? L.t(
                'Got it — the coming week is a little lighter so you recover.',
                'تمام — الأسبوع الجاي أخف شوي عشان تتعافى.',
              )
            : L.t('Saved. Keep it up!', 'انحفظت. كمّل هيك!')),
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final setup = ref.watch(splitSetupDataProvider).value;
    final prefs =
        ref.watch(planSourceProvider).asData?.value ?? const PlanPrefs();
    final history = ref.watch(workoutHistoryProvider);
    final catalog =
        ref.watch(firebaseExerciseCatalogProvider).value ?? const {};
    final log = weekFromLog(
      history,
      widget.saturday,
      muscleOf: {
        for (final e in catalog.entries)
          for (final ex in e.value) ex.name: e.key,
      },
    );
    final planned = prefs.isCoach ? 0 : (setup?.daysPerWeek ?? 0);
    final injuries =
        ref.watch(healthScreenProvider).asData?.value.knownInjuryAreas ??
            const <String>[];
    _injured = injuries.isNotEmpty;
    final injuryNames = [
      for (final id in injuries) injuryLabel(id, ar: _isAr),
    ].join(_isAr ? '، ' : ', ');

    final trendText = switch (log.trend) {
      'up' => L.t('Your lifts went up', 'أوزانك طلعت'),
      'down' => L.t('Your lifts slipped a little', 'أوزانك نزلت شوي'),
      'flat' => L.t('Your lifts held', 'أوزانك ثابتة'),
      _ => L.t('Not enough sessions to compare yet',
          'لسا ما في جلسات كفاية للمقارنة'),
    };
    final doneText = planned > 0
        ? L.t('${log.done} of $planned sessions', '${log.done} من $planned حصص')
        : L.t('${log.done} sessions', '${log.done} حصص');

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.9,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(5.w, 2.h, 5.w, 4.h),
        children: [
          Text(L.t('Your week', 'أسبوعك'), style: Hp.title),
          SizedBox(height: 0.4.h),
          Text(_rangeLabel(), style: Hp.caption),
          SizedBox(height: 1.6.h),
          Container(
            padding: EdgeInsets.all(3.6.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Row(
              children: [
                AppGlyph(PhosphorIconsDuotone.chartLineUp, size: 17.sp, color: Hp.orangeText),
                SizedBox(width: 2.6.w),
                Expanded(
                  child: Text(
                    '$doneText · $trendText',
                    style: Hp.body.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
          _q(L.t('How much did you sleep on average?',
              'كم نمت بالمعدل هالأسبوع؟')),
          _chips<int>(
            selected: _sleep,
            options: {
              0: L.t('Under 6 h', 'أقل من 6'),
              1: L.t('6–7 h', '6–7'),
              2: L.t('7–8 h', '7–8'),
              3: L.t('8 h+', 'أكثر من 8'),
            },
            onTap: (v) => setState(() => _sleep = v),
          ),
          _q(L.t('Your energy in training?', 'طاقتك بالتمرين؟')),
          _chips<int>(
            selected: _energy,
            options: {
              1: L.t('1 · drained', '1 · مهدود'),
              2: '2',
              3: '3',
              4: '4',
              5: L.t('5 · great', '5 · نار'),
            },
            onTap: (v) => setState(() => _energy = v),
          ),
          _q(L.t('Soreness left over?', 'في تعب أو شد باقي؟')),
          for (final a in _areas)
            Padding(
              padding: EdgeInsets.only(bottom: 1.h),
              child: Row(
                children: [
                  SizedBox(
                    width: 22.w,
                    child: Text(
                      _areaLabel(a),
                      style: Hp.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: _chips<int>(
                      selected: _sore[a] ?? 0,
                      options: {
                        0: L.t('None', 'لا'),
                        1: L.t('Some', 'شوي'),
                        2: L.t('A lot', 'كثير'),
                      },
                      onTap: (v) => setState(() => _sore[a] = v),
                    ),
                  ),
                ],
              ),
            ),
          _q(L.t('Any new pain this week?', 'في ألم جديد هالأسبوع؟')),
          _chips<String>(
            selected: _pain,
            options: {
              '': L.t('No', 'لا'),
              for (final r in kPainRegions) r.id: _isAr ? r.ar : r.en,
            },
            onTap: (v) => setState(() => _pain = v),
          ),
          if ((_pain ?? '').isNotEmpty) ...[
            SizedBox(height: 1.h),
            Text(
              L.t(
                'Exercises that load this area are left out for two weeks. If the pain is sharp or lasts, see a doctor.',
                'التمارين اللي بتضغط على هالمنطقة بتطلع من خطتك أسبوعين. إذا الألم حاد أو مستمر، راجع دكتور.',
              ),
              style: Hp.caption.copyWith(
                color: Hp.warn,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
          if (_injured) ...[
            _q(L.t('How is your injury? ($injuryNames)',
                'كيف إصابتك؟ ($injuryNames)')),
            _chips<String>(
              selected: _injury,
              options: {
                'better': L.t('Better', 'أحسن'),
                'same': L.t('The same', 'نفس الشي'),
                'worse': L.t('Worse', 'أسوأ'),
              },
              onTap: (v) => setState(() => _injury = v),
            ),
            if (_injury == 'worse') ...[
              SizedBox(height: 1.h),
              Text(
                L.t(
                  'Please see a doctor or a physiotherapist. Your coach gets a notification.',
                  'راجع دكتور أو أخصائي علاج طبيعي لو سمحت. ومدربك بيوصله تنبيه.',
                ),
                style: Hp.caption.copyWith(
                  color: Hp.warn,
                  fontWeight: FontWeight.w700,
                  height: 1.45,
                ),
              ),
            ],
          ],
          SizedBox(height: 3.h),
          ElevatedButton(
            onPressed: _ready && !_saving ? () => _save(log, planned) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: Hp.orange,
              disabledBackgroundColor: Hp.line,
              padding: EdgeInsets.symmetric(vertical: 2.h),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: _saving
                ? SizedBox(
                    width: 5.w,
                    height: 5.w,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    L.t('Save', 'احفظ'),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _ready ? Hp.onOrange : Hp.muted,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  String _rangeLabel() {
    final end = widget.saturday.add(const Duration(days: 6));
    String d(DateTime x) => '${x.day}/${x.month}';
    return L.t('Sat ${d(widget.saturday)} – Fri ${d(end)}',
        'السبت ${d(widget.saturday)} – الجمعة ${d(end)}');
  }

  Widget _q(String text) => Padding(
        padding: EdgeInsets.only(top: 2.4.h, bottom: 1.h),
        child: Text(text, style: Hp.heading),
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
              padding:
                  EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 1.h),
              decoration: BoxDecoration(
                color: selected == e.key ? Hp.orange : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                e.value,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w800,
                  color: selected == e.key ? Hp.onOrange : Hp.inkSoft,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
