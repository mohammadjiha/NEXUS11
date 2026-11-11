part of '../active_session_screen.dart';

/// The session in progress on the device (services/session_draft.dart):
/// saved after every logged set and when the app goes to the background,
/// restored when the same routine is opened again, cleared on finish.
extension _SessionDraftIO on _ActiveSessionScreenState {
  bool get _keepsDraft => !widget.isViewOnly && !widget.practice;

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
            'done': list[k]['done'] == true ||
                (_pendingExerciseIndex == i && _pendingSetIndex == k),
            'skipped': list[k]['skipped'] == true,
            if (list[k]['pain'] == true) 'pain': true,
            if (list[k]['formBreak'] == true) 'formBreak': true,
            'restSec': ?list[k]['restSec'],
          },
      ];
    }
    final draft = SessionDraft(
      routineId: widget.routine.id,
      savedAt: DateTime.now(),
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
  /// pre-filled sets. Returns whether anything was restored.
  bool _applyDraft(SessionDraft d) {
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
          (set['repsCtrl'] as TextEditingController).text = '${s['reps'] ?? ''}';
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
          if ((_exerciseSets[i] ?? const [])
              .any((s) => s['done'] != true && s['skipped'] != true))
            i,
      ].firstOrNull;
      if (restored && next != null) _currentExerciseIndex = next;
    });
    return restored;
  }

  /// On opening: a draft of this routine from the last hours is put back,
  /// with a way to start over instead.
  Future<void> _restoreDraft() async {
    if (!_keepsDraft) return;
    final d = await SessionDraft.load();
    if (d == null || !mounted) return;
    if (!d.restorableFor(widget.routine.id, DateTime.now())) {
      // Another routine's, or too old: not this session's to keep.
      if (d.routineId != widget.routine.id ||
          DateTime.now().difference(d.savedAt) > SessionDraft.maxAge) {
        unawaited(SessionDraft.clear());
      }
      return;
    }
    if (!_applyDraft(d)) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(L.t(
            'Your ${d.doneSets} logged sets are back — carry on.',
            'رجّعنا ${d.doneSets} جولات سجّلتها قبل — كمّل من وين وقفت.',
          )),
          action: SnackBarAction(
            label: L.t('Start over', 'ابدأ من جديد'),
            onPressed: () {
              unawaited(SessionDraft.clear());
              _restartWith(List.of(_exercises));
              _rebuild(() {
                _painCheck.clear();
                _warmUp.clear();
              });
            },
          ),
        ),
      );
  }
}
