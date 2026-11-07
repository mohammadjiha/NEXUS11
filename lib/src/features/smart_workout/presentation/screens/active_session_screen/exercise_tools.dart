part of '../active_session_screen.dart';

extension _ExerciseTools on _ActiveSessionScreenState {
  // Rest overlay — a navy sheet over a blurred, dimmed workout: a glowing
  // countdown ring, the next set, ±15s / skip and a primary CTA. Navy so the
  // rest reads as its own moment — the same surface as the session hero —
  // instead of one more white card.
  /// A muscle on an approved lighter week (a weekly-review suggestion the
  /// coach or the player accepted) trains with about a third fewer sets
  /// until it ends. Only here, at the start of a session: the plan itself
  /// is not rewritten, so it is back to normal on its own afterwards.
  void _applyMuscleRelief() {
    if (widget.isViewOnly || widget.practice) return;
    final relief = ref.read(muscleReliefProvider).value ?? const {};
    if (relief.isEmpty) return;
    final catalog =
        ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    final muscleOf = <String, String>{
      for (final e in catalog.entries)
        for (final ex in e.value) ex.name: e.key,
    };
    for (int i = 0; i < _exercises.length; i++) {
      final ex = _exercises[i];
      final muscle = muscleOf[ex.name] ?? ex.muscleGroup ?? '';
      if (!relief.containsKey(muscle)) continue;
      final fewer = relievedSets(ex.sets);
      if (fewer >= ex.sets) continue;
      _exercises[i] = ex.copyWith(sets: fewer);
      _relieved.add(i);
    }
  }

  /// Swap in place: fresh sets for the new exercise, then last time's
  /// numbers for it, if it has any. A machine linked to the old one goes.
  void _putInPlace(int i, RoutineExercise replacement) {
    final oldSets = _exerciseSets[i]!;
    _rebuild(() {
      _exercises[i] = replacement;
      _exerciseSets[i] = _newSets(replacement);
      _machineOf.remove(i);
      _insteadOf.remove(i);
      _coachSkipNotified.remove(i);
      if (_pendingExerciseIndex == i) {
        _pendingExerciseIndex = null;
        _pendingSetIndex = null;
      }
    });
    for (final s in oldSets) {
      (s['repsCtrl'] as TextEditingController).dispose();
      (s['kgCtrl'] as TextEditingController).dispose();
    }
    final history = ref.read(exerciseHistoryProvider).value;
    if (history != null) {
      _prefillFromHistory(i, history);
      if (mounted) _rebuild(() {});
    }
  }

  /// Earlier sessions' exercise entries, newest first.
  List<Map<String, dynamic>> _pastEntries() {
    final sessions = [...ref.read(workoutHistoryProvider)]
      ..sort((a, b) => (b.timestamp ?? DateTime(0))
          .compareTo(a.timestamp ?? DateTime(0)));
    return [
      for (final s in sessions)
        for (final e in s.exercisesLog ?? const [])
          if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  /// «شاهد الأداء»: on a scanned machine whose coach filmed this exercise,
  /// the coach's own video and notes; otherwise the library's sheet.
  void _watchForm(String name) {
    final picked = _machineOf[_currentExerciseIndex];
    if (picked != null) {
      final machines = ref.read(gymMachinesProvider).asData?.value ?? const [];
      for (final m in machines) {
        if (m.id == picked.id &&
            (m.detailOf(name)?.videoUrl ?? '').isNotEmpty) {
          MachineExerciseScreen.open(context, m, name);
          return;
        }
      }
    }
    ExerciseVideoSheet.show(context, name);
  }

  /// «امسح الجهاز» — NEXUS Scan from inside the session. The machine's page
  /// says whether it fits the current exercise; the plan is never changed by
  /// itself — only the player's choice of a coach-approved alternative swaps
  /// it, for today.
  Future<void> _scanMachine() async {
    if (widget.isViewOnly) return;
    final i = _currentExerciseIndex;
    if (i < 0 || i >= _exercises.length) return;
    final machine = await scanMachine(context);
    if (machine == null || !mounted) return;
    final ex = _exercises[i];
    // The coach's approved alternatives: the plan's, the gym's, then the
    // reviewed library's.
    Map<String, List<String>> gymAlts = const {};
    try {
      gymAlts = await ref
          .read(gymAlternativesProvider.future)
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      logIgnoredError(e, 'exercise_tools.scanMachine');
    }
    if (!mounted) return;
    final approved = <String>[
      // The plan's own allowed ones first (set by the coach for this plan).
      ...ex.alternatives,
      ...?gymAlts[ex.name.toLowerCase()],
      ...?ref.read(reviewedExerciseMetaProvider).value?[ex.name]?.alternatives,
    ];
    final past = _pastEntries();
    final last = lastOnMachine(past, ex.name, machine.id);
    final best = _bestSet(last.entry);
    final unit = _unit;
    final lastTime = last.entry == null
        ? null
        : last.sameMachine
            ? (best == null
                ? null
                : L.t(
                    'Last time on this machine: ${unit.show(best.$1)} ${unit.label} × ${best.$2}',
                    'آخر مرة على هالجهاز: ${unit.show(best.$1)} ${unit.label} × ${best.$2}'))
            : L.t(
                'Last time was on another machine — the weight may not compare: machines resist differently.',
                'آخر مرة كانت على جهاز تاني — الوزن ممكن ما ينقارن، لأنه مقاومة الأجهزة بتختلف.');
    final choice = await Navigator.of(context).push<MachineChoice>(
      MaterialPageRoute(
        builder: (_) => MachineProfileScreen(
          machine: machine,
          forExercise: ex.name,
          approved: approved,
          lastTime: lastTime,
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.swapped && choice.exercise != ex.name) {
      final logged = _exerciseSets[i]!.any((s) => s['done'] == true);
      if (logged) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(L.t('Swap anyway?', 'تبدّل التمرين؟')),
            content: Text(L.t(
              'The sets you logged for this exercise will be cleared.',
              'الجولات اللي سجّلتها لهاد التمرين رح تنمسح.',
            )),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(L.t('Cancel', 'إلغاء')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(L.t('Swap', 'بدّل')),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
      final picked = ref.read(exerciseByNameProvider(choice.exercise));
      _putInPlace(
        i,
        RoutineExercise(
          name: choice.exercise,
          sets: ex.sets,
          reps: ex.reps,
          weight: 0,
          restTime: ex.restTime,
          note: ex.note,
          muscleGroup: picked?.targetMuscleGroup ?? ex.muscleGroup,
          targetRir: ex.targetRir,
        ),
      );
      _insteadOf[i] = ex.name;
      if (_isCoachSession) {
        unawaited(_notifyCoachOfSwap(
            ex.shownName, '${cleanExerciseName(choice.exercise)} (${choice.machine.code})'));
      }
    }
    _rebuild(() => _machineOf[i] =
        (id: choice.machine.id, name: '${choice.machine.name} (${choice.machine.code})'));
    // Back on the machine it was last done on, after a session elsewhere:
    // start from what was lifted on THIS one.
    final newest = past.where((e) => e['name'] == choice.exercise).firstOrNull;
    final here = lastOnMachine(past, choice.exercise, choice.machine.id);
    final hereBest = _bestSet(here.entry);
    if (here.sameMachine &&
        newest != null &&
        newest['machineId'] != choice.machine.id &&
        hereBest != null) {
      for (final st in _exerciseSets[i]!) {
        if (st['done'] == true) continue;
        (st['kgCtrl'] as TextEditingController).text = _unit.show(hereBest.$1);
      }
      _rebuild(() {});
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(L.t(
        'Logged on ${choice.machine.name} (${choice.machine.code})',
        'رح ينسجّل على ${choice.machine.name} (${choice.machine.code})',
      )),
    ));
  }

  void _showWhy() {
    final i = _currentExerciseIndex;
    if (i < 0 || i >= _exercises.length) return;
    final ex = _exercises[i];
    final catalog =
        ref.read(firebaseExerciseCatalogProvider).value ?? const {};
    final muscleOf = <String, String>{
      for (final e in catalog.entries)
        for (final x in e.value) x.name: e.key,
    };
    String muscleFor(RoutineExercise e) =>
        muscleOf[e.name] ?? e.muscleGroup ?? '';
    final muscle = muscleFor(ex);
    final mainLift =
        _exercises.indexWhere((e) => muscleFor(e) == muscle) == i;
    final meta = ref.read(reviewedExerciseMetaProvider).value?[ex.name];
    final facts = <String, dynamic>{
      'exercise': cleanExerciseName(ex.name),
      'muscle': muscle,
      'mainLift': mainLift,
      'goal': ref.read(trainingProfileProvider).normalizedGoal,
      'level': _level,
      'sets': ex.sets,
      'reps': ex.reps,
      'repsInReserve': _targetRir(i),
      if (meta != null)
        'jointActions': [
          for (final a in meta.jointActions) kJointActions[a]?.$1 ?? a,
        ],
      if (_relieved.contains(i)) 'lighterWeekForThisMuscle': true,
    };
    showAiTextSheet(
      context,
      title: cleanExerciseName(ex.name),
      kind: 'why',
      facts: facts,
      fallback: whyFallback(facts, muscleLabel(muscle)),
    );
  }

  /// The coach-reviewed safety note for the exercise on screen, if any.
  String? _safetyNote() {
    if (_currentExerciseIndex < 0 ||
        _currentExerciseIndex >= _exercises.length) {
      return null;
    }
    final m = ref
        .read(reviewedExerciseMetaProvider)
        .value?[_exercises[_currentExerciseIndex].name];
    if (m == null) return null;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final t = (isAr ? m.safetyAr : m.safetyEn).trim();
    return t.isEmpty ? null : t;
  }

  // ── Reps in reserve ────────────────────────────────────────────────────────

  /// The level's own target, for a plan that carries none (a coach's
  /// template). Read once per build from the setup.
  String get _level =>
      ref.read(splitSetupDataProvider).value?.experienceLevel ?? 'beginner';

  /// Reps to leave in reserve on exercise [i]'s sets: the plan's target, or
  /// the level's and goal's default for a multi-joint lift.
  int _targetRir(int i) {
    if (i < 0 || i >= _exercises.length) return 2;
    return _exercises[i].targetRir ??
        WorkoutPlanEngine.targetRirFor(
          _level,
          isolation: false,
          goal: ref.read(trainingProfileProvider).normalizedGoal,
        );
  }

  /// The set resting right now, if any — its effort is asked on the rest
  /// screen, while the set is still fresh in the body.
  Map<String, dynamic>? get _pendingSet {
    final e = _pendingExerciseIndex;
    final i = _pendingSetIndex;
    if (e == null || i == null) return null;
    final sets = _exerciseSets[e];
    if (sets == null || i < 0 || i >= sets.length) return null;
    return sets[i];
  }

  /// "How many more good reps could you have done?" — on the rest screen.
  Widget _restRirQuestion(Map<String, dynamic> set) {
    final target = _targetRir(_pendingExerciseIndex ?? _currentExerciseIndex);
    final unsure = set['rir'] == -1;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(5.5.w),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  L.t(
                    'How many more clean reps could you have done?',
                    'كم عدّة كمان كان فيك تعمل بنفس الأداء السليم؟',
                  ),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.4,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.5.w, vertical: 0.5.h),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  L.t('Target $target', 'الهدف $target'),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFFC7C9FF),
                  ),
                ),
              ),
            ],
          ),
          if (_introSession) ...[
            SizedBox(height: 0.6.h),
            Text(
              L.t('Intro week: your weights are worked out from this answer.',
                  'أسبوع التعرّف: من هالجواب بنحسب أوزانك.'),
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w800,
                color: const Color(0xFFC7C9FF),
              ),
            ),
          ],
          SizedBox(height: 1.4.h),
          // 0 · 1 · 2 · 3 · 4+ in one row; "not sure" is the quiet link
          // under it, so six tall stacked buttons become one line.
          Row(
            children: [
              for (final v in const [0, 1, 2, 3, 4]) ...[
                if (v != 0) SizedBox(width: 2.w),
                Expanded(child: _restRirChip(set, v, target)),
              ],
            ],
          ),
          SizedBox(height: 0.6.h),
          Row(
            children: [
              Expanded(
                child: Text(
                  L.t('0 = no reps left', '0 = ما بقي ولا عدّة'),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.onHeroMuted,
                  ),
                ),
              ),
              Semantics(
                button: true,
                selected: unsure,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _rebuild(() => set['rir'] = -1),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 44),
                    padding: EdgeInsets.symmetric(horizontal: 3.w),
                    alignment: Alignment.center,
                    decoration: unsure
                        ? BoxDecoration(
                            color: Hp.orange,
                            borderRadius: BorderRadius.circular(99),
                          )
                        : null,
                    child: Text(
                      L.t('Not sure', 'مش متأكد'),
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w800,
                        color:
                            unsure ? Colors.white : const Color(0xFFC7C9FF),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// One reps-left answer on the rest sheet: filled indigo when picked,
  /// an indigo outline on the coach's target.
  Widget _restRirChip(Map<String, dynamic> set, int v, int target) {
    final picked = set['rir'] == v;
    final isTarget = v == target;
    return Semantics(
      button: true,
      selected: picked,
      child: GestureDetector(
        onTap: () => _rebuild(() => set['rir'] = v),
        child: Container(
          height: 6.h < 48 ? 48 : 6.h,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: picked ? Hp.orange : Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(3.5.w),
            border: isTarget && !picked
                ? Border.all(color: Hp.orange, width: 1.5)
                : null,
            boxShadow: picked ? Hp.orangeShadow : null,
          ),
          child: Text(
            _rirLabel(v),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  /// Removes a set that is still to do, with a moment to bring it back.
  void _deleteSet(List<Map<String, dynamic>> sets, int idx) {
    final removed = sets[idx];
    final exIdx = _currentExerciseIndex;
    _rebuild(() {
      sets.removeAt(idx);
      _editing = null;
      // A resting set further down moves up one.
      if (_pendingExerciseIndex == exIdx &&
          _pendingSetIndex != null &&
          _pendingSetIndex! > idx) {
        _pendingSetIndex = _pendingSetIndex! - 1;
      }
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(L.t('Set deleted', 'انحذفت الجولة')),
          action: SnackBarAction(
            label: L.t('Undo', 'تراجع'),
            onPressed: () {
              if (!mounted) return;
              _rebuild(() {
                final at = idx > sets.length ? sets.length : idx;
                sets.insert(at, removed);
                if (_pendingExerciseIndex == exIdx &&
                    _pendingSetIndex != null &&
                    _pendingSetIndex! >= at) {
                  _pendingSetIndex = _pendingSetIndex! + 1;
                }
              });
            },
          ),
        ),
      );
  }

  /// One more set, copying the last one's numbers.
  void _addSet(List<Map<String, dynamic>> sets) {
    _rebuild(() {
      sets.add({
        'repsCtrl': TextEditingController(
          text: (sets.last['repsCtrl'] as TextEditingController).text,
        ),
        'kgCtrl': TextEditingController(
          text: (sets.last['kgCtrl'] as TextEditingController).text,
        ),
        // Each set's effort is its own answer.
        'rir': null,
        'done': false,
        'skipped': false,
        'prev': sets.last['prev'],
        'prevKg': sets.last['prevKg'],
        'prevReps': sets.last['prevReps'],
        'prevLoaded': true,
      });
    });
  }
}
