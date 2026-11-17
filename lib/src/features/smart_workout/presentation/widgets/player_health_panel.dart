import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/nexus_athletic.dart';
import '../../../../core/widgets/app_snackbar.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../coach/providers/coach_monitoring_provider.dart'
    show
        playerComebackProvider,
        playerSplitSetupProvider,
        playerTrainingProfileProvider,
        playerWorkoutHistoryProvider;
import '../../models/injury_catalog.dart';
import '../../providers/cycle_review_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/weekly_review_provider.dart';
import '../../services/return_guide.dart';
import '../../services/workout_plan_engine.dart';
import 'plan_suggestions_panel.dart' show muscleLabel;
import 'training_profile_form.dart';
import 'package:nexus/src/core/widgets/app_icon.dart';

/// For the coach, on a player's training tab: their health-check answers
/// (with the "clear" that lets the automatic plan run after a "yes") and
/// their latest weekly check-in. Shows nothing until the player has
/// answered either.
class PlayerHealthPanel extends ConsumerStatefulWidget {
  const PlayerHealthPanel({super.key, required this.playerId});

  final String playerId;

  @override
  ConsumerState<PlayerHealthPanel> createState() => _PlayerHealthPanelState();
}

class _PlayerHealthPanelState extends ConsumerState<PlayerHealthPanel> {
  bool _clearing = false;

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  /// The specialist's instructions for a return after an injury, entered by
  /// the coach (return_guide.dart): ready or not yet, the start and the
  /// ceiling in % of the last weight, the movements ruled out, their words.
  /// The plan and the session never go past what is entered here.
  Future<void> _editReturnGuide(HealthScreen hs) async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    final g = hs.returnGuide;
    var ready = g?.ready ?? true;
    int? start = g?.startPct;
    int? max = g?.maxPct;
    final avoid = {...?g?.avoidMovements};
    final note = TextEditingController(text: g?.note ?? hs.healedNote);
    final saved = await showModalBottomSheet<ReturnGuide>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          Widget pcts(int? value, List<int?> options, void Function(int?) on) =>
              Wrap(
                spacing: 6,
                children: [
                  for (final o in options)
                    ChoiceChip(
                      label: Text(o == null ? L.t('None', 'بلا') : '$o%'),
                      selected: value == o,
                      onSelected: (_) => set(() => on(o)),
                    ),
                ],
              );
          return Padding(
            padding: EdgeInsets.fromLTRB(
                5.w, 2.h, 5.w, MediaQuery.viewInsetsOf(ctx).bottom + 2.h),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(L.t('Specialist\'s instructions', 'تعليمات المختص'),
                      style: Ax.title),
                  SizedBox(height: 0.6.h),
                  Text(
                    L.t(
                      'What the doctor or physiotherapist said. The app never suggests more than this; with «not yet» the movements stay out.',
                      'اللي قاله الدكتور أو أخصائي العلاج الطبيعي. التطبيق ما بيقترح أكثر من هيك؛ ومع «لسا» التمارين بتضل برّا.',
                    ),
                    style: Ax.caption.copyWith(height: 1.5),
                  ),
                  SizedBox(height: 1.2.h),
                  Wrap(spacing: 6, children: [
                    ChoiceChip(
                      label: Text(L.t('Cleared to return', 'مسموح يرجع')),
                      selected: ready,
                      onSelected: (_) => set(() => ready = true),
                    ),
                    ChoiceChip(
                      label: Text(L.t('Not yet', 'لسا')),
                      selected: !ready,
                      onSelected: (_) => set(() => ready = false),
                    ),
                  ]),
                  if (ready) ...[
                    SizedBox(height: 1.2.h),
                    Text(L.t('Start at (of the last weight)',
                        'يبلّش بـ (من آخر وزن)')),
                    pcts(start, const [null, 40, 50, 60, 70, 80, 90, 100],
                        (v) => start = v),
                    Text(
                      L.t('None = the 70 % estimate', 'بلا = التقدير 70%'),
                      style: Ax.caption,
                    ),
                    SizedBox(height: 1.h),
                    Text(L.t('Never above', 'ما يتعدّى')),
                    pcts(max, const [null, 50, 60, 70, 80, 90, 100],
                        (v) => max = v),
                    SizedBox(height: 1.h),
                    Text(L.t('Movements to avoid for now', 'حركات يتجنبها هلق')),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final m in kPainMovements)
                          FilterChip(
                            label: Text(L.isAr ? m.ar : m.en),
                            selected: avoid.contains(m.id),
                            onSelected: (on) => set(() =>
                                on ? avoid.add(m.id) : avoid.remove(m.id)),
                          ),
                      ],
                    ),
                  ],
                  SizedBox(height: 1.h),
                  TextField(
                    controller: note,
                    maxLines: 3,
                    minLines: 1,
                    maxLength: 300,
                    decoration: InputDecoration(
                      labelText: L.t('Their words', 'كلامه'),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(
                        ctx,
                        ReturnGuide(
                          ready: ready,
                          startPct: ready ? start : null,
                          maxPct: ready ? max : null,
                          avoidMovements: ready ? avoid.toList() : const [],
                          note: note.text.trim(),
                        ),
                      ),
                      child: Text(L.t('Save', 'حفظ')),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    note.dispose();
    if (saved == null || !mounted) return;
    final name = [me.firstName, me.lastName]
        .where((x) => x != null && x.trim().isNotEmpty)
        .map((x) => x!.trim())
        .join(' ');
    try {
      await ref
          .read(healthScreenRepositoryProvider)
          .setReturnGuide(widget.playerId, saved, byName: name);
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.player_health_panel.returnGuide');
      if (mounted) {
        AppSnackbar.show(
          context,
          L.t('Couldn\'t save — try again.', 'ما انحفظ، جرّب كمان مرة.'),
          type: SnackType.error,
        );
      }
    }
  }

  Future<void> _clear() async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('Clear the automatic plan?', 'اعتماد الخطة التلقائية؟')),
        content: Text(L.t(
          'You have looked at the answers and the player can train on the automatic plan. You can still build their plan by hand instead.',
          'شفت الأجوبة واللاعب بيقدر يتمرن على الخطة التلقائية. وبتقدر بدل هيك تبنيله خطته بإيدك.',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(L.t('Cancel', 'إلغاء')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(L.t('Clear', 'اعتماد')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _clearing = true);
    final name = [me.firstName, me.lastName]
        .where((x) => x != null && x.trim().isNotEmpty)
        .map((x) => x!.trim())
        .join(' ');
    try {
      await ref.read(healthScreenRepositoryProvider).clear(
            widget.playerId,
            byUid: me.uid,
            byName: name,
          );
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.player_health_panel');
      if (mounted) {
        AppSnackbar.show(
          context,
          L.t('Couldn\'t save — try again.', 'ما انحفظ، جرّب كمان مرة.'),
          type: SnackType.error,
        );
      }
    }
    if (mounted) setState(() => _clearing = false);
  }

  @override
  Widget build(BuildContext context) {
    final hs = ref.watch(playerHealthScreenProvider(widget.playerId)).asData?.value;
    final review =
        ref.watch(playerLatestWeeklyReviewProvider(widget.playerId)).asData?.value;
    final health = (hs != null && hs.answered) ? hs : null;
    final signals = ref
            .watch(playerTrainingSignalsProvider(widget.playerId))
            .asData
            ?.value ??
        const <String, MuscleSignal>{};
    final cycle =
        ref.watch(playerLatestCycleReviewProvider(widget.playerId)).asData?.value;
    final now = DateTime.now();
    final setup = ref.watch(playerSplitSetupProvider(widget.playerId)).value;
    final comeback = ref.watch(playerComebackProvider(widget.playerId));
    String day(DateTime d) => '${d.day}/${d.month}';
    // What is going on with them over the months (training_conditions.dart).
    final situation = [
      if (comeback != null)
        comeback.fromSick
            ? L.t('Lighter week after being sick (85 %) until ${day(comeback.until)}',
                'أسبوع أخف بعد المرض (85%) لحد ${day(comeback.until)}')
            : comeback.pending
                ? L.t('Away ${comeback.gapDays} days — the plan starts him back at ${comeback.percent} %',
                    'غايب ${comeback.gapDays} يوم — الخطة بترجّعه بـ${comeback.percent}%')
                : L.t('Coming back after ${comeback.gapDays} days off: ${comeback.percent} % until ${day(comeback.until)}',
                    'راجع بعد ${comeback.gapDays} يوم غياب: ${comeback.percent}% لحد ${day(comeback.until)}'),
      if (setup != null && setup.sickOn(now))
        L.t('Sick until ${day(setup.sickUntil!)} — no sessions',
            'مريض لحد ${day(setup.sickUntil!)} — بلا حصص'),
      if (setup != null && setup.travelOn(now))
        L.t('Travelling until ${day(setup.travelUntil!)} — home-style plan',
            'مسافر لحد ${day(setup.travelUntil!)} — خطة بالمتوفّر'),
      if (setup != null && setup.ramadanOn(now))
        L.t('Ramadan mode until ${day(setup.ramadanUntil!)} — shorter, lighter',
            'وضع رمضان لحد ${day(setup.ramadanUntil!)} — أقصر وأخف'),
      if (setup != null && setup.levelBefore.isNotEmpty)
        L.t('Training a level lower for now (was ${setup.levelBefore})',
            'متمرّن بمستوى أقل مؤقتاً (كان ${setup.levelBefore == 'advanced' ? 'متقدم' : 'متوسط'})'),
    ];
    if (health == null &&
        review == null &&
        signals.isEmpty &&
        cycle == null &&
        situation.isEmpty) {
      return const SizedBox.shrink();
    }

    return Container(
      margin: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 0),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(
          color: (hs?.needsReview ?? false) || (hs?.needsLook ?? false)
              ? Ax.warn
              : Ax.line,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (situation.isNotEmpty) ...[
            Row(
              children: [
                AppIcon(AppIcons.calendar, size: (17.sp) * 1.3),
                SizedBox(width: 2.4.w),
                Expanded(
                  child: Text(
                    L.t('Right now', 'وضعه هلّق'),
                    style: TextStyle(
                      fontSize: 14.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Ax.ink,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 0.8.h),
            for (final line in situation)
              Padding(
                padding: EdgeInsets.only(bottom: 0.5.h),
                child: Text('• $line',
                    style: Ax.caption.copyWith(height: 1.45, color: Ax.inkSoft)),
              ),
            if (health != null || review != null) ...[
              SizedBox(height: 1.2.h),
              const Divider(color: Ax.line, height: 1),
              SizedBox(height: 1.2.h),
            ],
          ],
          if (health != null) ..._health(health),
          if (hs != null && !hs.holds) ..._injuryMode(hs, review),
          if (health != null && review != null) ...[
            SizedBox(height: 1.6.h),
            const Divider(color: Ax.line, height: 1),
            SizedBox(height: 1.6.h),
          ],
          if (review != null) ..._review(review),
          if (signals.isNotEmpty) ...[
            SizedBox(height: 1.6.h),
            ..._signals(signals),
          ],
          if (cycle != null) ...[
            SizedBox(height: 1.6.h),
            Text(
              L.t('Block ${cycle.block + 1} review', 'مراجعة الدورة ${cycle.block + 1}'),
              style: TextStyle(
                fontSize: 14.5.sp,
                fontWeight: FontWeight.w900,
                color: Ax.ink,
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              [
                switch (cycle.goalProgress) {
                  'yes' => L.t('Closer to the goal', 'قرّب من هدفه'),
                  'some' => L.t('A little closer', 'قرّب شوي'),
                  _ => L.t('Not closer', 'ما قرّب'),
                },
                switch (cycle.volumeStep) {
                  1 => L.t('next block: a bit more volume', 'الدورة الجاية: حجم أكثر شوي'),
                  -1 => L.t('next block: a bit lighter', 'الدورة الجاية: أخف شوي'),
                  _ => L.t('next block: same volume', 'الدورة الجاية: نفس الحجم'),
                },
              ].join(' · '),
              style: Ax.caption.copyWith(height: 1.45),
            ),
          ],
        ],
      ),
    );
  }

  String _areasText(List<String> ids) => [
        for (final id in ids) injuryLabel(id, ar: _isAr),
      ].join(_isAr ? '، ' : ', ');

  /// What the automatic plan does about each current injury, the rehab
  /// exercise it opens their sessions with, how the weekly check-ins say it
  /// is going, and what is coming back after one healed.
  List<Widget> _injuryMode(HealthScreen hs, WeeklyReview? review) {
    final sep = _isAr ? '، ' : ', ';
    final injuries = [
      for (final id in hs.knownInjuryAreas) ?injuryById(id),
    ];
    final returning = hs.returningInjuries();
    if (injuries.isEmpty && returning.isEmpty) return const [];
    final catalog =
        ref.watch(firebaseExerciseCatalogProvider).value ?? const {};
    final profile = ref.watch(playerTrainingProfileProvider(widget.playerId));
    final rehab = catalog.isEmpty
        ? null
        : WorkoutPlanEngine.rehabPick(catalog, profile);
    final caution = {for (final t in injuries) ...t.cautionMuscles};
    final since = hs.at;
    final reviewAt = review?.createdAt;
    final status = review != null &&
            review.injuryStatus.isNotEmpty &&
            !(since != null && reviewAt != null && reviewAt.isBefore(since))
        ? review.injuryStatus
        : '';
    final until = hs.healedAt?.add(const Duration(days: kInjuryReturnDays));

    Widget line(String label, String text, {Color? color}) => Padding(
          padding: EdgeInsets.only(bottom: 0.6.h),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                text: '$label: ',
                style: TextStyle(
                    fontWeight: FontWeight.w900, color: color ?? Ax.ink),
              ),
              TextSpan(text: text),
            ]),
            style: Ax.caption.copyWith(height: 1.5),
          ),
        );

    return [
      SizedBox(height: 1.h),
      for (final t in injuries) ...[
        Row(
          children: [
            const AppGlyph(PhosphorIconsDuotone.bandaids,
                size: 18, color: Ax.danger),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _isAr ? t.ar : t.en,
                style: Ax.body.copyWith(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
        SizedBox(height: 0.5.h),
        line(L.t('Out of the plan', 'طلع من الخطة'),
            injuryAvoidedText(t, ar: _isAr),
            color: Ax.danger),
        line(L.t('Advice', 'نصيحة'), _isAr ? t.tipAr : t.tipEn),
        SizedBox(height: 0.6.h),
      ],
      if (caution.isNotEmpty)
        line(
          L.t('Lighter', 'أخف'),
          L.t(
            '${[for (final m in caution) muscleLabel(m)].join(sep)} — a set fewer, one more rep in reserve, no weight increase, machines and cables first.',
            '${[for (final m in caution) muscleLabel(m)].join(sep)} — جولة أقل، عدّة زيادة بالخزان، بلا زيادة وزن، والأجهزة والكيبل أول.',
          ),
          color: Ax.blueText,
        ),
      if (injuries.isNotEmpty)
        line(
          L.t('Rehab first', 'تأهيل أول الجلسة'),
          rehab == null
              ? L.t('none in the library he can do where he trains',
                  'ما في تمرين بالمكتبة بيقدر يعمله بمكان تمرينه')
              : '${rehab.$1.name.replaceAll(' Video Exercise Guide', '')} · 2×12-15',
          color: Ax.goodText,
        ),
      if (injuries.isNotEmpty)
        line(
          L.t('Weekly check-in', 'المراجعة الأسبوعية'),
          switch (status) {
            'better' => L.t('better', 'أحسن'),
            'same' => L.t('the same', 'نفس الشي'),
            'worse' => L.t('WORSE — told to see a doctor; talk to him',
                'أسوأ — نصحه التطبيق يراجع دكتور؛ احكي معه'),
            _ => L.t('not answered yet', 'لسا ما جاوب'),
          },
          color: status == 'worse' ? Ax.danger : Ax.ink,
        ),
      if (returning.isNotEmpty && until != null)
        line(
          L.t('Coming back', 'رجوع تدريجي'),
          returnLine(
            injuryReturnFor(
              hs,
              ref.watch(playerWorkoutHistoryProvider(widget.playerId)).value ??
                  const [],
            ),
            areas: _areasText(returning),
            until: until,
            ar: L.isAr,
            forCoach: true,
          ),
          color: Ax.ink,
        ),
      if (returning.isNotEmpty)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: () => _editReturnGuide(hs),
            child: Text(L.t('Specialist\'s instructions', 'تعليمات المختص')),
          ),
        ),
    ];
  }

  List<Widget> _health(HealthScreen hs) {
    final yes = [
      for (final id in HealthScreen.questions)
        if (hs.answers[id] ?? false) id,
    ];
    return [
      Row(
        children: [
          AppGlyph(
            PhosphorIconsDuotone.firstAidKit,
            size: 17.sp,
            color: hs.flagged ? Ax.warn : Ax.goodText,
          ),
          SizedBox(width: 2.4.w),
          Expanded(
            child: Text(
              L.t('Health check', 'الفحص الصحي'),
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
      if (!hs.flagged)
        Text(
          L.t('No to every question.', 'جاوب «لا» على كل الأسئلة.'),
          style: Ax.caption,
        )
      else ...[
        for (final id in yes)
          Padding(
            padding: EdgeInsets.only(bottom: 0.8.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('• ', style: Ax.body.copyWith(color: Ax.warn)),
                Expanded(
                  child: Text(
                    id == 'injury' && hs.injuryAreas.isNotEmpty
                        ? '${healthQuestionText(id)}\n→ ${_areasText(hs.injuryAreas)}'
                        : healthQuestionText(id),
                    style: Ax.body.copyWith(height: 1.45),
                  ),
                ),
              ],
            ),
          ),
        SizedBox(height: 0.6.h),
        if (hs.needsReview) ...[
          Text(
            L.t(
              'Their automatic plan is on hold until you clear it. Talk to them first; if needed, build their plan by hand.',
              'خطته التلقائية موقّفة لحد ما تعتمدها. احكي معه أول، وإذا لزم ابنيله خطته بإيدك.',
            ),
            style: Ax.caption.copyWith(height: 1.5),
          ),
          SizedBox(height: 1.2.h),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _clearing ? null : _clear,
              style: ElevatedButton.styleFrom(
                backgroundColor: Ax.orange,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 1.5.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                L.t('Reviewed — clear the automatic plan',
                    'راجعت — اعتمد الخطة التلقائية'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange,
                ),
              ),
            ),
          ),
        ] else if (hs.needsLook) ...[
          // «إصابة ثانية» + the movement that hurts: the plan already runs
          // without those movements; the coach's look is asked in parallel.
          Text(
            [
              if (hs.answers['meds'] ?? false)
                L.t(
                  'They take regular medication (heart, blood pressure or diabetes). Their plan is running; ask about it and adjust if needed.',
                  'بياخد دوا دائم (قلب أو ضغط أو سكري). خطته شغّالة؛ اسأله عنه وعدّل إذا لزم.',
                ),
              if (hs.painMovementsNow.isNotEmpty)
                L.t(
                  'An injury the app doesn\'t know. Their plan is running without: ${[for (final m in hs.painMovementsNow) if (painMovementById(m) case final pm?) pm.en].join(', ')}. Talk to them and check it fits; if it needs more, adjust their plan.',
                  'إصابة التطبيق ما بيعرفها. خطته شغّالة بدون: ${[for (final m in hs.painMovementsNow) if (painMovementById(m) case final pm?) pm.ar].join('، ')}. احكي معه وتأكد إنها مناسبة؛ وإذا بدها أكثر عدّل خطته.',
                ),
            ].join('\n\n'),
            style: Ax.caption.copyWith(height: 1.5),
          ),
          SizedBox(height: 1.2.h),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _clearing ? null : _clear,
              style: ElevatedButton.styleFrom(
                backgroundColor: Ax.orange,
                elevation: 0,
                padding: EdgeInsets.symmetric(vertical: 1.5.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                L.t('Reviewed — looks right', 'راجعت — تمام'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: Ax.onOrange,
                ),
              ),
            ),
          ),
        ] else if (!hs.holds && hs.knownInjuryAreas.isNotEmpty)
          // An injury the app knows: nothing to clear — the automatic plan
          // trains around it (below); the coach adjusts their own plan.
          Text(
            L.t(
              'The automatic plan trains around it until they say it has healed. If they are on your plan, adjust it the same way.',
              'الخطة التلقائية ماشية حواليها لحد ما يحكي إنها طابت. وإذا على خطتك، عدّلها بنفس الطريقة.',
            ),
            style: Ax.caption.copyWith(height: 1.5, color: Ax.blueText),
          )
        else
          Text(
            hs.clearedBy.isEmpty
                ? L.t('Cleared.', 'معتمد.')
                : L.t('Cleared by ${hs.clearedBy}.', 'اعتمده ${hs.clearedBy}.'),
            style: Ax.caption.copyWith(
              color: Ax.goodText,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    ];
  }

  /// Muscles by status, the ones that need the coach first.
  List<Widget> _signals(Map<String, MuscleSignal> signals) {
    List<String> of(String status) => [
          for (final e in signals.entries)
            if (e.value.status == status) muscleLabel(e.key),
        ];
    final rows = [
      (
        of('strain'),
        L.t('Down and tired — a lighter week suggested',
            'أداء نازل مع تعب — مقترح أسبوع أخف'),
        Ax.danger,
      ),
      (
        of('plateau'),
        L.t('Flat for two reviews — more volume or a swap suggested',
            'ثابت بمراجعتين — مقترح حجم أكثر أو تبديل'),
        Ax.warn,
      ),
      (
        of('watch'),
        L.t('One hard week — watching, no change',
            'أسبوع صعب واحد — تحت المراقبة بدون تغيير'),
        Ax.blueText,
      ),
      (of('progress'), L.t('Going up', 'بتتحسّن'), Ax.goodText),
    ];
    return [
      Text(
        L.t('Muscles this week', 'العضلات هالأسبوع'),
        style: TextStyle(
          fontSize: 14.5.sp,
          fontWeight: FontWeight.w900,
          color: Ax.ink,
        ),
      ),
      SizedBox(height: 0.8.h),
      for (final (names, label, color) in rows)
        if (names.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: 0.6.h),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${names.join(_isAr ? '، ' : ', ')}: ',
                    style: TextStyle(fontWeight: FontWeight.w900, color: color),
                  ),
                  TextSpan(text: label),
                ],
              ),
              style: Ax.caption.copyWith(height: 1.45),
            ),
          ),
    ];
  }

  List<Widget> _review(WeeklyReview r) {
    String sleep() => switch (r.sleepBucket) {
          0 => L.t('under 6 h', 'أقل من 6 ساعات'),
          1 => L.t('6–7 h', '6–7 ساعات'),
          2 => L.t('7–8 h', '7–8 ساعات'),
          3 => L.t('8 h+', 'أكثر من 8'),
          _ => '—',
        };
    String trend() => switch (r.trend) {
          'up' => L.t('lifts up', 'الأوزان طالعة'),
          'down' => L.t('lifts down', 'الأوزان نازلة'),
          'flat' => L.t('lifts held', 'الأوزان ثابتة'),
          _ => L.t('no comparison yet', 'ما في مقارنة لسا'),
        };
    const areas = {
      'chest': ('Chest', 'الصدر'),
      'back': ('Back', 'الظهر'),
      'shoulders': ('Shoulders', 'الأكتاف'),
      'legs': ('Legs', 'الأرجل'),
      'arms': ('Arms', 'الذراعين'),
    };
    final sore = [
      for (final e in r.soreness.entries)
        if (e.value >= 2 && areas[e.key] != null)
          _isAr ? areas[e.key]!.$2 : areas[e.key]!.$1,
    ];
    final pain = painRegionById(r.painRegion);
    final done = r.sessionsPlanned > 0
        ? L.t('${r.sessionsDone}/${r.sessionsPlanned} sessions',
            '${r.sessionsDone}/${r.sessionsPlanned} حصص')
        : L.t('${r.sessionsDone} sessions', '${r.sessionsDone} حصص');

    return [
      Row(
        children: [
          AppGlyph(
            PhosphorIconsDuotone.calendarCheck,
            size: 17.sp,
            color: r.fatigue ? Ax.warn : Ax.blueText,
          ),
          SizedBox(width: 2.4.w),
          Expanded(
            child: Text(
              L.t('Last weekly check-in · ${r.weekKey}',
                  'آخر مراجعة أسبوعية · ${r.weekKey}'),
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
      Text(
        '$done · ${trend()} · ${L.t('sleep', 'نوم')} ${sleep()} · '
        '${L.t('energy', 'طاقة')} ${r.energy}/5',
        style: Ax.body.copyWith(height: 1.5),
      ),
      if (sore.isNotEmpty) ...[
        SizedBox(height: 0.6.h),
        Text(
          L.t('Very sore: ${sore.join(', ')}', 'تعب كثير: ${sore.join('، ')}'),
          style: Ax.caption,
        ),
      ],
      if (pain != null) ...[
        SizedBox(height: 0.6.h),
        Text(
          L.t('New pain: ${pain.en} — rested for two weeks',
              'ألم جديد: ${pain.ar} — مرتاحة أسبوعين'),
          style: Ax.caption.copyWith(
            color: Ax.danger,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
      if (r.injuryStatus.isNotEmpty) ...[
        SizedBox(height: 0.6.h),
        Text(
          L.t(
            'Injury: ${switch (r.injuryStatus) { 'better' => 'better', 'worse' => 'worse', _ => 'the same' }}',
            'الإصابة: ${switch (r.injuryStatus) { 'better' => 'أحسن', 'worse' => 'أسوأ', _ => 'نفس الشي' }}',
          ),
          style: Ax.caption.copyWith(
            color: r.injuryStatus == 'worse' ? Ax.danger : Ax.inkSoft,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
      if (r.fatigue) ...[
        SizedBox(height: 0.6.h),
        Text(
          L.t(
            'A hard week: the automatic plan goes a notch lighter and holds "do more" suggestions for 8 days.',
            'أسبوع متعب: الخطة التلقائية بتخف درجة وبتوقف اقتراحات الزيادة 8 أيام.',
          ),
          style: Ax.caption.copyWith(color: Ax.warn, height: 1.45),
        ),
      ],
    ];
  }
}
