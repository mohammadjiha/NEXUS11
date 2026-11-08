part of '../training_profile_form.dart';

extension _TrainingProfileFormStateShows on _TrainingProfileFormState {
  bool _shows(QItem i) => !widget.onlyMissing || (_only?.contains(i) ?? false);

  bool get _isAr => Localizations.localeOf(context).languageCode == 'ar';

  SplitSetupData get _setup =>
      ref.read(splitSetupDataProvider).value ?? SplitSetupData();

  /// The goal is the body data's — the same field the profile, the coach
  /// and the admin edit — so a change here shows everywhere.
  Future<void> _setGoal(String v) async {
    _rebuild(() => _goal = v);
    try {
      await ref.read(bodyMetricsProvider.notifier).updateMetrics(goal: v);
    } catch (e, st) {
      reportSilentError(e, st, 'workout.trainingProfile.saveGoal');
    }
    widget.onChanged?.call();
    if (_setup.trainingGoal.isNotEmpty) _save();
  }

  void _save() {
    widget.onChanged?.call();
    final s = _setup;
    ref.read(splitSetupDataProvider.notifier).saveTrainingProfile(
          yearsTraining: _years ?? s.yearsTraining,
          sleepBucket: _sleep ?? s.sleepBucket,
          trainingPlace: _place ?? s.trainingPlace,
          homeEquipment: (_kit ?? s.homeEquipment.toSet()).toList(),
          availableDays: [
            for (final d in _TrainingProfileFormState._week)
              if (_savableDays(s).contains(d)) d,
          ],
          preferredExercises: _liked ?? s.preferredExercises,
          // The goal no longer lives here — it is the one goal on the body
          // data (see _setGoal). Cleared so an old separate pick cannot
          // override what the coach and the player both see.
          trainingGoal: '',
        );
  }

  /// Outside the setup wizard the plan already has its number of days: the
  /// days picked here are the plan's days, exactly that many. A pick still
  /// short of the number is not saved (saving fewer would quietly cut the
  /// plan down to fewer sessions); what was saved before stays.
  Set<String> _savableDays(SplitSetupData s) {
    final picked = _days;
    if (picked == null) return s.availableDays.toSet();
    if (widget.keepPlanDays && picked.length != s.daysPerWeek) {
      return s.availableDays.toSet();
    }
    return picked;
  }

  /// What the day chips show outside the wizard: the plan's own days when
  /// the saved free days are a different number (players who ticked every
  /// day before this), nothing when none were saved yet.
  Set<String> _planDaysShown(SplitSetupData s) {
    if (s.availableDays.isEmpty) return <String>{};
    if (s.availableDays.length == s.daysPerWeek) return s.availableDays.toSet();
    final t = s.trainingDays.toSet();
    return t.length == s.daysPerWeek ? t : <String>{};
  }

  Future<void> _saveHealth(
    Map<String, bool> answers,
    List<String> areas,
    List<String> moves,
  ) async {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    try {
      // What was saved before, so an injury that is gone now is recorded
      // as healed (its movements come back gradually).
      await ref.read(healthScreenRepositoryProvider).saveAnswers(
            uid,
            answers,
            injuryAreas: areas,
            painMovements: moves,
            previous: ref.read(healthScreenProvider).asData?.value,
          );
      widget.onChanged?.call();
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.shows');
      // The next answer tries again; nothing else depends on this write.
    }
  }

  /// Height, weight, gender and age — filled in from the profile, so a
  /// player who gave them at sign-up (or whose coach entered them) is not
  /// asked again; «كمّل» only for what is not there. Edited in the same
  /// sheet the profile uses (both documents, the weight history).
  Widget _bodySection(SplitSetupData setup) {
    final m = ref.watch(bodyMetricsProvider).asData?.value ?? const BodyMetrics();
    final birth = DateTime.tryParse(m.dateOfBirth);
    int? age;
    if (birth != null) {
      final now = DateTime.now();
      age = now.year - birth.year;
      if (now.month < birth.month ||
          (now.month == birth.month && now.day < birth.day)) {
        age--;
      }
    } else if (m.age > 0) {
      age = m.age;
    }
    String n(double v) =>
        v % 1 == 0 ? v.toInt().toString() : v.toStringAsFixed(1);
    final gender = canonicalGender(m.gender);
    final facts = <(String, String?)>[
      (L.t('Height', 'الطول'),
          m.height > 0 ? '${n(m.height)} ${L.t('cm', 'سم')}' : null),
      (L.t('Weight', 'الوزن'),
          m.weight > 0 ? '${n(m.weight)} ${L.t('kg', 'كغ')}' : null),
      (L.t('Gender', 'الجنس'),
          gender.isEmpty
              ? null
              : (gender == 'female' ? L.t('Female', 'أنثى') : L.t('Male', 'ذكر'))),
      (L.t('Age', 'العمر'),
          age == null || age <= 0 ? null : '$age ${L.t('yrs', 'سنة')}'),
    ];
    final anyMissing = facts.any((f) => f.$2 == null);

    return _section(
      L.t('Your basics', 'بياناتك الأساسية'),
      anyMissing
          ? L.t('What is already in your profile is filled in — add what is missing.',
              'اللي موجود بملفك انحط لحاله — كمّل الناقص بس.')
          : L.t('From your profile. Change them if something is different.',
              'من ملفك. عدّلها إذا في شي تغيّر.'),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: [
              for (final f in facts)
                Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 1.h),
                  decoration: BoxDecoration(
                    color: f.$2 == null ? Hp.orangeBg : Hp.fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${f.$1}: ${f.$2 ?? L.t('missing', 'ناقص')}',
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w800,
                      color: f.$2 == null ? Hp.orangeText : Hp.ink,
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 1.4.h),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final saved = await BodyDataSheet.show(
                context,
                levelHint: setup.experienceLevel,
              );
              if (saved) widget.onChanged?.call();
            },
            child: Container(
              padding: EdgeInsets.symmetric(vertical: 1.2.h),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: anyMissing ? Hp.orange : Hp.fill,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                anyMissing
                    ? L.t('Add what is missing', 'كمّل الناقص')
                    : L.t('Edit', 'عدّل'),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w900,
                  color: anyMissing ? Hp.onOrange : Hp.inkSoft,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Health check ──────────────────────────────────────────────────────────

  /// The health check. A "yes" to the injury question asks WHICH injury
  /// (injury_catalog.dart, grouped by body area): a known one lets the
  /// automatic plan go on around it (and the coach is told); «إصابة ثانية»,
  /// or any medical "yes" (heart, chest pain / dizziness, regular medication,
  /// another condition), stops the automatic plan until the coach looks —
  /// see HealthScreen.holds.
  Widget _healthSection(
    Map<String, bool> answers,
    List<String> rawAreas,
    List<String> moves,
  ) {
    // Answers saved by the first version name a pain area ('knee'): shown,
    // and kept, as the injury it stands for.
    final areas = [
      for (final a in rawAreas) injuryById(a)?.id ?? a,
    ];
    final injury = (answers['injury'] ?? false);
    final holds = HealthScreen.holdsFor(
      answers,
      injury ? areas : const [],
      movements: injury ? moves : const [],
    );
    final anyYes = answers.values.any((v) => v);
    final needArea = injury && areas.isEmpty;
    // «إصابة ثانية»: the app knows nothing about it, so the movement that
    // hurts is what it trains around — without one the plan waits for the
    // coach.
    final other = injury && areas.contains(kInjuryOtherArea);
    final needMove = other && moves.isEmpty;
    final look = !holds &&
        ((answers['meds'] ?? false) || (other && moves.isNotEmpty));
    final picked = [
      for (final a in areas) ?injuryById(a),
    ];

    // Saved once every question has an answer — and, for an injury, once
    // its kind is picked — so a half-done screen never reads as "all clear".
    void saveIfComplete(Map<String, bool> a, List<String> ar, List<String> mv) {
      if (!HealthScreen.questions.every(a.containsKey)) return;
      if ((a['injury'] ?? false) && ar.isEmpty) return;
      _saveHealth(a, ar, mv);
    }

    void toggle(String k) {
      final next = [...areas];
      if (!next.remove(k)) next.add(k);
      _rebuild(() => _areas = next);
      saveIfComplete(answers, next, moves);
    }

    void toggleMove(String k) {
      final next = [...moves];
      if (!next.remove(k)) next.add(k);
      _rebuild(() => _moves = next);
      saveIfComplete(answers, areas, next);
    }

    return _section(
      L.t('Before we build your plan', 'قبل ما نبني خطتك'),
      L.t(
        'A quick health check. The app doesn\'t diagnose anything — an injury shapes your plan around it, and a "yes" on the heart, chest pain or another condition keeps your plan a draft until your coach reviews it.',
        'فحص صحي سريع. التطبيق ما بيشخّص شي — الإصابة بتنبني خطتك حواليها، و«نعم» للقلب أو ألم الصدر أو حالة صحية ثانية بتخلّي خطتك مسودة لحد ما يراجعها مدربك.',
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final id in HealthScreen.questions) ...[
            Text(healthQuestionText(id), style: Hp.body.copyWith(height: 1.45)),
            SizedBox(height: 0.8.h),
            _chips<bool>(
              selected: answers[id],
              options: {
                false: L.t('No', 'لا'),
                true: L.t('Yes', 'نعم'),
              },
              onTap: (v) {
                final next = {...answers, id: v};
                final nextAreas =
                    id == 'injury' && !v ? const <String>[] : areas;
                final nextMoves =
                    id == 'injury' && !v ? const <String>[] : moves;
                _rebuild(() {
                  _health = next;
                  _areas = nextAreas;
                  _moves = nextMoves;
                });
                saveIfComplete(next, nextAreas, nextMoves);
              },
            ),
            if (id == 'injury' && injury) ...[
              SizedBox(height: 1.2.h),
              Text(
                L.t('Which injury? (pick all that apply)',
                    'شو الإصابة؟ (اختار كل اللي بينطبق)'),
                style: Hp.caption.copyWith(fontWeight: FontWeight.w800),
              ),
              for (final area in kInjuryAreas) ...[
                SizedBox(height: 1.1.h),
                Text(
                  _isAr ? area.ar : area.en,
                  style: Hp.caption.copyWith(color: Hp.inkSoft),
                ),
                SizedBox(height: 0.6.h),
                _multi(
                  selected: areas.toSet(),
                  options: {
                    for (final t in kInjuryTypes)
                      if (t.area == area.id) t.id: _isAr ? t.ar : t.en,
                  },
                  onToggle: toggle,
                ),
              ],
              SizedBox(height: 1.1.h),
              _multi(
                selected: areas.toSet(),
                options: {
                  kInjuryOtherArea: L.t('Another injury', 'إصابة ثانية'),
                },
                onToggle: toggle,
              ),
              if (needArea) ...[
                SizedBox(height: 0.8.h),
                Text(
                  L.t('Pick the injury, so the plan can work around it.',
                      'اختار الإصابة، عشان الخطة تمشي حواليها.'),
                  style: Hp.caption.copyWith(
                    color: Hp.warn,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              // The follow-up: which movement hurts. Optional for a known
              // injury (it narrows what is kept out further), needed for
              // «إصابة ثانية».
              if (!needArea) ...[
                SizedBox(height: 1.6.h),
                Text(
                  other
                      ? L.t('Which movement hurts? (needed for another injury)',
                          'أي حركة بتوجعك؟ (لازم للإصابة الثانية)')
                      : L.t('Which movement hurts? (optional)',
                          'أي حركة بتوجعك؟ (اختياري)'),
                  style: Hp.caption.copyWith(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 0.6.h),
                _multi(
                  selected: moves.toSet(),
                  options: {
                    for (final m in kPainMovements) m.id: _isAr ? m.ar : m.en,
                  },
                  onToggle: toggleMove,
                ),
                if (needMove) ...[
                  SizedBox(height: 0.8.h),
                  Text(
                    L.t(
                      'Pick at least one, so the plan can keep going without it. Otherwise it waits for your coach.',
                      'اختار حركة وحدة على الأقل، عشان الخطة تكمّل بدونها. وإلا بتستنى مدربك.',
                    ),
                    style: Hp.caption.copyWith(
                      color: Hp.warn,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ],
            SizedBox(height: 1.6.h),
          ],
          if (anyYes && !needArea)
            Container(
              padding: EdgeInsets.all(3.5.w),
              decoration: BoxDecoration(
                color: holds ? Hp.warnBg : Hp.blueBg,
                borderRadius: BorderRadius.circular(3.5.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppGlyph(
                    holds
                        ? PhosphorIconsDuotone.firstAidKit
                        : PhosphorIconsDuotone.bandaids,
                    color: holds ? Hp.warn : Hp.blueText,
                    size: 18.sp,
                  ),
                  SizedBox(width: 2.5.w),
                  Expanded(
                    child: Text(
                      holds
                          ? L.t(
                              'Your coach reviews this before the automatic plan runs — they get a notification now. Your coach can also build your plan by hand.',
                              'مدربك بيراجع جوابك قبل ما تشتغل الخطة التلقائية — وبيوصله تنبيه هلّق. ومدربك بيقدر يبنيلك خطتك بإيده.',
                            )
                          : look
                              ? L.t(
                                  "Your plan works right away${other ? ', without the movements you picked' : ''}, and your coach is asked to review it now. The app doesn't diagnose — if something hurts or worries you, see a specialist.",
                                  'خطتك بتشتغل هلّق${other ? ' بدون الحركات اللي اخترتها' : ''}، ومدربك بيوصله طلب يراجعها. التطبيق ما بيشخّص — إذا في شي بيوجعك أو مقلقك راجع مختص.',
                                )
                              : L.t(
                              'Your plan works around it: the movements that load it are out, the muscles around it train lighter on steadier machines, and a gentle rehab exercise opens those sessions. When it has healed, they come back gradually. Your coach is told too.${_tips(picked)}',
                              'خطتك بتمشي حوالين الإصابة: التمارين اللي بتضغط عليها طلعت، والعضلات اللي حواليها بتتمرّن أخف وعلى أجهزة أثبت، وبتبلّش هالجلسات بتمرين تأهيل خفيف. ولما تطيب بترجع التمارين بالتدريج. ومدربك بيوصله تنبيه كمان.${_tips(picked)}',
                            ),
                      style: Hp.caption.copyWith(
                        color: holds ? Hp.warn : Hp.blueText,
                        fontWeight: FontWeight.w700,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The picked injuries' own advice, one line each.
  String _tips(List<InjuryType> picked) => [
        for (final t in picked) '\n• ${_isAr ? t.tipAr : t.tipEn}',
      ].join();

  // ── Pieces ────────────────────────────────────────────────────────────────

  String _dayLabel(String d) {
    const ar = {
      'SAT': 'السبت',
      'SUN': 'الأحد',
      'MON': 'الاثنين',
      'TUE': 'الثلاثاء',
      'WED': 'الأربعاء',
      'THU': 'الخميس',
      'FRI': 'الجمعة',
    };
    return _isAr ? ar[d]! : d;
  }

  Widget _section(String title, String sub, Widget child, {String? note}) {
    return Container(
      margin: EdgeInsets.fromLTRB(4.8.w, 0, 4.8.w, 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: Hp.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Hp.heading),
          SizedBox(height: 0.4.h),
          Text(sub, style: Hp.caption.copyWith(height: 1.45)),
          SizedBox(height: 1.4.h),
          child,
          if (note != null) ...[
            SizedBox(height: 1.h),
            Text(
              note,
              style: Hp.caption.copyWith(
                color: Hp.warn,
                fontWeight: FontWeight.w700,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill(String label, bool on, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(horizontal: 3.6.w, vertical: 1.1.h),
        decoration: BoxDecoration(
          color: on ? Hp.orange : Hp.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w800,
            color: on ? Hp.onOrange : Hp.inkSoft,
          ),
        ),
      ),
    );
  }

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
          _pill(e.value, selected == e.key, () => onTap(e.key)),
      ],
    );
  }

  Widget _multi({
    required Set<String> selected,
    required Map<String, String> options,
    required ValueChanged<String> onToggle,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        for (final e in options.entries)
          _pill(e.value, selected.contains(e.key), () => onToggle(e.key)),
      ],
    );
  }

  Widget _exerciseList({
    required List<String> names,
    required String empty,
    required VoidCallback onAdd,
    required ValueChanged<String> onRemove,
  }) {
    return Wrap(
      spacing: 2.w,
      runSpacing: 1.h,
      children: [
        if (names.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 1.1.h),
            child: Text(empty, style: Hp.caption),
          ),
        for (final n in names)
          Container(
            padding: EdgeInsetsDirectional.fromSTEB(3.w, 0.8.h, 1.5.w, 0.8.h),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: 55.w),
                  child: Text(
                    cleanExerciseName(n),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.ink,
                    ),
                  ),
                ),
                SizedBox(width: 1.w),
                GestureDetector(
                  onTap: () => onRemove(n),
                  child: AppGlyph(PhosphorIconsDuotone.x, size: 15.sp, color: Hp.muted),
                ),
              ],
            ),
          ),
        GestureDetector(
          onTap: onAdd,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 3.4.w, vertical: 0.9.h),
            decoration: BoxDecoration(
              color: Hp.orangeBg,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppGlyph(PhosphorIconsDuotone.plus, size: 15.sp, color: Hp.orangeText),
                SizedBox(width: 1.w),
                Text(
                  L.t('Add', 'أضف'),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<List<String>?> _pickExercises(
    BuildContext context, {
    required String title,
    required List<String> initial,
  }) {
    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ExercisePicker(title: title, initial: initial),
    );
  }
}
