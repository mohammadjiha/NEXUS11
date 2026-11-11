part of '../training_profile_form.dart';

/// The health-check question [id] in words (HealthScreen.questions).
String healthQuestionText(String id) {
  return switch (id) {
    'heart' => L.t(
        'Has a doctor said you have a heart or blood-pressure condition, or that you should only exercise under supervision?',
        'حكالك دكتور إنه عندك مشكلة بالقلب أو الضغط، أو إنك لازم تتمرن بس تحت إشراف؟',
      ),
    'symptoms' => L.t(
        'Do you get chest pain, dizziness or lose your balance during effort?',
        'بتحس بألم بالصدر أو دوخة أو بتفقد توازنك وقت المجهود؟',
      ),
    'injury' => L.t(
        'Do you have a current injury, or surgery in the last 6 months (joint, back, muscle)?',
        'عندك إصابة حالية أو عملية بآخر 6 شهور (مفصل، ظهر، عضلة)؟',
      ),
    'meds' => L.t(
        'Do you take regular medication for the heart, blood pressure or diabetes?',
        'بتاخد دوا بشكل دائم للقلب أو الضغط أو السكري؟',
      ),
    'other' => L.t(
        'Any other condition your coach should know about (pregnancy, chronic illness)?',
        'في حالة صحية ثانية لازم مدربك يعرفها (حمل، مرض مزمن)؟',
      ),
    _ => id,
  };
}

/// Search the library and tick exercises; returns the ticked names.
class _ExercisePicker extends ConsumerStatefulWidget {
  const _ExercisePicker({required this.title, required this.initial});

  final String title;
  final List<String> initial;

  @override
  ConsumerState<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends ConsumerState<_ExercisePicker> {
  late final Set<String> _picked = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final groups = ref.watch(allExercisesProvider).asData?.value ?? const [];
    final seen = <String>{};
    final all = <ExerciseModel>[
      for (final g in groups)
        for (final e in g.exercises)
          if (seen.add(e.name)) e,
    ];
    final List<ExerciseModel> list;
    if (_query.trim().isEmpty) {
      // Nothing typed: what's already ticked, so it can be unticked.
      list = [for (final e in all) if (_picked.contains(e.name)) e];
    } else {
      final scored = <(int, ExerciseModel)>[
        for (final e in all)
          if (e.searchScore(_query) case final s when s > 0) (s, e),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      list = [for (final r in scored.take(40)) r.$2];
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (ctx, scroll) => Padding(
        padding: EdgeInsets.fromLTRB(4.w, 1.6.h, 4.w, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.title, style: Hp.title)),
                TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_picked.toList()),
                  child: Text(
                    L.t('Done', 'تم'),
                    style: TextStyle(
                      fontSize: 15.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.orangeText,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 1.h),
            TextField(
              autofocus: true,
              onChanged: (v) => debounceSetState(this, () => setState(() => _query = v)),
              decoration: InputDecoration(
                hintText: L.t('Search exercises', 'دوّر على تمرين'),
                prefixIcon: const AppGlyph(PhosphorIconsDuotone.magnifyingGlass),
                filled: true,
                fillColor: Hp.fill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(99),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 1.h),
            Expanded(
              child: ListView.builder(
                controller: scroll,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final e = list[i];
                  final on = _picked.contains(e.name);
                  return CheckboxListTile(
                    value: on,
                    activeColor: Hp.orange,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      e.localizedName(lang),
                      style: Hp.body.copyWith(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      e.localizedTargetMuscleGroup(lang),
                      style: Hp.caption,
                    ),
                    onChanged: (_) => setState(() {
                      if (!_picked.remove(e.name)) _picked.add(e.name);
                    }),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How «ملفي التدريبي» opens.
enum QuestionnaireMode {
  /// Everything, to change any answer.
  edit,

  /// Only what is still unanswered — the rest is kept, nobody starts over.
  missing,

  /// "Is this still right?" — after a month, or a sore area reported.
  review,
}

/// Opens «ملفي التدريبي». Returns true when the player finished it (saved
/// with nothing missing, or confirmed it is still right).
Future<bool> openPlanQuestionnaire(
  BuildContext context, {
  QuestionnaireMode mode = QuestionnaireMode.edit,
}) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => TrainingProfileScreen(mode: mode)),
  );
  return r ?? false;
}

/// «ملفي التدريبي» — the plan questionnaire as a screen of its own: the
/// body basics, the goal, the training profile and the health check. For
/// players who set up before parts of it existed, and to change answers.
///
/// Every answer is saved the moment it is given (as in the setup wizard);
/// the button at the bottom stamps "last updated" — what the plan screen,
/// the profile and the coach show.
class TrainingProfileScreen extends ConsumerStatefulWidget {
  const TrainingProfileScreen({super.key, this.mode = QuestionnaireMode.edit});

  final QuestionnaireMode mode;

  @override
  ConsumerState<TrainingProfileScreen> createState() =>
      _TrainingProfileScreenState();
}

class _TrainingProfileScreenState extends ConsumerState<TrainingProfileScreen> {
  /// What the plan was built from when the screen opened, to say on the way
  /// out what an edit changes (planChangeNotes).
  late final PlanInputs _before;

  @override
  void initState() {
    super.initState();
    // Taken now, at opening — a lazy initialiser would first run on the way
    // out and compare the edit with itself.
    _before = _inputs();
  }

  PlanInputs _inputs() {
    final s = ref.read(splitSetupDataProvider).value ?? SplitSetupData();
    final h = ref.read(healthScreenProvider).asData?.value;
    final goal = canonicalBodyGoal(ref.read(bodyMetricsProvider).asData?.value.goal);
    final injuries = {...?h?.knownInjuryAreas.map((a) => injuryById(a)?.id ?? a)};
    return PlanInputs(
      place: s.trainingPlace,
      kit: s.homeEquipment.toSet(),
      goal: goal,
      goalLabel: bodyGoalLabel(goal),
      years: s.yearsTraining,
      sleepShort: s.sleepsShort,
      freeDays: s.availableDays.toSet(),
      injuries: injuries,
      injuryLabels: {
        for (final i in injuries) i: injuryLabel(i, ar: L.isAr),
      },
      painMovements: {...?h?.painMovementsNow},
      holds: h?.holds ?? false,
    );
  }

  bool _changed = false;
  bool _stamped = false;
  bool _saving = false;

  /// The questionnaire was complete at the last build — read in dispose,
  /// where providers can no longer be.
  bool _complete = false;

  Future<bool> _stamp() async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return false;
    try {
      await markBodyDataConfirmed(uid);
      _stamped = true;
      return true;
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.exercise_picker');
      return false;
    }
  }

  Future<void> _finish() async {
    final q = ref.read(planQuestionnaireProvider);
    if (!q.complete) {
      AppSnackbar.show(
        context,
        L.t('Still missing: ${q.missingText}', 'لسا ناقص: ${q.missingText}'),
        type: SnackType.warning,
      );
      return;
    }
    setState(() => _saving = true);
    final ok = await _stamp();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      AppSnackbar.show(
        context,
        L.t('Couldn\'t save — try again.', 'ما انحفظت، جرّب كمان مرة.'),
        type: SnackType.error,
      );
      return;
    }
    // Say what the edit does to the plan — specifically, not "saved".
    final notes = planChangeNotes(_before, _inputs());
    // A new plan version, with what changed: the sessions logged from now on
    // say which version they were trained on, and the history stays as it is.
    ref.read(splitSetupDataProvider.notifier).recordPlanChange(notes);
    final nav = Navigator.of(context);
    final rootCtx = nav.context;
    nav.pop(true);
    if (notes.isNotEmpty && rootCtx.mounted) {
      await showDialog<void>(
        context: rootCtx,
        builder: (c) => AlertDialog(
          title: Text(L.t('Your plan will update', 'جدولك رح يتحدّث')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final n in notes)
                Padding(
                  padding: EdgeInsets.only(bottom: 0.8.h),
                  child: Text('• $n', style: Hp.body.copyWith(height: 1.5)),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(L.t('OK', 'تمام')),
            ),
          ],
        ),
      );
      return;
    }
    if (!rootCtx.mounted) return;
    AppSnackbar.success(
      rootCtx,
      widget.mode == QuestionnaireMode.review
          ? L.t('Thanks — noted', 'تمام، انسجّلت')
          : L.t('Saved — nothing in your plan changes',
              'انحفظ — ما تغيّر شي بجدولك'),
    );
  }

  @override
  void dispose() {
    // Answers changed and nothing is missing, but the player left with the
    // back arrow: it is still an update.
    if (_changed && !_stamped && _complete) {
      final uid = ref.read(authRepositoryProvider).currentUser?.uid;
      if (uid != null) markBodyDataConfirmed(uid).catchError((Object _) {});
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = ref.watch(planQuestionnaireProvider);
    _complete = q.loaded && q.complete;
    final mode = widget.mode;

    final (String headTitle, String headBody, Color fg, Color bg, DuoIcon icon) =
        switch (mode) {
      QuestionnaireMode.missing => (
          L.t('Only what is missing', 'بس الناقص'),
          L.t('What you already answered is kept — nobody starts over.',
              'اللي جاوبته محفوظ — ما رح نرجّعك من الأول.'),
          Hp.orangeText,
          Hp.orangeBg,
          PhosphorIconsDuotone.listChecks,
        ),
      QuestionnaireMode.review => q.review == QReview.pain
          ? (
              L.t('You reported pain', 'سجّلت ألم'),
              L.t(
                'In: ${q.painArea}. If it is an injury, answer the health check below so your coach looks first. If all is still right, tap the button.',
                'بـ${q.painArea}. إذا إصابة، جاوب الفحص الصحي تحت عشان مدربك يراجع أول. وإذا كله لسا صح، اضغط الزر.',
              ),
              Hp.warn,
              Hp.warnBg,
              PhosphorIconsDuotone.bandaids,
            )
          : (
              L.t('Is it all still right?', 'كله لسا صح؟'),
              L.t(
                '${questionnaireUpdatedText(q.updatedAt)}. Change what is different, or confirm it as it is.',
                '${questionnaireUpdatedText(q.updatedAt)}. غيّر اللي تغيّر، أو أكّده زي ما هو.',
              ),
              Hp.blueText,
              Hp.blueBg,
              PhosphorIconsDuotone.listChecks,
            ),
      QuestionnaireMode.edit => q.complete
          ? (
              questionnaireUpdatedText(q.updatedAt),
              L.t('Your plan is built from these answers.',
                  'خطتك بتنبني من هالأجوبة.'),
              Hp.goodText,
              Hp.goodBg,
              PhosphorIconsDuotone.checkCircle,
            )
          : (
              L.t('Plan data missing', 'بيانات الخطة ناقصة'),
              L.t('Missing: ${q.missingText}', 'ناقص: ${q.missingText}'),
              Hp.orangeText,
              Hp.orangeBg,
              PhosphorIconsDuotone.warningCircle,
            ),
    };

    final button = switch (mode) {
      QuestionnaireMode.review => L.t('Yes, all still right', 'أيوه، كله صح'),
      QuestionnaireMode.missing => L.t('Done', 'تم'),
      QuestionnaireMode.edit => L.t('Save', 'احفظ'),
    };

    return Scaffold(
      backgroundColor: Hp.ground,
      appBar: AppBar(
        backgroundColor: Hp.ground,
        elevation: 0,
        title: Text(L.t('My training profile', 'ملفي التدريبي'),
            style: Hp.title),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.only(top: 1.h, bottom: 4.h),
          children: [
            Container(
              margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.6.h),
              padding: EdgeInsets.all(4.w),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppGlyph(icon, color: fg, size: 18.sp),
                  SizedBox(width: 3.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          headTitle,
                          style: TextStyle(
                            fontSize: 15.sp,
                            fontWeight: FontWeight.w900,
                            color: fg,
                          ),
                        ),
                        SizedBox(height: 0.4.h),
                        Text(
                          headBody,
                          style: Hp.caption.copyWith(
                            color: Hp.inkSoft,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            TrainingProfileForm(
              keepPlanDays: true,
              onlyMissing: mode == QuestionnaireMode.missing,
              onChanged: () => _changed = true,
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.8.w),
              child: ElevatedButton(
                onPressed: _saving ? null : _finish,
                style: ElevatedButton.styleFrom(
                  backgroundColor: q.complete ? Hp.orange : Hp.line,
                  disabledBackgroundColor: Hp.line,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(vertical: 2.h),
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
                        button,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w900,
                          color: q.complete ? Hp.onOrange : Hp.muted,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
