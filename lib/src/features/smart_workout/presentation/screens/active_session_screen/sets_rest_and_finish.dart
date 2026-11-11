part of '../active_session_screen.dart';

extension _SetsRestAndFinish on _ActiveSessionScreenState {
  void _startRestTimer() {
    final duration = _restDurations[_currentExerciseIndex] ?? 90;
    _rebuild(() {
      _isResting = true;
      _restSeconds = duration;
      _restMinimized = false;
      _restDrag = 0;
    });
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_restSeconds > 0) {
        _rebuild(() => _restSeconds--);
      } else {
        _closeRestTimer();
      }
    });
  }

  void _showRestDurationPicker(BuildContext context) {
    final duration = _restDurations[_currentExerciseIndex] ?? 90;
    final options = [30, 60, 90, 120, 180, 240, 300];
    showModalBottomSheet<void>(
      useSafeArea: true,
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(5.w)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(5.w, 3.h, 5.w, 1.h),
              child: Text(
                'rest_duration_for_exercise'.tr(context),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
            ),
            ...options.map((secs) {
              final selected = secs == duration;
              final label = secs < 60
                  ? '$secs ${'sec'.tr(context)}'
                  : '${secs ~/ 60} ${'min'.tr(context)}${secs % 60 != 0 ? ' ${secs % 60}s' : ''}';
              return ListTile(
                title: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    color: selected
                        ? Hp.orangeText
                        : Hp.ink,
                  ),
                ),
                trailing: selected
                    ? AppGlyph(
                        PhosphorIconsDuotone.check,
                        color: Hp.orangeText,
                        size: 18.sp,
                      )
                    : null,
                onTap: () {
                  _rebuild(() {
                    _restDurations[_currentExerciseIndex] = secs;
                    if (_isResting) _restSeconds = secs;
                  });
                  Navigator.pop(ctx);
                },
              );
            }),
            SizedBox(height: 1.h),
          ],
        ),
      ),
    );
  }

  void _closeRestTimer() {
    _restTimer?.cancel();
    // Rest ended without a skip → the pending set counts as done.
    _finalizePendingSet(asDone: true);
    _rebuild(() {
      _isResting = false;
      _restMinimized = false;
      _restDrag = 0;
    });
  }

  void _minimizeRest() => _rebuild(() {
        _restMinimized = true;
        _restDrag = 0;
      });

  /// Resolves the pending set (if any): done → green, otherwise skipped →
  /// red + coach ping. Clears the pending marker either way.
  void _finalizePendingSet({required bool asDone}) {
    final exIdx = _pendingExerciseIndex;
    final setIdx = _pendingSetIndex;
    _pendingExerciseIndex = null;
    _pendingSetIndex = null;
    if (exIdx == null || setIdx == null) return;
    final sets = _exerciseSets[exIdx];
    if (sets == null || setIdx >= sets.length) return;
    _rebuild(() {
      sets[setIdx]['done'] = asDone;
      sets[setIdx]['skipped'] = !asDone;
    });
    _saveDraft();
    if (!asDone) {
      unawaited(
        _notifyCoachOfSkip(exIdx, _exercises[exIdx].name),
      );
    }
  }

  /// Marks [setIdx] of the current exercise as pending and starts its rest.
  /// Any previously pending set is finalized as done first.
  void _beginSetRest(int setIdx) {
    if (widget.practice) {
      // No rest timer in the practice: the coach mark says what comes next.
      _rebuild(() {
        _exerciseSets[_currentExerciseIndex]![setIdx]['done'] = true;
        _practiceLogged = true;
        _editing = null;
      });
      return;
    }
    _finalizePendingSet(asDone: true);
    // The real rest before this set (roughly: it includes the set itself),
    // so reps gained on a much longer rest aren't read as the load getting
    // easier.
    final rest = _restSinceLastSet(_currentExerciseIndex);
    _exerciseSets[_currentExerciseIndex]![setIdx]['restSec'] = rest;
    _lastSetAt = DateTime.now();
    _lastSetEx = _currentExerciseIndex;
    _rebuild(() {
      _editing = null;
      _pendingExerciseIndex = _currentExerciseIndex;
      _pendingSetIndex = setIdx;
      // Re-attempting a previously skipped set clears its red while pending.
      _exerciseSets[_currentExerciseIndex]![setIdx]['skipped'] = false;
    });
    _saveDraft();
    _startRestTimer();
  }

  void _adjustRestSeconds(int delta) {
    _rebuild(() {
      _restSeconds = (_restSeconds + delta).clamp(0, 3600);
    });
  }

  /// Rest-overlay "Skip": the set that started this rest is marked skipped
  /// (RED, not done) + the coach is pinged, then the rest closes.
  void _skipCurrentSet() {
    _restTimer?.cancel();
    _finalizePendingSet(asDone: false);
    _rebuild(() {
      _isResting = false;
      _restMinimized = false;
      _restDrag = 0;
    });
  }

  /// Fire-and-forget: notify the player's assigned coach that a set of
  /// [exerciseName] was skipped. Sent at most once per exercise per session.
  /// The `onNotificationCreated` Cloud Function trigger turns this Firestore
  /// doc into a push notification (with sound) on the coach's device.
  Future<void> _notifyCoachOfSkip(
    int exerciseIndex,
    String exerciseName,
  ) async {
    if (widget.isViewOnly || widget.practice) return;
    if (!_coachSkipNotified.add(exerciseIndex)) return; // already pinged
    final me = ref.read(currentUserModelProvider).asData?.value;
    final coachUid = me?.assignedCoachUid;
    if (me == null || coachUid == null || coachUid.isEmpty) return;
    final playerName = '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim();
    final who = playerName.isEmpty ? 'أحد لاعبيك' : playerName;
    try {
      await ref.read(userRepositoryProvider).sendInAppNotification(coachUid, {
            'title': '⏭️ تخطّى تمريناً',
            'body': '$who تخطّى تمرين "$exerciseName" أثناء الجلسة.',
            'type': 'workout_skip',
            'route': '/coach_monitoring',
            'read': false,
            'senderId': me.uid,
            'createdAt': FieldValue.serverTimestamp(),
          });
    } catch (caught) {
      logIgnoredError(caught, 'smart_workout.sets_rest_and_finish');
      // Best-effort: never let a failed coach ping break the workout flow.
      _coachSkipNotified.remove(exerciseIndex); // allow a later retry
    }
  }

  int get _completedSets {
    int count = 0;
    _exerciseSets.forEach((_, sets) {
      for (var s in sets) {
        if (s['done'] == true) count++;
      }
    });
    return count;
  }

  int get _totalSets {
    int count = 0;
    _exerciseSets.forEach((_, sets) {
      count += sets.length;
    });
    return count;
  }

  void _logNextSet() {
    final currentSets = _exerciseSets[_currentExerciseIndex]!;
    // Next set that is neither done, skipped, nor already pending.
    int setIndex = -1;
    for (var i = 0; i < currentSets.length; i++) {
      final s = currentSets[i];
      final isPending =
          _pendingExerciseIndex == _currentExerciseIndex &&
          _pendingSetIndex == i;
      if (s['done'] != true && s['skipped'] != true && !isPending) {
        setIndex = i;
        break;
      }
    }

    if (setIndex != -1) {
      // Not marked done yet — goes pending until the rest decides its fate
      // (rest completes → green, Skip pressed → red).
      _beginSetRest(setIndex);
    } else {
      // If all done in this exercise, go to next
      if (_currentExerciseIndex < _exercises.length - 1) {
        _nextExercise();
      } else {
        _confirmFinish(context);
      }
    }
  }

  void _confirmFinish(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'finish_workout_q'.tr(context),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
            color: Hp.ink,
          ),
        ),
        content: Text(
          '${'progress_will_be_saved_1'.tr(context)}$_completedSets${'progress_will_be_saved_2'.tr(context)}$_totalSets${'progress_will_be_saved_3'.tr(context)}',
          style: TextStyle(
            fontSize: 14.sp,
            color: Hp.muted,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'keep_going'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                color: Hp.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _finishSession(context);
            },
            child: Text(
              'finish'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                color: Hp.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _finishSession(BuildContext context) {
    if (_sessionFinished || widget.practice) return;
    _sessionFinished = true;
    // Saved below under the session's own id (made when it started and kept
    // through any restore, so it can't be saved twice; Firestore keeps it
    // offline and sends it once): the on-device draft is no longer needed.
    unawaited(SessionDraft.clear(_draftUid, widget.routine.id));
    // A set still waiting on its rest decision was physically performed —
    // count it as done rather than dropping it.
    _finalizePendingSet(asDone: true);
    final now = DateTime.now();

    // Build exercises log — always include all exercises & all sets (skipped or done)
    final List<Map<String, dynamic>> exercisesLog = [];
    for (int i = 0; i < _exercises.length; i++) {
      final ex = _exercises[i];
      final sets = _exerciseSets[i]!;
      final logSets = <dynamic>[];
      for (int s = 0; s < sets.length; s++) {
        final done = sets[s]['done'] == true;
        final skipped = sets[s]['skipped'] == true;
        logSets.add({
          'setIndex': s + 1,
          // Always saved in kilograms, whatever unit was typed.
          'kg': _unit.kgForStorage((sets[s]['kgCtrl'] as TextEditingController).text),
          'reps': (sets[s]['repsCtrl'] as TextEditingController).text,
          // Reps left in the tank (0–4, 4 = "4 or more"), or nothing when
          // the player didn't answer or wasn't sure — the effort signal the
          // plan-suggestion engine reads, so a guess is never invented.
          'rir': _rirOf(sets[s]),
          if (sets[s]['rir'] == -1) 'rirUnsure': true,
          // The set check, and the real rest before the set.
          if (sets[s]['pain'] == true) 'pain': true,
          if (sets[s]['formBreak'] == true) 'formBreak': true,
          'restSec': ?sets[s]['restSec'],
          // Skipped if explicitly skipped OR never marked done — either way the
          // coach's monitor shows it red / not-done.
          'skipped': skipped || !done,
        });
      }
      // Always log the exercise so coach sees full picture (even if all skipped)
      exercisesLog.add({
        'name': ex.name,
        'sets': logSets,
        // What the plan asked for, so the session can be judged against it
        // later without reading a plan that may have changed since.
        'targetSets': ex.sets,
        'targetReps': ex.reps,
        'targetWeight': ex.weight,
        'targetRir': _targetRir(i),
        // The rest the plan asked for, and what «قرار الكوتش» decided for
        // the weight and why — the record of every change and its reason.
        'plannedRestSec': ex.restTime,
        if (_decisions[i] case final d?) 'decision': d.toJson(),
        'painCheck': ?_painCheck[i],
        // The warm-up ramp: done or skipped. Not sets — volume, the coach's
        // set count and the progression read only 'sets'.
        'warmUp': ?_warmUp[i],
        // NEXUS Scan: the machine it was done on, and the plan's exercise it
        // stood in for.
        if (_machineOf[i] case final m?) ...{
          'machineId': m.id,
          'machineName': m.name,
        },
        'insteadOf': ?_insteadOf[i],
      });
    }

    final session = CompletedSession(
      date: DateFormat('MMM d').format(now),
      dayName: DateFormat('EEE d').format(now).toUpperCase(),
      routineName: widget.routine.routineName,
      // At least 1 minute: a quick (<60s) session would compute 0, and the
      // Security Rule for workoutHistory requires durationMinutes > 0 — a 0
      // silently REJECTED the whole save, so the player's log never persisted
      // and the coach's monitor showed 0/9. Capped at 300 (the rule's max).
      durationMinutes: (ref.read(activeSessionTimerProvider) ~/ 60).clamp(
        1,
        300,
      ),
      completedSets: _completedSets,
      totalSets: _totalSets,
      category: widget.routine.category,
      // The id, not just the name. CompletedSession has carried this field and
      // week_pool_engine has matched on it first for a while, but nothing ever
      // passed it here — so every session saved with a null id and the engine
      // silently fell back to name matching, which is exactly what the id was
      // added to stop: a coach renaming a workout orphaned the sessions
      // already logged under the old name.
      routineId: widget.routine.id,
      timestampIso: now.toIso8601String(),
      exercisesLog: exercisesLog.isNotEmpty ? exercisesLog : null,
      // Coach-assigned routines use the id prefix 'coach_'.
      source: widget.source == 'coach' || widget.routine.id.startsWith('coach_')
          ? 'coach'
          : 'self',
      readiness: _readinessLog,
      // When it really started, the time spent in it, and the time away
      // (app in the background or closed) — kept apart, never added up.
      startedAtIso: _startedAt.toIso8601String(),
      activeSec: ref.read(activeSessionTimerProvider),
      pausedSec: SessionDraft.awaySec(_pauses),
      // The own plan's version: which plan this session was trained on.
      planVersion: _isCoachSession
          ? null
          : ref.read(splitSetupDataProvider).value?.planVersion,
    );
    // «بطاقة إنجاز»: what this session reached — read before it is saved
    // and before the records below move on.
    final sessionsBefore = [
      ref.read(workoutHistoryProvider).length,
      ref.read(currentUserModelProvider).asData?.value?.totalSessionsCompleted ?? 0,
    ].reduce((a, b) => a > b ? a : b);
    final bestBefore = <String, double>{
      for (final e in (ref.read(exerciseHistoryProvider).value ?? const {}).entries)
        e.key: e.value.weight,
    };
    _savedSessionId = ref.read(workoutHistoryProvider.notifier).addSession(session, id: _sessionId);
    if (widget.aiTrackingDay case final day?) _saveAiTrackingSession(day, session);
    final lifted = <String, double>{};

    // Save each exercise's ACTUAL performance (working weight + reps) so next
    // week's session pre-fills from it and can progress. reachedTarget = every
    // set completed → next week suggests a small bump.
    final exerciseHistory = ref.read(exerciseHistoryProvider.notifier);
    for (int i = 0; i < _exercises.length; i++) {
      final ex = _exercises[i];
      final sets = _exerciseSets[i]!;
      double workWeight = 0.0; // heaviest completed set's weight
      int workReps = 0; // reps of that heaviest completed set
      int? workRir; // reps left on it — what the intro week calibrates from
      int doneCount = 0;
      for (var set in sets) {
        if (set['done'] == true) {
          doneCount++;
          final kg = _unit.parseToKg((set['kgCtrl'] as TextEditingController).text);
          final reps =
              int.tryParse((set['repsCtrl'] as TextEditingController).text) ?? 0;
          if (kg >= workWeight) {
            workWeight = kg;
            workReps = reps;
            final v = set['rir'];
            workRir = v is int ? v : null;
          }
        }
      }
      // Reached = every set done AND every one at the top of the rep range
      // ("8-12" → 12 each). That is when the weight should go up next time;
      // short of it, the same weight comes back and the reps climb. A range
      // that isn't numbers (e.g. "30-45 sec") counts sets only.
      final top = _repsTop(ex.reps);
      var allAtTop = true;
      if (top != null) {
        for (final set in sets) {
          if (set['done'] != true) continue;
          final r =
              int.tryParse((set['repsCtrl'] as TextEditingController).text) ??
                  0;
          if (r < top) allAtTop = false;
        }
      }
      // A set that hurt or lost its form is not a target reached.
      final clean = !sets.any((st) =>
          st['done'] == true &&
          (st['pain'] == true || st['formBreak'] == true));
      final reachedTarget =
          doneCount == sets.length && sets.isNotEmpty && allAtTop && clean;
      if (workWeight > 0) lifted[ex.name] = workWeight;
      if (workWeight > 0.0 || workReps > 0) {
        exerciseHistory.recordPerformance(
          ex.name,
          weight: workWeight,
          reps: workReps,
          reachedTarget: reachedTarget,
          rir: workRir,
          intro: _introSession,
        );
      }
    }

    // Trophies are decided by the server once the session is saved (one
    // counted workout a day, at least 15 minutes and 6 sets — see TROPHY in
    // functions/trophies.js); this only plays the animation when it pays.
    final user = ref.read(currentUserModelProvider).asData?.value;
    final saved = _savedSessionId;
    if (user != null && _completedSets > 0 && saved != null) {
      final reason = 'crushed_workout_session'.tr(context);
      final trophies = ref.read(trophyServiceProvider);
      saved.then((id) {
        if (id == null || !context.mounted) return;
        trophies.showWhenAwarded(
          context: context,
          uid: user.uid,
          awardId: TrophyService.workoutAwardId(id),
          reason: reason,
        );
      });
    }

    final lang = Localizations.localeOf(context).languageCode;
    _achievements = _completedSets > 0
        ? sessionAchievements(
            sessionsAfter: sessionsBefore + 1,
            lifted: lifted,
            bestBefore: bestBefore,
            exerciseLabel: (n) =>
                ref.read(exerciseByNameProvider(n))?.localizedName(lang) ??
                cleanExerciseName(n),
          )
        : const [];

    _showWorkoutCompletedOverlay(context);
  }

  void _saveAiTrackingSession(String day, CompletedSession session) {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    if (uid == null) return;
    _aiSessionId = ref
        .read(aiTrackingRepositoryProvider)
        .addAiSession(uid, {
          'routineName': session.routineName,
          'category': session.category,
          'day': day,
          'durationMinutes': session.durationMinutes,
          'completedSets': session.completedSets,
          'totalSets': session.totalSets,
          'timestampIso': session.timestampIso,
          'exercisesLog': ?session.exercisesLog,
        })
        .then<String?>((id) => id)
        .catchError((Object e) {
          debugPrint('AI tracking session not saved: $e');
          return null;
        });
  }

  /// The after-workout answers on the AI tracking session too: how hard it
  /// felt and what hurt, which the next analysis treats as the strongest
  /// signal.
  void _reviewAiTrackingSession(int? rating, List<String> pain) {
    final uid = ref.read(authStateProvider).asData?.value?.uid;
    final pending = _aiSessionId;
    if (uid == null || pending == null || (rating == null && pain.isEmpty)) {
      return;
    }
    const felt = ['easy', 'just right', 'hard', 'too hard'];
    final review = [
      if (rating != null && rating >= 1 && rating <= 4)
        'felt ${felt[rating - 1]}',
      if (pain.isNotEmpty) 'pain in: ${pain.join(', ')}',
    ].join('; ');
    unawaited(pending.then((id) async {
      if (id == null) return;
      await ref
          .read(aiTrackingRepositoryProvider)
          .updateAiSession(uid, id, {'review': review, 'effort': ?rating});
    }).catchError((Object _) {}));
  }
}
