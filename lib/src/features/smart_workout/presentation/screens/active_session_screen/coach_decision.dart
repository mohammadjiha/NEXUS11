part of '../active_session_screen.dart';

/// «قرار الكوتش» on the session screen: the weight each exercise starts at
/// and why (progression_engine.dart), the quick set check on the rest
/// screen (form slipped / pain), and the advice for the rest of an
/// exercise's sets from how the last one went.
extension _CoachDecision on _ActiveSessionScreenState {
  /// Every logged appearance of [name], newest first.
  List<ExerciseAppearance> _appearances(String name) => appearancesOf(name, [
    for (final s in ref.read(workoutHistoryProvider))
      (at: s.timestamp, log: s.exercisesLog),
  ]);

  bool _isolation(String name) {
    final m = ref.read(exerciseByNameProvider(name))?.mechanics ?? '';
    return m.trim().isNotEmpty && m.trim().toLowerCase() != 'compound';
  }

  /// The decision for exercise [i] from its log, or null with no log.
  ProgressionDecision? _decide(int i, String equipment, double step) {
    final ex = _exercises[i];
    final history = _appearances(ex.name);
    if (history.isEmpty) return null;
    final unit = _unit;
    return ProgressionEngine.decide(
      history: history,
      reps: ex.reps,
      targetRir: _targetRir(i),
      equipment: equipment,
      level: _level,
      isolation: _isolation(ex.name),
      step: step,
      toUnit: unit.fromKg,
      unitAr: unit == WeightUnit.kg ? 'كغ' : 'باوند',
      unitEn: unit.label,
    );
  }

  /// One line under the exercise: what the weight is doing and why. Taps
  /// open the whole reason.
  Widget? _decisionNote() {
    final d = _decisions[_currentExerciseIndex];
    if (d == null || widget.isViewOnly) return null;
    final (DuoIcon icon, Color fg, Color bg) = switch (d.action) {
      ProgressionAction.increaseWeight => (
        PhosphorIconsDuotone.trendUp,
        Hp.goodText,
        Hp.goodBg,
      ),
      ProgressionAction.decreaseWeight || ProgressionAction.reduceLoad => (
        PhosphorIconsDuotone.trendDown,
        Hp.warn,
        Hp.warnBg,
      ),
      ProgressionAction.requestAssessment => (
        PhosphorIconsDuotone.firstAid,
        Hp.danger,
        Hp.warnBg,
      ),
      _ => (PhosphorIconsDuotone.info, Hp.muted, Hp.fill),
    };
    final title = switch (d.action) {
      ProgressionAction.increaseWeight => L.t('Weight up', 'زيادة وزن'),
      ProgressionAction.decreaseWeight ||
      ProgressionAction.reduceLoad => L.t('Lighter', 'أخف'),
      ProgressionAction.increaseReps => L.t('More reps', 'تكرارات أكثر'),
      ProgressionAction.requestAssessment =>
        d.reasons.contains(Why.plateau)
            ? L.t('Progress check', 'مراجعة التقدّم')
            : L.t('Careful', 'انتبه'),
      _ => L.t('Same weight', 'نفس الوزن'),
    };
    return Semantics(
      button: true,
      label: '$title. ${L.t(d.reasonEn, d.reasonAr)}',
      child: GestureDetector(
        onTap: () => _showDecision(d),
        child: Container(
          margin: EdgeInsets.only(top: 0.6.h),
          padding: EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.7.h),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(2.5.w),
          ),
          child: Row(
            children: [
              AppGlyph(icon, size: 12.5.sp, color: fg),
              SizedBox(width: 1.5.w),
              Expanded(
                child: Text(
                  '$title · ${L.t(d.reasonEn, d.reasonAr)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDecision(ProgressionDecision d) {
    final confidence = switch (d.confidence) {
      DecisionConfidence.high => L.t('High', 'عالية'),
      DecisionConfidence.medium => L.t('Medium', 'متوسطة'),
      DecisionConfidence.low => L.t(
        'Low — not enough data yet',
        'منخفضة — البيانات لسا قليلة',
      ),
    };
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 3.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              L.t('Why this weight', 'ليش هالوزن'),
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 1.2.h),
            Text(
              L.t(d.reasonEn, d.reasonAr),
              style: TextStyle(fontSize: 13.5.sp, color: Hp.ink, height: 1.5),
            ),
            if (d.recheckAr.isNotEmpty) ...[
              SizedBox(height: 1.h),
              Text(
                L.t('Next: ${d.recheckEn}', 'بعدين: ${d.recheckAr}'),
                style: TextStyle(
                  fontSize: 12.5.sp,
                  color: Hp.muted,
                  height: 1.5,
                ),
              ),
            ],
            SizedBox(height: 1.h),
            Text(
              L.t('Confidence: $confidence', 'درجة الثقة: $confidence'),
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
            SizedBox(height: 0.6.h),
            Text(
              L.t(
                'A suggestion, not an order: change the weight if the warm-up says otherwise.',
                'هذا اقتراح مش أمر: غيّر الوزن إذا الإحماء قال غير هيك.',
              ),
              style: TextStyle(fontSize: 12.sp, color: Hp.muted, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  // ── The set check on the rest screen ──────────────────────────────────

  /// Two quiet toggles under the reps-left question: the form slipped, or
  /// it hurt. Most sets need neither — nothing to tap when all was fine.
  Widget _setCheck(Map<String, dynamic> set) {
    Widget chip(String key, DuoIcon icon, String en, String ar) {
      final on = set[key] == true;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _rebuild(() => set[key] = !on);
              if (key == 'pain' && !on) _onSetPain();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: 2.w),
              decoration: BoxDecoration(
                color: on
                    ? (key == 'pain' ? Hp.danger : Hp.warn)
                    : Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(3.w),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(icon, size: 12.sp, color: Colors.white),
                  SizedBox(width: 1.5.w),
                  Flexible(
                    child: Text(
                      L.t(en, ar),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.only(top: 1.2.h),
      child: Row(
        children: [
          chip(
            'formBreak',
            PhosphorIconsDuotone.warning,
            'Form slipped',
            'الأداء تراجع',
          ),
          SizedBox(width: 2.w),
          chip('pain', PhosphorIconsDuotone.bandaids, 'It hurt', 'حسّيت بألم'),
        ],
      ),
    );
  }

  /// Pain on a set: the safety path. Never "push through": stop this
  /// exercise, or go on lighter only when it is mild and familiar.
  void _onSetPain() {
    final exIdx = _pendingExerciseIndex ?? _currentExerciseIndex;
    if (exIdx < 0 || exIdx >= _exercises.length) return;
    final name = _exercises[exIdx].name;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 3.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              L.t("Let's stop and look", 'خلّينا نوقف ونشوف'),
              style: TextStyle(
                fontSize: 17.sp,
                fontWeight: FontWeight.w900,
                color: Hp.ink,
              ),
            ),
            SizedBox(height: 1.2.h),
            Text(
              L.t(
                'Do not try a heavier weight or repeat the movement to test it. Stop now and get medical care if there is: sharp or sudden pain, a pop, swelling, numbness or tingling, weakness, a joint that gives way, or chest pain, dizziness or shortness of breath.',
                'ما تجرّب وزن أثقل وما تعيد الحركة لتختبرها. وقّف هلّق واطلب رعاية طبية إذا في: ألم حاد أو مفاجئ، صوت فرقعة، تورّم، خدر أو تنميل، ضعف، مفصل بيفلت، أو ألم صدر أو دوخة أو ضيق نفس.',
              ),
              style: TextStyle(fontSize: 13.sp, color: Hp.ink, height: 1.55),
            ),
            SizedBox(height: 2.h),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Hp.danger,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _stopForPain(exIdx);
              },
              child: Text(L.t('Stop this exercise', 'وقّف هالتمرين')),
            ),
            SizedBox(height: 1.h),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _painStopped.add(name);
                _applyWeightToRemaining(exIdx, _oneStepDown(exIdx));
              },
              child: Text(
                L.t(
                  'Mild and familiar — go on lighter, pain-free',
                  'خفيف ومعروف — بكمّل أخف وبدون ألم',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The rest of [exIdx]'s sets are not done today; the exercise is ticked
  /// in the after-workout pain question.
  void _stopForPain(int exIdx) {
    final sets = _exerciseSets[exIdx];
    if (sets == null) return;
    _painStopped.add(_exercises[exIdx].name);
    _rebuild(() {
      for (var k = 0; k < sets.length; k++) {
        final pending = _pendingExerciseIndex == exIdx && _pendingSetIndex == k;
        if (sets[k]['done'] != true && !pending) sets[k]['skipped'] = true;
      }
    });
  }

  double _stepFor(int exIdx) {
    final equipment =
        ref
            .read(exerciseByNameProvider(_exercises[exIdx].name))
            ?.equipmentRequired ??
        '';
    return _unit.stepKgFor(equipment);
  }

  double _oneStepDown(int exIdx) {
    final kg = _pendingKg(exIdx);
    final step = _stepFor(exIdx);
    return kg - step > 0 ? kg - step : kg;
  }

  double _pendingKg(int exIdx) {
    final set = _pendingSet;
    if (set == null) return 0;
    return _unit.parseToKg((set['kgCtrl'] as TextEditingController).text);
  }

  /// Every set of [exIdx] still to do starts at [kg].
  void _applyWeightToRemaining(int exIdx, double kg) {
    final sets = _exerciseSets[exIdx];
    if (sets == null || kg <= 0) return;
    _rebuild(() {
      for (var k = 0; k < sets.length; k++) {
        final pending = _pendingExerciseIndex == exIdx && _pendingSetIndex == k;
        if (sets[k]['done'] == true || sets[k]['skipped'] == true || pending) {
          continue;
        }
        (sets[k]['kgCtrl'] as TextEditingController).text = _unit.show(kg);
      }
    });
  }

  /// The advice for the rest of the resting exercise's sets, from the set
  /// that started this rest — once per exercise, and only while there is a
  /// set left to change.
  SetAdvice _currentAdvice() {
    final exIdx = _pendingExerciseIndex;
    final setIdx = _pendingSetIndex;
    final set = _pendingSet;
    if (exIdx == null || setIdx == null || set == null) return SetAdvice.none;
    if (widget.isViewOnly || widget.practice) return SetAdvice.none;
    if (_advised.contains('$exIdx') || _advised.contains('$exIdx:$setIdx')) {
      return SetAdvice.none;
    }
    final ex = _exercises[exIdx];
    if (ex.note == WorkoutPlanEngine.rehabNote) return SetAdvice.none;
    final sets = _exerciseSets[exIdx]!;
    final left = [
      for (var k = 0; k < sets.length; k++)
        if (k != setIdx &&
            sets[k]['done'] != true &&
            sets[k]['skipped'] != true)
          k,
    ];
    final firstSet = !sets.any((s) => s['done'] == true);
    final v = set['rir'];
    final unit = _unit;
    return adviseNextSet(
      kg: _pendingKg(exIdx),
      reps: int.tryParse((set['repsCtrl'] as TextEditingController).text) ?? 0,
      rir: v is int && v >= 0 ? v : null,
      repsTarget: ex.reps,
      targetRir: _targetRir(exIdx),
      step: _stepFor(exIdx),
      firstSet: firstSet,
      formBreak: set['formBreak'] == true,
      lastSet: left.isEmpty,
      toUnit: unit.fromKg,
      unitAr: unit == WeightUnit.kg ? 'كغ' : 'باوند',
      unitEn: unit.label,
    );
  }

  /// The advice card on the rest screen, with what it does on a tap.
  Widget? _adviceCard() {
    final a = _currentAdvice();
    if (a.kind == SetAdviceKind.none || a.kind == SetAdviceKind.stop) {
      return null;
    }
    final exIdx = _pendingExerciseIndex!;
    final setIdx = _pendingSetIndex!;
    final label = switch (a.kind) {
      SetAdviceKind.increase || SetAdviceKind.decrease => L.t(
        'Use ${_unit.show(a.weightKg!)}',
        'استخدم ${_unit.show(a.weightKg!)}',
      ),
      SetAdviceKind.moreRest => L.t('+30 s rest', '+٣٠ ثانية راحة'),
      _ => '',
    };
    return Container(
      width: double.infinity,
      margin: EdgeInsets.only(top: 1.2.h),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(4.w),
        border: Border.all(color: Hp.orange.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            L.t(a.en, a.ar),
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: 1.45,
            ),
          ),
          SizedBox(height: 1.h),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Hp.orange,
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: () {
                    if (a.kind == SetAdviceKind.moreRest) {
                      _adjustRestSeconds(a.extraRestSec);
                      _rebuild(() => _advised.add('$exIdx:$setIdx'));
                    } else {
                      _applyWeightToRemaining(exIdx, a.weightKg!);
                      _rebuild(() => _advised.add('$exIdx'));
                    }
                  },
                  child: Text(label),
                ),
              ),
              SizedBox(width: 2.w),
              TextButton(
                onPressed: () => _rebuild(
                  () => _advised.add(
                    a.kind == SetAdviceKind.moreRest
                        ? '$exIdx:$setIdx'
                        : '$exIdx',
                  ),
                ),
                child: Text(
                  L.t('Keep it', 'خلّيه'),
                  style: const TextStyle(color: Colors.white70),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Seconds since the last logged set — roughly the rest before this one
  /// (it includes the set itself). Only within the same exercise.
  int? _restSinceLastSet(int exIdx) {
    final at = _lastSetAt;
    if (at == null || _lastSetEx != exIdx) return null;
    return DateTime.now().difference(at).inSeconds;
  }
}
