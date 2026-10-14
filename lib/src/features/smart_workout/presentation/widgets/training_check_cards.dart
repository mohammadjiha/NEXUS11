import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../profile/presentation/widgets/body_data_sheet.dart';
import '../../../profile/providers/body_metrics_provider.dart';
import '../../providers/coach_plan_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/weekly_review_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/workout_plan_engine.dart';
import '../../providers/cycle_review_provider.dart';
import '../../providers/plan_questionnaire_provider.dart';
import 'cycle_review_sheet.dart';
import 'plan_questionnaire_widgets.dart';
import 'plan_suggestions_panel.dart' show muscleReliefProvider;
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
    final injuryAreas = [
      for (final id
          in ref.watch(healthScreenProvider).asData?.value.knownInjuryAreas ??
              const <String>[])
        if (painRegionById(id) case final r?) isAr ? r.ar : r.en,
    ];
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (qMissing)
          _CheckCard(
            icon: Icons.assignment_rounded,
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
            icon: Icons.healing_rounded,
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
        // An injury the plan trains around (no hold): say so, and where to
        // say it has healed.
        if (ownPlan && !onHold && injuryAreas.isNotEmpty)
          _CheckCard(
            icon: Icons.healing_rounded,
            tone: _Tone.blue,
            title: L.t('Training around your injury', 'خطتك ماشية حوالين إصابتك'),
            body: L.t(
              'Movements that load ${injuryAreas.join(', ')} are out of your plan, and your coach has been told. When it has healed, update your health check and they come back.',
              'التمارين اللي بتضغط على ${injuryAreas.join('، ')} طلعت من خطتك، ومدربك وصله تنبيه. لما تطيب، حدّث فحصك الصحي وبترجع.',
            ),
            action: L.t('It has healed', 'طابت'),
            onTap: () => _openProfile(context),
          ),
        // On hold only because an injury has no area yet (answered before
        // the area was asked): the player lifts it — no coach needed.
        if (ownPlan && onHold && (health?.holdsForAreaOnly ?? false))
          _CheckCard(
            icon: Icons.healing_rounded,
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
            icon: Icons.health_and_safety_rounded,
            tone: _Tone.warn,
            title: L.t('Your coach looks first', 'مدربك بيراجع أول'),
            body: L.t(
              'You answered "yes" to: ${_holdWhy(health)}. That is a medical question, so your automatic plan waits for your coach — they have been notified. If you answered by mistake, change your answer.',
              'جاوبت «نعم» على: ${_holdWhy(health)}. هاد سؤال طبي، فخطتك التلقائية بتستنى مدربك يراجع — ووصله تنبيه. إذا جاوبت غلط، غيّر جوابك.',
            ),
            action: L.t('Change my answers', 'غيّر جوابي'),
            onTap: () => _openProfile(context),
          ),
        if (cycleBlock != null)
          _CheckCard(
            icon: Icons.flag_circle_rounded,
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
            icon: Icons.event_available_rounded,
            tone: _Tone.blue,
            title: L.t('How was your week?', 'كيف كان أسبوعك؟'),
            body: L.t(
              'Five quick questions. A hard week makes the next one a bit lighter.',
              'خمس أسئلة سريعة. إذا كان أسبوعك متعب، الأسبوع الجاي بيكون أخف شوي.',
            ),
            action: L.t('Check in', 'راجع أسبوعك'),
            onTap: () => showWeeklyReviewSheet(context, reviewWeek),
          ),
        if (q.hasPlan && !qPain) const PlanQuestionnaireUpdatedLine(),
      ],
    );
  }

  static void _openProfile(BuildContext context) {
    openPlanQuestionnaire(context);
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
      'Your automatic plan waits for your coach: you answered "yes" to ${_holdWhy(health)}.',
      'خطتك التلقائية بتستنى مدربك: جاوبت «نعم» على ${_holdWhy(health)}.',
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
    for (final q in h.medicalYes)
      switch (q) {
        'heart' => L.t('heart or blood pressure', 'القلب أو الضغط'),
        'symptoms' => L.t('chest pain or dizziness', 'ألم بالصدر أو دوخة'),
        'meds' => L.t('regular medication', 'دوا دائم'),
        _ => L.t('another condition', 'حالة صحية ثانية'),
      },
    if (h.injury && h.injuryAreas.contains(kInjuryOtherArea))
      L.t('an injury somewhere else', 'إصابة بمكان ثاني'),
  ];
  return parts.isEmpty
      ? L.t('the health check', 'الفحص الصحي')
      : parts.join(L.isAr ? '، ' : ', ');
}

enum _Tone { orange, blue, warn }

class _CheckCard extends StatelessWidget {
  const _CheckCard({
    required this.icon,
    required this.tone,
    required this.title,
    required this.body,
    required this.action,
    required this.onTap,
  });

  final IconData icon;
  final _Tone tone;
  final String title;
  final String body;
  final String action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      _Tone.orange => (Ax.orangeText, Ax.orangeBg),
      _Tone.blue => (Ax.blueText, Ax.blueBg),
      _Tone.warn => (Ax.warn, Ax.warnBg),
    };
    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Ax.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(icon, size: 15.sp, color: fg),
              ),
              SizedBox(width: 2.8.w),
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
          Text(body, style: Ax.caption.copyWith(height: 1.5)),
          SizedBox(height: 1.4.h),
          GestureDetector(
            onTap: onTap,
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.3.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                action,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: fg,
                ),
              ),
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
  bool _saving = false;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  bool get _ready => _sleep >= 0 && _energy > 0 && _pain != null;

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
          Text(L.t('Your week', 'أسبوعك'), style: Ax.title),
          SizedBox(height: 0.4.h),
          Text(_rangeLabel(), style: Ax.caption),
          SizedBox(height: 1.6.h),
          Container(
            padding: EdgeInsets.all(3.6.w),
            decoration: BoxDecoration(
              color: Ax.fill,
              borderRadius: BorderRadius.circular(3.5.w),
            ),
            child: Row(
              children: [
                Icon(Icons.insights_rounded, size: 17.sp, color: Ax.orangeText),
                SizedBox(width: 2.6.w),
                Expanded(
                  child: Text(
                    '$doneText · $trendText',
                    style: Ax.body.copyWith(fontWeight: FontWeight.w800),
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
                      style: Ax.body.copyWith(fontWeight: FontWeight.w700),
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
              style: Ax.caption.copyWith(
                color: Ax.warn,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
          SizedBox(height: 3.h),
          ElevatedButton(
            onPressed: _ready && !_saving ? () => _save(log, planned) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: Ax.orange,
              disabledBackgroundColor: Ax.line,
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
                      color: _ready ? Ax.onOrange : Ax.muted,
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
              padding:
                  EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 1.h),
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
