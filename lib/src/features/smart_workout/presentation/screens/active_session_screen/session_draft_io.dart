part of '../active_session_screen.dart';

/// The session in progress on the device (services/session_draft.dart):
/// saved after every logged set and when the app goes to the background,
/// one draft per routine, cleared on finish. On opening: this routine's
/// draft is put back; another routine's is never touched without asking.
extension _SessionDraftIO on _ActiveSessionScreenState {
  bool get _keepsDraft => !widget.isViewOnly && !widget.practice;

  /// The player the drafts belong to ('_' when no one is signed in). Known
  /// once [_resolveDraftUid] has run on opening.
  String get _draftUid =>
      _draftOwner ?? ref.read(authStateProvider).asData?.value?.uid ?? '_';

  /// Waits (briefly) for the signed-in player, so a draft is never looked
  /// for under the wrong owner while sign-in is still loading.
  Future<void> _resolveDraftUid() async {
    final now = ref.read(authStateProvider);
    if (now.hasValue) {
      _draftOwner = now.value?.uid ?? '_';
      return;
    }
    try {
      final user = await ref
          .read(authStateProvider.future)
          .timeout(const Duration(milliseconds: 300));
      _draftOwner = user?.uid ?? '_';
    } catch (_) {
      _draftOwner = '_';
    }
  }

  /// Saves what has been done so far. A set still waiting on its rest was
  /// performed, so it is kept as done — as finishing would count it.
  void _saveDraft() {
    if (!_keepsDraft || _sessionFinished) return;
    final sets = <String, List<Map<String, dynamic>>>{};
    for (var i = 0; i < _exercises.length; i++) {
      final list = _exerciseSets[i] ?? const [];
      sets[_exercises[i].name] = [
        for (var k = 0; k < list.length; k++)
          {
            'kg': (list[k]['kgCtrl'] as TextEditingController).text,
            'reps': (list[k]['repsCtrl'] as TextEditingController).text,
            'rir': list[k]['rir'],
            'done':
                list[k]['done'] == true ||
                (_pendingExerciseIndex == i && _pendingSetIndex == k),
            'skipped': list[k]['skipped'] == true,
            if (list[k]['pain'] == true) 'pain': true,
            if (list[k]['formBreak'] == true) 'formBreak': true,
            'restSec': ?list[k]['restSec'],
          },
      ];
    }
    final draft = SessionDraft(
      uid: _draftUid,
      routineId: widget.routine.id,
      routineName: widget.routine.routineName,
      source: widget.source == 'coach' || widget.routine.id.startsWith('coach_')
          ? 'coach'
          : 'self',
      planVersion: _isCoachSession
          ? null
          : ref.read(splitSetupDataProvider).value?.planVersion,
      sessionId: _sessionId,
      startedAt: _startedAt,
      savedAt: DateTime.now(),
      activeSec: ref.read(activeSessionTimerProvider),
      pauses: _pauses,
      sets: sets,
      painCheck: {
        for (final e in _painCheck.entries)
          if (e.key < _exercises.length) _exercises[e.key].name: e.value,
      },
      warmUp: {
        for (final e in _warmUp.entries)
          if (e.key < _exercises.length) _exercises[e.key].name: e.value,
      },
      readiness: _readinessLog,
    );
    if (draft.doneSets == 0) return;
    unawaited(draft.save());
  }

  /// Puts back a draft of this routine, by exercise name, over the
  /// pre-filled sets, with its id and timing. Returns whether anything was
  /// restored.
  bool _applyDraft(SessionDraft saved) {
    final d = saved.resumedAt(DateTime.now());
    var restored = false;
    _rebuild(() {
      for (var i = 0; i < _exercises.length; i++) {
        final saved = d.sets[_exercises[i].name];
        final list = _exerciseSets[i];
        if (saved == null || list == null) continue;
        for (var k = 0; k < saved.length && k < list.length; k++) {
          final s = saved[k];
          final set = list[k];
          (set['kgCtrl'] as TextEditingController).text = '${s['kg'] ?? '0'}';
          (set['repsCtrl'] as TextEditingController).text =
              '${s['reps'] ?? ''}';
          // Typed by the player: the late pre-fill leaves them alone.
          set['autoKg'] = null;
          set['autoReps'] = '\u0000';
          set['rir'] = s['rir'] is int ? s['rir'] : null;
          set['done'] = s['done'] == true;
          set['skipped'] = s['skipped'] == true;
          if (s['pain'] == true) set['pain'] = true;
          if (s['formBreak'] == true) set['formBreak'] = true;
          if (s['restSec'] is int) set['restSec'] = s['restSec'];
          if (set['done'] == true) restored = true;
        }
        if (d.painCheck[_exercises[i].name] case final p?) _painCheck[i] = p;
        if (d.warmUp[_exercises[i].name] case final w?) _warmUp[i] = w;
      }
      _readinessLog ??= d.readiness;
      // Carry on at the first exercise with a set still to do.
      final next = [
        for (var i = 0; i < _exercises.length; i++)
          if ((_exerciseSets[i] ?? const []).any(
            (s) => s['done'] != true && s['skipped'] != true,
          ))
            i,
      ].firstOrNull;
      if (restored && next != null) _currentExerciseIndex = next;
    });
    if (restored) {
      // The same session: its id, its start, its own time — the hours it was
      // closed are a pause, not session time.
      _sessionId = d.sessionId;
      _startedAt = d.startedAt;
      _pauses = d.pauses;
      _sessionTimer?.seed(d.activeSec);
      unawaited(d.save());
    }
    return restored;
  }

  /// On opening: drafts past their keeping time are removed and the player
  /// told; this routine's draft is put back (asked first when it is old);
  /// another routine's draft is offered, never deleted without asking.
  Future<void> _restoreDraft() async {
    if (!_keepsDraft) return;
    await _resolveDraftUid();
    if (!mounted) return;
    final now = DateTime.now();
    final shelf = await SessionDraft.shelf(_draftUid, now);
    if (!mounted) return;
    if (shelf.removed.isNotEmpty) _tellRemoved(shelf.removed);

    final mine = shelf.kept
        .where((d) => d.routineId == widget.routine.id && d.doneSets > 0)
        .firstOrNull;
    if (mine != null) {
      if (mine.restorableFor(widget.routine.id, now)) {
        if (_applyDraft(mine)) _tellRestored(mine);
        return;
      }
      if (await _askOldDraft(mine) != true || !mounted) {
        unawaited(SessionDraft.clear(_draftUid, mine.routineId));
        return;
      }
      if (_applyDraft(mine)) _tellRestored(mine);
      return;
    }

    final other = shelf.kept
        .where((d) => d.routineId != widget.routine.id && d.doneSets > 0)
        .firstOrNull;
    if (other != null) await _askOtherDraft(other);
  }

  void _tellRestored(SessionDraft d) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          // With an action a snack bar stays until tapped, over the set
          // buttons: this one goes after its 8 seconds.
          persist: false,
          content: Text(
            L.t(
              'Your ${d.doneSets} logged sets are back — carry on.',
              'رجّعنا ${d.doneSets} جولات سجّلتها قبل — كمّل من وين وقفت.',
            ),
          ),
          action: SnackBarAction(
            label: L.t('Start over', 'ابدأ من جديد'),
            onPressed: () {
              unawaited(SessionDraft.clear(_draftUid, widget.routine.id));
              _restartWith(List.of(_exercises));
              _rebuild(() {
                _painCheck.clear();
                _warmUp.clear();
                _startedAt = DateTime.now();
                _sessionId = SessionDraft.newSessionId(_startedAt);
                _pauses = const [];
              });
              _sessionTimer?.stop();
              _sessionTimer?.start();
            },
          ),
        ),
      );
  }

  void _tellRemoved(List<SessionDraft> removed) {
    final names = removed
        .map((d) => d.routineName.isEmpty ? d.routineId : d.routineName)
        .join('، ');
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          L.t(
            'Removed an unfinished session older than a week: $names.',
            'شلنا جلسة ما خلصت عمرها أكثر من أسبوع: $names.',
          ),
        ),
      ),
    );
  }

  String _draftWhen(SessionDraft d) =>
      DateFormat('EEE d MMM, HH:mm').format(d.savedAt);

  /// This routine's draft from more than 12 hours ago: put it back, or start
  /// a new session (which removes it). True to put it back.
  Future<bool?> _askOldDraft(SessionDraft d) => showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(L.t('Unfinished session', 'جلسة ما خلصت')),
      content: Text(
        L.t(
          'You logged ${d.doneSets} sets of this workout on ${_draftWhen(d)} '
              'and never finished it.',
          'سجّلت ${d.doneSets} جولات من هذا التمرين يوم ${_draftWhen(d)} '
              'وما أنهيته.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(L.t('Start a new one', 'ابدأ جلسة جديدة')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(L.t('Carry it on', 'كمّلها')),
        ),
      ],
    ),
  );

  /// Another routine's unfinished session: carry it on (or finish it) there,
  /// keep it for later and do this one, or throw it away. Keeping it is what
  /// closing the question does.
  Future<void> _askOtherDraft(SessionDraft d) async {
    final name = d.routineName.isEmpty ? d.routineId : d.routineName;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(L.t('You have an unfinished session', 'عندك جلسة ما خلصت')),
        content: Text(
          L.t(
            '«$name»: ${d.doneSets} sets logged, ${_draftWhen(d)}. '
                'It stays saved unless you throw it away.',
            '«$name»: ${d.doneSets} جولات مسجّلة، ${_draftWhen(d)}. '
                'بتضل محفوظة إلا إذا اخترت تشيلها.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: Text(L.t('Throw it away', 'شيلها')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'open'),
            child: Text(L.t('Carry on / finish it', 'كمّلها أو أنهِها')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: Text(
              L.t('Keep it, start this one', 'خلّيها لبعدين وابدأ هاي'),
            ),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'discard':
        await SessionDraft.clear(_draftUid, d.routineId);
      case 'open':
        final routine = _routineById(d.routineId);
        final router = GoRouter.maybeOf(context);
        if (routine != null && router != null) {
          unawaited(router.pushReplacement(
            '/active-session',
            extra: {'routine': routine, 'source': d.source},
          ));
        } else {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                L.t(
                  'Open «$name» from your plan — its sets are saved.',
                  'افتح «$name» من خطتك — جولاتها محفوظة.',
                ),
              ),
            ),
          );
        }
      default:
      // Kept for later: nothing to do, it is still on the device.
    }
  }

  /// A routine the player can open, by id: their edited copy first, then the
  /// generated plan, then the catalog.
  RoutineModel? _routineById(String id) {
    final mods = ref.read(routineModificationsProvider).value;
    if (mods?[id] case final r?) return r;
    final plan = ref.read(workoutPlanResultProvider).routines[id];
    if (plan != null) return plan;
    return ref
        .read(msRoutinesProvider)
        .value
        ?.where((r) => r.id == id)
        .firstOrNull;
  }
}
