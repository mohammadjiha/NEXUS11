part of '../active_session_screen.dart';

extension _SessionActions on _ActiveSessionScreenState {
  /// «جاهز اليوم؟» (readiness.dart) — before the first set, once per workout
  /// a day (a session reopened the same day isn't asked again), skippable.
  /// Tired → the lighter session, or rest today. Pain → today's movements
  /// that load the sore area are out, the own plan rests it for two weeks,
  /// and the coach is told.
  Future<void> _askReadiness() async {
    if (!mounted) return;
    // A restored session (session_draft.dart) is already under way: the
    // question is for before the first set, and its answers rebuild the
    // session, which would drop the sets already done.
    if (_exerciseSets.values.expand((s) => s).any((s) => s['done'] == true)) {
      return;
    }
    final last = ref.read(splitSetupDataProvider).value?.lastReadiness ??
        const <String, dynamic>{};
    final at = DateTime.tryParse('${last['at'] ?? ''}');
    if (at != null &&
        last['routine'] == widget.routine.id &&
        DateUtils.isSameDay(at, DateTime.now())) {
      return;
    }
    final out = await askReadiness(context, coachPlan: _isCoachSession);
    if (out == null || !mounted) return;
    final r = out.readiness;
    _readinessLog = readinessTrace(r, out.choice.name);
    ref.read(splitSetupDataProvider.notifier).saveReadiness({
      ...r.toJson(),
      'routine': widget.routine.id,
      'choice': out.choice.name,
    });
    if (r.pain) unawaited(_painBeforeSession(r.painRegion));
    if (out.choice == ReadinessChoice.rest) {
      // Ill below the neck (or a warning sign): today counts as a sick day,
      // so the first sessions back come back lighter (training_conditions
      // Comeback.fromSick).
      if (r.illness >= 2) {
        final now = DateTime.now();
        ref
            .read(splitSetupDataProvider.notifier)
            .setSick(DateTime(now.year, now.month, now.day));
      }
      context.pop();
      return;
    }
    var exercises = _exercises;
    final region = r.pain
        ? kPainRegions.where((x) => x.id == r.painRegion).firstOrNull
        : null;
    if (region != null) {
      final kept = [
        for (final e in exercises)
          if (!loadsRegion(e.name, region)) e,
      ];
      // Never an empty session: with nothing left, the coach decides.
      if (kept.isNotEmpty) exercises = kept;
    }
    if (out.choice == ReadinessChoice.lighter) {
      exercises = lighterSession(exercises);
      _lightToday = true;
    }
    // What the answers changed, kept with the session (readinessTrace).
    final keptNames = {for (final e in exercises) e.name};
    _readinessLog = readinessTrace(
      r,
      out.choice.name,
      removed: [
        for (final e in _exercises)
          if (!keptNames.contains(e.name)) e.name,
      ],
      lighter: out.choice == ReadinessChoice.lighter,
    );
    if (identical(exercises, _exercises)) return;
    _restartWith(exercises);
  }

  /// Replaces this session's exercises before any set is done (the
  /// readiness answer): fresh sets, the lighter-week relief kept by name,
  /// and the weights pre-filled again.
  void _restartWith(List<RoutineExercise> exercises) {
    final relieved = {for (final i in _relieved) _exercises[i].name};
    final machines = {
      for (final e in _machineOf.entries) _exercises[e.key].name: e.value,
    };
    for (final sets in _exerciseSets.values) {
      for (final s in sets) {
        (s['repsCtrl'] as TextEditingController).dispose();
        (s['kgCtrl'] as TextEditingController).dispose();
      }
    }
    _rebuild(() {
      _exercises = List.of(exercises);
      _currentExerciseIndex = 0;
      _relieved
        ..clear()
        ..addAll([
          for (int i = 0; i < _exercises.length; i++)
            if (relieved.contains(_exercises[i].name)) i,
        ]);
      _machineOf
        ..clear()
        ..addAll({
          for (int i = 0; i < _exercises.length; i++)
            i: ?machines[_exercises[i].name],
        });
      _restDurations = _ActiveSessionScreenState._planRests(_exercises);
      _decisions.clear();
      _exerciseSets = {
        for (int i = 0; i < _exercises.length; i++) i: _newSets(_exercises[i]),
      };
      final history = ref.read(exerciseHistoryProvider).value;
      if (history != null) {
        for (int i = 0; i < _exercises.length; i++) {
          _prefillFromHistory(i, history);
        }
      }
    });
  }

  /// Pain reported before the session: the sore area rests in the own plan
  /// for two weeks, and the coach hears of it. Best-effort.
  Future<void> _painBeforeSession(String regionId) async {
    // Everything read now: the player may already be leaving (rest today).
    final me = ref.read(currentUserModelProvider).asData?.value;
    final uid = me?.uid ?? ref.read(authStateProvider).asData?.value?.uid;
    final prefs = ref.read(exercisePrefsRepositoryProvider);
    final coachSession = _isCoachSession;
    final routineName = widget.routine.routineName;
    if (uid == null) return;
    if (!coachSession && regionId.isNotEmpty) {
      try {
        await prefs.avoidRegion(uid, regionId);
      } catch (e, st) {
        reportSilentError(e, st, 'workout.session.avoidRegion');
      }
    }
    final where = regionId.isEmpty ? '' : ' بـ${painRegionLabelAr(regionId)}';
    await tellCoach(
      ref.read(userRepositoryProvider),
      me,
      title: '🩹 وجع قبل التمرين',
      body: coachSession
          ? 'قال قبل «$routineName» إنو عنده وجع$where — الحركات اللي بتضغط عليه طلعت من حصة اليوم. راجع خطته.'
          : 'قال قبل تمرينه إنو عنده وجع$where — خطته بتريّح هالمنطقة أسبوعين. راجعه إذا لازم.',
    );
  }

  List<Map<String, dynamic>> _newSets(RoutineExercise ex) {
    return List.generate(
      ex.sets,
      (index) => {
        'repsCtrl': TextEditingController(
          text: ex.reps.contains('-') ? ex.reps.split('-')[1] : ex.reps,
        ),
        'kgCtrl': TextEditingController(text: '0'),
        // Reps in reserve, answered per set: 0–4 (4 = "4 or more"), -1 =
        // "not sure", null = not answered. It used to be a text field
        // pre-filled with 2, so every set nobody touched was logged as
        // "2 left" — a number the plan engine then read as the player's
        // effort. Unanswered now stays unanswered.
        'rir': null,
        'done': false,
        'skipped': false,
        'prevLoaded': false,
        'prev': '-',
      },
    );
  }

  /// Opens the spot request for the current exercise, with the weight of the
  /// next set to do.
  void _askForSpot() {
    final i = _currentExerciseIndex;
    final sets = _exerciseSets[i] ?? const [];
    var kg = 0.0;
    for (final st in sets) {
      if (st['done'] != true) {
        kg = _unit.parseToKg((st['kgCtrl'] as TextEditingController).text);
        break;
      }
    }
    SpotRequestSheet.show(
      context,
      exercise: _exercises[i].shownName,
      weight: kg,
    );
  }

  bool get _isCoachSession =>
      widget.source == 'coach' || widget.routine.id.startsWith('coach_');

  /// «هذا التمرين ما بناسبني» — replace the current exercise, from inside
  /// the session.
  ///
  /// The reason comes first, because it decides the rest:
  ///   just today  → swapped for this session, the plan unchanged;
  ///   not here    → out of the plan for good, a vote on the gym's list;
  ///   it hurts    → out for good, the area rested two weeks, and the
  ///                 alternatives are a DIFFERENT movement, steadier first;
  ///   too hard    → out for good, easier alternatives first;
  ///   don't like  → out for good.
  /// In every "for good" case the chosen alternative takes its place in the
  /// plan right away. A coach's plan is the coach's: today only, and the
  /// coach is told the reason.
  Future<void> _swapCurrentExercise() async {
    if (widget.isViewOnly) return;
    final i = _currentExerciseIndex;
    final old = _exercises[i];
    final choice = await askNotForMe(
      context,
      exerciseLabel: old.shownName,
      coachPlan: _isCoachSession,
    );
    if (choice == null || !mounted) return;
    final picked =
        await ExerciseSwapSheet.show(context, old.name, reason: choice.reason);
    if (picked == null || !mounted) return;
    if (picked.name == old.name) return;

    // Sets already logged on the old exercise belong to it — say so before
    // they go.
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

    final missing = choice.reason == NotForMe.missing;
    final always = choice.permanent && !_isCoachSession;

    final replacement = RoutineExercise(
      name: picked.name,
      sets: old.sets,
      reps: old.reps,
      weight: 0,
      restTime: old.restTime,
      note: old.note,
      muscleGroup: picked.targetMuscleGroup,
    );

    _putInPlace(i, replacement);

    if (always) _saveSwapToPlan(old.name, replacement);
    if (_isCoachSession) {
      unawaited(_notifyCoachOfSwap(old.shownName, cleanExerciseName(picked.name),
          reason: choice.reason));
    }
    if (missing) {
      // Excludes it from the player's own plan and votes on the gym's list.
      _reportMissing(old.name);
    } else if (always) {
      final uid = ref.read(authStateProvider).asData?.value?.uid;
      if (uid != null) {
        unawaited(rememberNotForMe(ref, uid, old.name, choice)
            .catchError((Object _) {}));
      }
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isCoachSession
                ? L.t('Swapped for today — your coach is told why',
                    'تبدّل لليوم، ومدربك رح يعرف السبب ✅')
                : always
                    ? L.t("Swapped — it won't come back in your plan",
                        'تبدّل، وما رح يرجع بخطتك ✅')
                    : L.t('Swapped for today', 'تبدّل لليوم ✅'),
          ),
        ),
      );
    }
  }

  /// "Always": the same swap in the player's own saved routine, keeping its
  /// id so it stays the same workout in the week.
  void _saveSwapToPlan(String oldName, RoutineExercise replacement) {
    final id = widget.routine.id;
    final generated = ref.read(generatedRoutinesProvider)[id];
    RoutineModel? base = generated;
    if (base == null) {
      for (final r in ref.read(msRoutinesProvider).value ?? const <RoutineModel>[]) {
        if (r.id == id) {
          base = r;
          break;
        }
      }
    }
    base ??= widget.routine;
    final list = [...base.exercises];
    final at = list.indexWhere((e) => e.name == oldName);
    if (at < 0) return;
    list[at] = replacement;
    ref.read(msRoutinesProvider.notifier).updateRoutine(
          id,
          base.copyWith(exercises: list),
        );
  }

  /// "It isn't at my gym": out of the player's own plan for good, and one
  /// vote on the gym's list. Best-effort, like the other side writes.
  void _reportMissing(String exerciseName) {
    final me = ref.read(currentUserModelProvider).asData?.value;
    final uid = me?.uid ?? ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    if (!_isCoachSession) {
      unawaited(ref
          .read(exercisePrefsRepositoryProvider)
          .exclude(uid, exerciseName, reason: ExcludeReason.missing)
          .catchError((Object _) {}));
    }
    final gymId = me?.gymId;
    if (gymId != null && gymId.isNotEmpty) {
      unawaited(
          ref.read(gymMissingRepositoryProvider).vote(gymId, uid, exerciseName));
    }
  }

  Future<void> _notifyCoachOfSwap(String from, String to,
      {NotForMe reason = NotForMe.today}) async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    final coachUid = me?.assignedCoachUid;
    if (me == null || coachUid == null || coachUid.isEmpty) return;
    final playerName = '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim();
    final who = playerName.isEmpty ? 'أحد لاعبيك' : playerName;
    try {
      await ref.read(userRepositoryProvider).sendInAppNotification(coachUid, {
            'title': '🔁 بدّل تمريناً',
            // The reason is the point: "it hurts" is something a coach acts
            // on, "not here" is something the gym does.
            'body': reason == NotForMe.today
                ? '$who بدّل "$from" بـ "$to" بجلسة اليوم.'
                : '$who بدّل "$from" بـ "$to" بجلسة اليوم — السبب: ${switch (reason) {
                    NotForMe.missing => 'الجهاز مش موجود بالنادي',
                    NotForMe.pain => 'الحركة بتوجعه',
                    NotForMe.hard => 'صعب عليه',
                    NotForMe.dislike => 'ما بحبه',
                    NotForMe.today => '',
                  }}.',
            'type': 'workout_skip',
            'route': '/coach_monitoring',
            'read': false,
            'senderId': me.uid,
            'createdAt': FieldValue.serverTimestamp(),
          });
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.session_actions');
      // Best-effort, like the skip ping.
    }
  }

  /// The unit weights are shown and typed in (saved as kg regardless).
  WeightUnit get _unit => ref.read(weightUnitProvider);

  /// kg | lb flipped mid-workout: every weight already typed is rewritten
  /// in the new unit so it stays the same load.
  void _convertAllFields(WeightUnit from, WeightUnit to) {
    for (final sets in _exerciseSets.values) {
      for (final st in sets) {
        convertField(st['kgCtrl'] as TextEditingController, from, to);
      }
    }
  }

  void _prefillFromHistory(int i, Map<String, PersonalRecord> history) {
    final ex = _exercises[i];
    final rec = history[ex.name];
    final lastWeight = rec?.lastWeight ?? 0.0;
    final lastReps = rec?.lastReps ?? 0;
    // Never done before, on the app's own plan: start from the plan's
    // cautious estimate (body weight × level × the lift) instead of 0, for
    // the player to adjust. Only for generated routines (gen_*) and Quick Log
    // (custom_*): elsewhere the stored weight can be a model default.
    final firstTime = lastWeight <= 0 &&
        (widget.routine.id.startsWith('gen_') ||
            // Quick Log: engine options, or a weight the player typed.
            widget.routine.id.startsWith('custom_')) &&
        ex.weight > 0;
    // The step is the equipment's own: a stack moves 5 kg / 10 lb, a
    // dumbbell 2 kg / 5 lb, a bar 2.5 kg / 5 lb.
    final equipment =
        ref.read(exerciseByNameProvider(ex.name))?.equipmentRequired ?? '';
    // The app's own plan: around an injury, back from one or from a break,
    // or in a new rep range (a strength block), the plan's own rules decide
    // the weight — the same ones its screens show (conditionWeight).
    final condition = widget.routine.id.startsWith('gen_') && !firstTime
        ? WorkoutPlanEngine.conditionWeight(
            name: ex.name,
            muscle: ex.muscleGroup ?? '',
            equipment: equipment,
            lastWeight: lastWeight,
            lastReps: lastReps,
            reps: ex.reps,
            profile: ref.read(trainingProfileProvider),
          )
        : null;
    // The intro week (intro_week.dart): a new player's first weights start
    // lighter than the estimate, and the session after an intro one is
    // weighed from what they actually did — weight, reps and reps left —
    // not from the guess or the usual single step.
    final step = _unit.stepKgFor(equipment);
    final intro = _introSession;
    final calibrated = !firstTime &&
            (rec?.lastIntro ?? false) &&
            widget.routine.id.startsWith('gen_')
        ? calibratedWeight(
            weight: lastWeight,
            reps: lastReps,
            rir: rec?.lastRir,
            targetReps: _repsBottom(ex.reps) ?? lastReps,
            targetRir: ex.targetRir ?? 2,
            step: step,
          )
        : null;
    // «قرار الكوتش» (progression_engine.dart): from the logged sessions of
    // this exercise — reps against the range, reps left, form, pain, the
    // real rest and the machine. It used to be one step up after any session
    // with every set at the top, whatever the effort or pain.
    final decision =
        !firstTime && lastWeight > 0 ? _decide(i, equipment, step) : null;
    if (decision != null) {
      _decisions[i] = decision;
    } else {
      _decisions.remove(i);
    }
    // The lighter session (readiness check): never more than last time.
    final light = _lightToday && !firstTime && lastWeight > 0;
    // No log to decide from (it is still loading, or the record predates
    // the log): last time's weight, no step up.
    final decided = decision != null && decision.weightKg > 0
        ? decision.weightKg
        : lastWeight;
    final planned = firstTime
        ? (intro ? introStartWeight(ex.weight, equipment, step) : ex.weight)
        : condition ?? calibrated ?? decided;
    final suggestedWeight =
        light && planned > lastWeight ? lastWeight : planned;
    // Reps to aim for: after a weight change, the bottom of the range; at
    // the same weight, what the decision says (one more than last time, up
    // to the top).
    final bottom = _repsBottom(ex.reps);
    final top = _repsTop(ex.reps);
    final weightMoved = (suggestedWeight - lastWeight).abs() > 0.01;
    final fromDecision = condition == null &&
        calibrated == null &&
        decision?.targetReps != null;
    final targetReps = lastReps <= 0
        ? 0
        : light && !weightMoved
            ? lastReps
            : weightMoved
                ? (bottom ?? lastReps)
                : fromDecision
                    ? decision!.targetReps!
                    : (top == null
                        ? lastReps
                        : (lastReps + 1 > top ? top : lastReps + 1));
    final sets = _exerciseSets[i]!;
    for (var k = 0; k < sets.length; k++) {
      final set = sets[k];
      if (set['done'] == true || set['skipped'] == true) continue;
      // The set resting right now was already performed at its numbers.
      if (_pendingExerciseIndex == i && _pendingSetIndex == k) continue;
      // "prev" shows last session's actual weight × reps. Kept as numbers
      // (kg) and drawn in the current unit, so the kg|lb switch redraws it.
      set['prevLoaded'] = true;
      set['prevKg'] = lastWeight;
      set['prevReps'] = lastReps;
      set['prev'] = lastWeight == 0.0 ? '-' : 'kg';
      // Filled again when the log arrives after the records, but never over
      // a number the player typed.
      final kgCtrl = set['kgCtrl'] as TextEditingController;
      if ((kgCtrl.text == '0' || kgCtrl.text == set['autoKg']) &&
          suggestedWeight > 0) {
        kgCtrl.text = _unit.show(suggestedWeight);
        set['autoKg'] = kgCtrl.text;
      }
      final repsCtrl = set['repsCtrl'] as TextEditingController;
      if (targetReps > 0 &&
          (set['autoReps'] == null || repsCtrl.text == set['autoReps'])) {
        repsCtrl.text = '$targetReps';
        set['autoReps'] = repsCtrl.text;
      }
    }
  }

  void _nextExercise() {
    if (_currentExerciseIndex < _exercises.length - 1) {
      _rebuild(() => _currentExerciseIndex++);
      _triggerTransitionAd();
    }
  }

  void _prevExercise() {
    if (_currentExerciseIndex > 0) {
      // No ad when stepping BACK — that isn't a completed exercise, and
      // bouncing back and forth would otherwise spam ads.
      _rebuild(() => _currentExerciseIndex--);
    }
  }

  /// Fired when the athlete finishes an exercise (all sets/rounds done) and
  /// moves forward to the next one. Uses the dedicated transition path so the
  /// ad still shows even though ads are otherwise suppressed mid-workout.
  void _triggerTransitionAd() {
    // Synchronous and instant: it either shows the already-loaded ad right now
    // or does nothing. It no longer waits for a load, so the ad can never
    // arrive late — on top of the set the athlete has already started.
    AdManager().showInterstitialAtWorkoutTransition();
  }
}
