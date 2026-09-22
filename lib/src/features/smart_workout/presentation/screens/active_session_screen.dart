import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/services/ad_manager.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/celebration_burst.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gamification/services/trophy_service.dart';
import '../../../onboarding/views/splash_screen.dart' show kBrandOrange;
import '../../models/routine_model.dart';
import '../../providers/active_session_timer_provider.dart';
import '../../providers/exercise_history_provider.dart';
import '../../providers/exercise_media_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../utils/workout_labels.dart';
import '../widgets/exercise_video_sheet.dart';
import '../widgets/plate_calculator_sheet.dart';

class ActiveSessionScreen extends ConsumerStatefulWidget {
  final RoutineModel routine;
  final bool isViewOnly;
  final String? scheduledDay;
  final String source;
  const ActiveSessionScreen({
    super.key,
    required this.routine,
    this.isViewOnly = false,
    this.scheduledDay,
    this.source = 'self',
  });

  @override
  ConsumerState<ActiveSessionScreen> createState() =>
      _ActiveSessionScreenState();
}

class _ActiveSessionScreenState extends ConsumerState<ActiveSessionScreen>
    with WidgetsBindingObserver {
  int _currentExerciseIndex = 0;
  bool _isPaused = false;
  bool _sessionFinished = false;
  // Map exercise index to a list of sets. Each set is a Map of data.
  late Map<int, List<Map<String, dynamic>>> _exerciseSets;

  bool _isResting = false;
  int _restSeconds = 90;
  Timer? _restTimer;

  // Captured in initState and used in dispose().
  //
  // dispose() must stop the session timer, but reading a provider through `ref`
  // at that point throws: `ref` resolves via BuildContext, and by dispose() the
  // element is already unmounted ("Using 'ref' when a widget is about to or has
  // been unmounted is unsafe"). Holding the notifier itself sidesteps the
  // lookup entirely — this is the pattern Riverpod's own error message
  // recommends.
  ActiveSessionTimerNotifier? _sessionTimer;
  // Exercise indices for which the coach has already been pinged about a skip
  // this session — so skipping several sets of the same exercise sends the
  // coach only ONE notification (no flooding).
  final Set<int> _coachSkipNotified = {};
  // Per-exercise rest duration in seconds. Defaults to 90 s.
  late Map<int, int> _restDurations;

  // The set whose fate is decided by the CURRENT rest: tapping a set box (or
  // "log set") no longer marks it done immediately — it goes "pending" while
  // the rest timer runs. Rest finishing/closing normally → done (green);
  // pressing Skip in the rest overlay → skipped (red) on that same set.
  int? _pendingExerciseIndex;
  int? _pendingSetIndex;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Never interrupt an active workout with a fullscreen ad.
    if (!widget.isViewOnly) {
      AdManager().adsSuppressed = true;
    }
    // Grab the notifier now, while the element is still mounted, so dispose()
    // can stop the timer without touching `ref`.
    _sessionTimer = ref.read(activeSessionTimerProvider.notifier);
    if (!widget.isViewOnly) {
      Future.microtask(() => _sessionTimer?.start());
    }

    // Carry LAST week's numbers forward: pre-fill weight + reps from the last
    // session of the same exercise, and if it hit target, suggest a small
    // progressive bump (+2.5kg). Safe in initState.
    Future.microtask(() {
      ref.listenManual(exerciseHistoryProvider, (_, historyAsync) {
        historyAsync.whenData((history) {
          for (int i = 0; i < widget.routine.exercises.length; i++) {
            final ex = widget.routine.exercises[i];
            final rec = history[ex.name];
            final lastWeight = rec?.lastWeight ?? 0.0;
            final lastReps = rec?.lastReps ?? 0;
            // Progressive overload: bump only when last time was fully done.
            final suggestedWeight = (rec?.lastReachedTarget ?? false)
                ? lastWeight + 2.5
                : lastWeight;
            final prevStr = lastWeight == 0.0
                ? '-'
                : lastWeight.toString().replaceAll(RegExp(r'\.0$'), '');
            for (var set in _exerciseSets[i]!) {
              if (set['prevLoaded'] != true) {
                set['prevLoaded'] = true;
                // "prev" shows last session's actual weight × reps.
                set['prev'] = lastReps > 0 && lastWeight > 0
                    ? '$prevStr×$lastReps'
                    : prevStr;
                if ((set['kgCtrl'] as TextEditingController).text == '0' &&
                    suggestedWeight > 0) {
                  (set['kgCtrl'] as TextEditingController).text = suggestedWeight
                      .toString()
                      .replaceAll(RegExp(r'\.0$'), '');
                }
                if (lastReps > 0) {
                  (set['repsCtrl'] as TextEditingController).text = '$lastReps';
                }
              }
            }
          }
          if (mounted) setState(() {});
        });
      }, fireImmediately: true);
    });

    // Initialize per-exercise rest durations to 90 s
    _restDurations = {
      for (int i = 0; i < widget.routine.exercises.length; i++) i: 90,
    };

    // Initialize sets
    _exerciseSets = {};
    for (int i = 0; i < widget.routine.exercises.length; i++) {
      final ex = widget.routine.exercises[i];
      _exerciseSets[i] = List.generate(
        ex.sets,
        (index) => {
          'repsCtrl': TextEditingController(
            text: ex.reps.contains('-') ? ex.reps.split('-')[1] : ex.reps,
          ),
          'kgCtrl': TextEditingController(text: '0'),
          // Reps-in-reserve, not RPE: how many reps the lifter could still
          // have done. 2 is the hypertrophy sweet spot (the old RPE-8 default
          // expressed the same intensity, just less concretely).
          'rpeCtrl': TextEditingController(text: '2'),
          'done': false,
          'skipped': false,
          'prevLoaded': false,
          'prev': '-',
        },
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Re-enable ads once the workout screen is closed.
    AdManager().adsSuppressed = false;
    // Uses the captured notifier, NOT ref — see the field's declaration.
    _sessionTimer?.stop();
    _restTimer?.cancel();
    _exerciseSets.forEach((_, sets) {
      for (var s in sets) {
        (s['repsCtrl'] as TextEditingController).dispose();
        (s['kgCtrl'] as TextEditingController).dispose();
        (s['rpeCtrl'] as TextEditingController).dispose();
      }
    });
    super.dispose();
  }

  void _nextExercise() {
    if (_currentExerciseIndex < widget.routine.exercises.length - 1) {
      setState(() => _currentExerciseIndex++);
      _triggerTransitionAd();
    }
  }

  void _prevExercise() {
    if (_currentExerciseIndex > 0) {
      // No ad when stepping BACK — that isn't a completed exercise, and
      // bouncing back and forth would otherwise spam ads.
      setState(() => _currentExerciseIndex--);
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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      ref.read(activeSessionTimerProvider.notifier).pause();
    } else if (state == AppLifecycleState.resumed) {
      ref.read(activeSessionTimerProvider.notifier).resume();
    }
  }

  void _startRestTimer() {
    final duration = _restDurations[_currentExerciseIndex] ?? 90;
    setState(() {
      _isResting = true;
      _restSeconds = duration;
    });
    _restTimer?.cancel();
    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_restSeconds > 0) {
        setState(() => _restSeconds--);
      } else {
        _closeRestTimer();
      }
    });
  }

  void _showRestDurationPicker(BuildContext context) {
    final duration = _restDurations[_currentExerciseIndex] ?? 90;
    final options = [30, 60, 90, 120, 180, 240, 300];
    showModalBottomSheet(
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
                  color: const Color(0xFF1C1C1E),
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
                        ? kBrandOrange
                        : const Color(0xFF1C1C1E),
                  ),
                ),
                trailing: selected
                    ? Icon(
                        Icons.check_rounded,
                        color: kBrandOrange,
                        size: 18.sp,
                      )
                    : null,
                onTap: () {
                  setState(() {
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
    setState(() => _isResting = false);
  }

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
    setState(() {
      sets[setIdx]['done'] = asDone;
      sets[setIdx]['skipped'] = !asDone;
    });
    if (!asDone) {
      unawaited(
        _notifyCoachOfSkip(exIdx, widget.routine.exercises[exIdx].name),
      );
    }
  }

  /// Marks [setIdx] of the current exercise as pending and starts its rest.
  /// Any previously pending set is finalized as done first.
  void _beginSetRest(int setIdx) {
    _finalizePendingSet(asDone: true);
    setState(() {
      _pendingExerciseIndex = _currentExerciseIndex;
      _pendingSetIndex = setIdx;
      // Re-attempting a previously skipped set clears its red while pending.
      _exerciseSets[_currentExerciseIndex]![setIdx]['skipped'] = false;
    });
    _startRestTimer();
  }

  void _adjustRestSeconds(int delta) {
    setState(() {
      _restSeconds = (_restSeconds + delta).clamp(0, 3600);
    });
  }

  /// Rest-overlay "Skip": the set that started this rest is marked skipped
  /// (RED, not done) + the coach is pinged, then the rest closes.
  void _skipCurrentSet() {
    _restTimer?.cancel();
    _finalizePendingSet(asDone: false);
    setState(() => _isResting = false);
  }

  /// Fire-and-forget: notify the player's assigned coach that a set of
  /// [exerciseName] was skipped. Sent at most once per exercise per session.
  /// The `onNotificationCreated` Cloud Function trigger turns this Firestore
  /// doc into a push notification (with sound) on the coach's device.
  Future<void> _notifyCoachOfSkip(
    int exerciseIndex,
    String exerciseName,
  ) async {
    if (widget.isViewOnly) return;
    if (!_coachSkipNotified.add(exerciseIndex)) return; // already pinged
    final me = ref.read(currentUserModelProvider).asData?.value;
    final coachUid = me?.assignedCoachUid;
    if (me == null || coachUid == null || coachUid.isEmpty) return;
    final playerName = '${me.firstName ?? ''} ${me.lastName ?? ''}'.trim();
    final who = playerName.isEmpty ? 'أحد لاعبيك' : playerName;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(coachUid)
          .collection('notifications')
          .add({
            'title': '⏭️ تخطّى تمريناً',
            'body': '$who تخطّى تمرين "$exerciseName" أثناء الجلسة.',
            'type': 'workout_skip',
            'route': '/coach_monitoring',
            'read': false,
            'senderId': me.uid,
            'createdAt': FieldValue.serverTimestamp(),
          });
    } catch (_) {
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
      if (_currentExerciseIndex < widget.routine.exercises.length - 1) {
        _nextExercise();
      } else {
        _confirmFinish(context);
      }
    }
  }

  void _confirmFinish(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4.w)),
        title: Text(
          'finish_workout_q'.tr(context),
          style: TextStyle(
            fontSize: 18.sp,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF1C1C1E),
          ),
        ),
        content: Text(
          '${'progress_will_be_saved_1'.tr(context)}$_completedSets${'progress_will_be_saved_2'.tr(context)}$_totalSets${'progress_will_be_saved_3'.tr(context)}',
          style: TextStyle(
            fontSize: 14.sp,
            color: const Color(0xFF6E6E73),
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
                color: const Color(0xFF8E8E93),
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
                color: const Color(0xFF1C1C1E),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _finishSession(BuildContext context) {
    if (_sessionFinished) return;
    _sessionFinished = true;
    // A set still waiting on its rest decision was physically performed —
    // count it as done rather than dropping it.
    _finalizePendingSet(asDone: true);
    final now = DateTime.now();

    // Build exercises log — always include all exercises & all sets (skipped or done)
    final List<Map<String, dynamic>> exercisesLog = [];
    for (int i = 0; i < widget.routine.exercises.length; i++) {
      final ex = widget.routine.exercises[i];
      final sets = _exerciseSets[i]!;
      final logSets = [];
      for (int s = 0; s < sets.length; s++) {
        final done = sets[s]['done'] == true;
        final skipped = sets[s]['skipped'] == true;
        logSets.add({
          'setIndex': s + 1,
          'kg': (sets[s]['kgCtrl'] as TextEditingController).text,
          'reps': (sets[s]['repsCtrl'] as TextEditingController).text,
          // Skipped if explicitly skipped OR never marked done — either way the
          // coach's monitor shows it red / not-done.
          'skipped': skipped || !done,
        });
      }
      // Always log the exercise so coach sees full picture (even if all skipped)
      exercisesLog.add({'name': ex.name, 'sets': logSets});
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
    );
    ref.read(workoutHistoryProvider.notifier).addSession(session);

    // Save each exercise's ACTUAL performance (working weight + reps) so next
    // week's session pre-fills from it and can progress. reachedTarget = every
    // set completed → next week suggests a small bump.
    final exerciseHistory = ref.read(exerciseHistoryProvider.notifier);
    for (int i = 0; i < widget.routine.exercises.length; i++) {
      final ex = widget.routine.exercises[i];
      final sets = _exerciseSets[i]!;
      double workWeight = 0.0; // heaviest completed set's weight
      int workReps = 0; // reps of that heaviest completed set
      int doneCount = 0;
      for (var set in sets) {
        if (set['done'] == true) {
          doneCount++;
          final kg =
              double.tryParse((set['kgCtrl'] as TextEditingController).text) ??
              0.0;
          final reps =
              int.tryParse((set['repsCtrl'] as TextEditingController).text) ?? 0;
          if (kg >= workWeight) {
            workWeight = kg;
            workReps = reps;
          }
        }
      }
      final reachedTarget = doneCount == sets.length && sets.isNotEmpty;
      if (workWeight > 0.0 || workReps > 0) {
        exerciseHistory.recordPerformance(
          ex.name,
          weight: workWeight,
          reps: workReps,
          reachedTarget: reachedTarget,
        );
      }
    }

    final user = ref.read(currentUserModelProvider).asData?.value;
    if (user != null && _completedSets > 0) {
      // Points: 10 base + 1 per completed set (up to 20 from sets) + 5 bonus if all done
      final setBonus = _completedSets.clamp(0, 20);
      final allDoneBonus = (_completedSets == _totalSets && _totalSets > 0)
          ? 5
          : 0;
      final totalPoints = 10 + setBonus + allDoneBonus;

      ref
          .read(trophyServiceProvider)
          .awardTrophiesOnce(
            context: context,
            uid: user.uid,
            awardId: 'workout_${widget.routine.id}_${session.timestampIso}',
            amount: totalPoints,
            reason: 'crushed_workout_session'.tr(context),
          );
    }

    _showWorkoutCompletedOverlay(context);
  }

  void _showWorkoutCompletedOverlay(BuildContext context) {
    // Everything the two buttons do, in one place — the close icon and the
    // primary button were running identical five-line bodies.
    void leave(BuildContext ctx) {
      Navigator.pop(ctx);
      context.go('/dashboard');
      // The workout is over, so lift the mid-workout ad suppression before
      // asking for the ad — otherwise this call is silently dropped.
      AdManager().adsSuppressed = false;
      final currentUser = ref.read(currentUserModelProvider).asData?.value;
      AdManager().showInterstitialIfAppropriate(currentUser);
    }

    final isComplete = _completedSets >= _totalSets;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(6.w),
        child: Container(
          padding: EdgeInsets.fromLTRB(6.w, 3.h, 6.w, 4.h),
          decoration: BoxDecoration(
            // White, like every other sheet in the redesign. The dark slab was
            // the last surface still styled like the old theme.
            color: Colors.white,
            borderRadius: BorderRadius.circular(7.w),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: GestureDetector(
                  onTap: () => leave(ctx),
                  child: Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF5F5F7),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      color: const Color(0xFF3A3A3C),
                      size: 15.sp,
                    ),
                  ),
                ),
              ),

              // Green for a finished workout, brand orange for a partial save.
              // Green is this app's "done" colour everywhere else, so using it
              // on a 4-of-21 session would contradict the sentence beneath it.
              //
              // The confetti follows the same rule, and that rule is the whole
              // point: a burst fires ONLY when the player actually finished.
              // Celebrating 4 sets of 21 the same way as 21 of 21 would make
              // the celebration worthless on the day it is earned — and this
              // dialog already refuses to call that "completed" in words, so
              // it must not say otherwise in motion.
              Builder(
                builder: (context) {
                  final badge = Container(
                    width: 22.w,
                    height: 22.w,
                    decoration: BoxDecoration(
                      color: isComplete
                          ? const Color(0xFF34C759).withValues(alpha: 0.12)
                          : kBrandOrange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: 15.w,
                      height: 15.w,
                      decoration: BoxDecoration(
                        color:
                            isComplete ? const Color(0xFF34C759) : kBrandOrange,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isComplete
                            ? Icons.check_rounded
                            : Icons.bookmark_added_rounded,
                        color: Colors.white,
                        size: 30.sp,
                      ),
                    ),
                  );

                  if (!isComplete) return badge;

                  // Room for the particles to travel into. Without the extra
                  // box they would be clipped to the badge's own bounds and
                  // the burst would look like a shiver.
                  return SizedBox(
                    width: 44.w,
                    height: 44.w,
                    child: Center(
                      child: CelebrationBurst(child: badge),
                    ),
                  );
                },
              ),
              SizedBox(height: 3.h),

              Text(
                // Honest headline: only call it "completed" when the player
                // actually did (nearly) all the sets. Finishing early with a
                // few sets logged shows "progress saved" instead of a full
                // celebration — 3/15 used to say "Workout completed!".
                (isComplete ? 'workout_completed' : 'workout_progress_saved')
                    .tr(context),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 23.sp,
                  fontWeight: FontWeight.w900,
                  color: const Color(0xFF0D0D0F),
                  letterSpacing: -0.5,
                  height: 1.2,
                ),
              ),
              SizedBox(height: 1.2.h),
              Text(
                isComplete
                    ? '${'sets_finished_great_job_1'.tr(context)}$_completedSets${'sets_finished_great_job_2'.tr(context)}$_totalSets${'sets_finished_great_job_3'.tr(context)}'
                    : '${'sets_saved_partial_1'.tr(context)}$_completedSets${'sets_saved_partial_2'.tr(context)}$_totalSets${'sets_saved_partial_3'.tr(context)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF6E6E73),
                  height: 1.5,
                ),
              ),
              SizedBox(height: 2.6.h),

              // Sets logged, as a figure rather than only inside a sentence.
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(4.5.w),
                ),
                child: Column(
                  children: [
                    Text.rich(
                      TextSpan(
                        text: '$_completedSets',
                        style: TextStyle(
                          fontSize: 24.sp,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFF0D0D0F),
                          letterSpacing: -0.8,
                        ),
                        children: [
                          TextSpan(
                            text: ' / $_totalSets',
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF8E8E93),
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 0.2.h),
                    Text(
                      'sets'.tr(context),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF8E8E93),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 3.h),

              SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kBrandOrange,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  onPressed: () => leave(ctx),
                  child: Text(
                    // Was 'back_to_dashboard'.tr(context) — a key that exists
                    // nowhere in app_localizations, so the button literally
                    // rendered the string "back_to_dashboard". Inlined via L.t,
                    // which cannot silently fall through to its own key.
                    L.t('Back to dashboard', 'العودة للوحة'),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // exerciseHistoryProvider is now watched via listenManual in initState —
    // mutations happen outside build() to avoid side-effects during rendering.
    final currentEx = widget.routine.exercises[_currentExerciseIndex];
    final currentSets = _exerciseSets[_currentExerciseIndex]!;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Opacity(
              opacity: widget.isViewOnly ? 0.6 : 1.0,
              child: Column(
                children: [
                  _buildTopBar(context),
                  if (widget.isViewOnly)
                    Container(
                      width: double.infinity,
                      padding: EdgeInsets.symmetric(
                        vertical: 1.5.h,
                        horizontal: 4.4.w,
                      ),
                      color: kBrandOrange.withValues(alpha: 0.12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            color: const Color(0xFFB07D10),
                            size: 16.sp,
                          ),
                          SizedBox(width: 2.w),
                          Expanded(
                            child: Text(
                              '${'scheduled_for'.tr(context)}${widget.scheduledDay ?? 'future_text'.tr(context)}${'view_only_mode'.tr(context)}',
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF7A4D0A),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.only(
                        bottom: widget.isViewOnly ? 5.h : 20.h,
                      ),
                      child: Column(
                        children: [
                          _buildSessionHeader(context),
                          _buildExerciseSection(currentEx, currentSets),
                          if (!widget.isViewOnly) _buildPlateCalc(context),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Finish Bar
          if (!widget.isViewOnly)
            PositionedDirectional(
              bottom: 0,
              start: 0,
              end: 0,
              child: _buildFinishBar(context),
            ),

          // Rest Overlay
          if (_isResting) _buildRestOverlay(context),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 1.5.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          GestureDetector(
            onTap: () => context.pop(),
            child: Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE5E5EA)),
              ),
              child: Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 12.sp,
                color: const Color(0xFF1C1C1E),
              ),
            ),
          ),
          Text(
            localizeWorkoutLabel(
              widget.routine.category,
              Localizations.localeOf(context).languageCode,
            ),
            style: TextStyle(
              fontSize: 17.sp,
              fontWeight: FontWeight.w900,
              color: const Color(0xFF0D0D0F),
              letterSpacing: -0.3,
            ),
          ),
          Row(
            children: [
              GestureDetector(
                onTap: () {
                  final currentExName =
                      widget.routine.exercises[_currentExerciseIndex].name;
                  ExerciseVideoSheet.show(context, currentExName);
                },
                child: Container(
                  width: 8.w,
                  height: 8.w,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFE5E5EA)),
                  ),
                  child: Icon(
                    Icons.videocam_outlined,
                    size: 14.sp,
                    color: const Color(0xFF1C1C1E),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The session hero: the current exercise's own video thumbnail, with the
  /// routine name, elapsed clock and per-exercise progress laid over it.
  ///
  /// The thumbnail comes from the bundled library's VideoLink — every one of
  /// the 1,189 exercises has one — so no images ship with the app and a new
  /// exercise gets a picture the moment it is added. Tapping it opens the same
  /// ExerciseVideoSheet the camera button in the top bar already opened.
  Widget _buildSessionHeader(BuildContext context) {
    final currentName = widget.routine.exercises[_currentExerciseIndex].name;

    return Consumer(
      builder: (context, ref, _) {
        final hero = ref.watch(exerciseHeroProvider(currentName));

        return Container(
          margin: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 1.5.h),
          height: 26.h,
          decoration: BoxDecoration(
            color: const Color(0xFF141416),
            borderRadius: BorderRadius.circular(5.w),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // ── Hero ───────────────────────────────────────────────────────
              // Local muscle-group image first; YouTube's thumbnail only if
              // that asset is missing. The thumbnail is a frame grabbed out of
              // a stranger's upload — fine as a stopgap, wrong as the default.
              GestureDetector(
                onTap: () => ExerciseVideoSheet.show(context, currentName),
                child: Image.asset(
                  hero.assetPath,
                  fit: BoxFit.cover,
                  cacheWidth: 1000,
                  errorBuilder: (c, e, st) {
                    final url = hero.thumbnailUrl;
                    if (url == null) return const SizedBox.shrink();
                    return Image(
                      image: netImage(url, cacheWidth: 1000),
                      fit: BoxFit.cover,
                      // A dead image must not leave a broken box over the one
                      // screen the player is actively using.
                      errorBuilder: (c, e, st) => const SizedBox.shrink(),
                      loadingBuilder: (c, child, progress) =>
                          progress == null ? child : const SizedBox.shrink(),
                    );
                  },
                ),
              ),

              // Scrim, heaviest where the copy sits.
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.30),
                        Colors.black.withValues(alpha: 0.85),
                      ],
                    ),
                  ),
                ),
              ),

              // ── Overlay ────────────────────────────────────────────────────
              Padding(
                padding: EdgeInsets.all(4.w),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '${'ai_coach_day'.tr(context)}${Localizations.localeOf(context).languageCode.startsWith('ar') ? localizeWorkoutLabel(widget.routine.category, 'ar') : widget.routine.category.toUpperCase()}',
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white.withValues(alpha: 0.70),
                                  letterSpacing: 0.5,
                                ),
                              ),
                              SizedBox(height: 0.5.h),
                              Text(
                                localizeWorkoutLabel(
                                  widget.routine.routineName,
                                  Localizations.localeOf(context).languageCode,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 23.sp,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: -0.5,
                                  height: 1.15,
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: 2.w),
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.w,
                            vertical: 1.h,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(3.w),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.20),
                            ),
                          ),
                          child: Column(
                            children: [
                              Consumer(
                                builder: (context, ref, child) {
                                  return Text(
                                    ref.watch(formattedTimeProvider),
                                    style: TextStyle(
                                      fontSize: 18.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                      letterSpacing: -1,
                                    ),
                                  );
                                },
                              ),
                              Text(
                                'elapsed_time'.tr(context),
                                style: TextStyle(
                                  fontSize: 10.sp,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const Spacer(),

                    // Always offered: the sheet works from the exercise name,
                    // not from whichever image happened to render.
                    GestureDetector(
                        onTap: () =>
                            ExerciseVideoSheet.show(context, currentName),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 3.2.w,
                            vertical: 0.8.h,
                          ),
                          decoration: BoxDecoration(
                            color: kBrandOrange,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 15.sp,
                              ),
                              SizedBox(width: 1.4.w),
                              Text(
                                L.t('Watch form', 'شاهد الأداء'),
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    SizedBox(height: 1.4.h),
                    // Segments — one per exercise. Same three states as before:
                    // done, current, still to come.
                    Row(
                      children: List.generate(
                        widget.routine.exercises.length,
                        (index) {
                          Color color = Colors.white.withValues(alpha: 0.25);
                          if (index < _currentExerciseIndex) {
                            color = const Color(0xFF34C759);
                          }
                          if (index == _currentExerciseIndex) {
                            color = kBrandOrange;
                          }
                          return Expanded(
                            child: Container(
                              height: 4,
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildExerciseSection(
    RoutineExercise ex,
    List<Map<String, dynamic>> sets,
  ) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${'exercise_of_1'.tr(context)}${_currentExerciseIndex + 1}${'exercise_of_2'.tr(context)}${widget.routine.exercises.length}',
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w800,
                        color: kBrandOrange,
                        letterSpacing: 0.4,
                      ),
                    ),
                    SizedBox(height: 0.5.h),
                    Text(
                      ex.name,
                      style: TextStyle(
                        fontSize: 22.sp,
                        fontWeight: FontWeight.w900,
                        color: const Color(0xFF0D0D0F),
                        letterSpacing: -0.4,
                        // Library names run to four words plus "Video Exercise
                        // Guide"; two tight lines fit far more of that than two
                        // loose ones, and three would push the sets table down
                        // past the fold.
                        height: 1.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  GestureDetector(
                    onTap: _prevExercise,
                    child: Container(
                      width: 9.w,
                      height: 9.w,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF5F5F7),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 18.sp,
                        color: const Color(0xFF0D0D0F),
                      ),
                    ),
                  ),
                  SizedBox(width: 1.5.w),
                  GestureDetector(
                    onTap: _nextExercise,
                    child: Container(
                      width: 9.w,
                      height: 9.w,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF5F5F7),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 18.sp,
                        color: const Color(0xFF0D0D0F),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(height: 1.5.h),

          // Sets Table — card matching the approved sets-component design.
          Builder(
            builder: (context) {
              final doneCount = sets.where((s) => s['done'] == true).length;
              int vol = 0;
              for (final s in sets) {
                if (s['done'] == true) {
                  final r =
                      int.tryParse(
                        (s['repsCtrl'] as TextEditingController).text,
                      ) ??
                      0;
                  final w =
                      int.tryParse(
                        (s['kgCtrl'] as TextEditingController).text,
                      ) ??
                      0;
                  vol += r * w;
                }
              }
              Widget colHead(String t, {double? width, bool flex = false}) {
                final child = Text(
                  t,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF8A8A90),
                  ),
                );
                return flex
                    ? Expanded(child: child)
                    : SizedBox(width: width, child: child);
              }

              return Container(
                padding: EdgeInsets.all(3.5.w),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F5F7),
                  borderRadius: BorderRadius.circular(5.5.w),
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(bottom: 1.h),
                      child: Row(
                        children: [
                          colHead('set'.tr(context), width: 8.w),
                          SizedBox(width: 1.5.w),
                          colHead('prev'.tr(context), width: 11.w),
                          SizedBox(width: 1.5.w),
                          colHead('reps_upper'.tr(context), flex: true),
                          SizedBox(width: 1.5.w),
                          colHead('kg_upper'.tr(context), flex: true),
                          SizedBox(width: 1.5.w),
                          colHead('rpe_upper'.tr(context), width: 12.w),
                          SizedBox(width: 1.5.w),
                          SizedBox(width: 9.w),
                        ],
                      ),
                    ),
                    ...sets.asMap().entries.map((entry) {
                      int idx = entry.key;
                      var set = entry.value;
                      bool isDone = set['done'] == true;
                      bool isSkipped = set['skipped'] == true;
                      bool isPending =
                          _pendingExerciseIndex == _currentExerciseIndex &&
                          _pendingSetIndex == idx;

                      Widget fieldBox(
                        TextEditingController? ctrl, {
                        bool rpe = false,
                      }) {
                        // White on a grey card — the inverse of before, when
                        // the card was white and the fields grey.
                        final fill = isSkipped
                            ? const Color(0xFFFFE5E3)
                            : isPending
                            ? kBrandOrange.withValues(alpha: 0.10)
                            : Colors.white;
                        final bc = isDone
                            ? const Color(0xFFBFE9CD)
                            : isSkipped
                            ? const Color(0xFFFF3B30)
                            : isPending
                            ? kBrandOrange
                            : Colors.transparent;
                        final tc = isDone
                            ? const Color(0xFF1F9D4D)
                            : isSkipped
                            ? const Color(0xFFC01A12)
                            : rpe
                            ? const Color(0xFF9B7BF0)
                            : const Color(0xFF0D0D0F);
                        return Container(
                          height: 5.h,
                          decoration: BoxDecoration(
                            color: fill,
                            borderRadius: BorderRadius.circular(3.w),
                            border: Border.all(color: bc, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: TextField(
                            controller: ctrl,
                            enabled: !isDone && !widget.isViewOnly,
                            keyboardType: TextInputType.number,
                            textAlign: TextAlign.center,
                            // Reps in reserve is a 0–5 field: past 5 the set
                            // was too light to be a working set, so a bigger
                            // number is a typo. Clamp it and explain.
                            onChanged: rpe
                                ? (v) {
                                    final n = int.tryParse(v.trim());
                                    if (n == null || n <= 5) return;
                                    ctrl?.text = '5';
                                    ctrl?.selection =
                                        const TextSelection.collapsed(offset: 1);
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        duration: const Duration(seconds: 3),
                                        content: Text(L.t(
                                          'Reps left is 0–5. More than that means the set was too light.',
                                          'العدّات المتبقية من 0 إلى 5. أكثر من هيك معناها الجولة خفيفة زيادة.',
                                        )),
                                      ));
                                  }
                                : null,
                            style: TextStyle(
                              fontSize: 18.sp,
                              fontWeight: FontWeight.w900,
                              color: tc,
                            ),
                            decoration: const InputDecoration(
                              border: InputBorder.none,
                              isCollapsed: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 8),
                            ),
                          ),
                        );
                      }

                      final rowChildren = Row(
                        children: [
                          SizedBox(
                            width: 8.w,
                            child: Center(
                              child: Container(
                                width: 7.w,
                                height: 7.w,
                                decoration: BoxDecoration(
                                  color: isDone
                                      ? const Color(0xFF34C759)
                                      : kBrandOrange,
                                  borderRadius: BorderRadius.circular(2.5.w),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${idx + 1}',
                                  // Latin digits come from a fallback face —
                                  // same strut fix used across the redesign.
                                  strutStyle: StrutStyle(
                                    fontSize: 13.sp,
                                    height: 1.0,
                                    leading: 0,
                                    forceStrutHeight: true,
                                    leadingDistribution:
                                        TextLeadingDistribution.even,
                                  ),
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w900,
                                    height: 1.0,
                                    leadingDistribution:
                                        TextLeadingDistribution.even,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: 1.5.w),
                          SizedBox(
                            width: 11.w,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  set['prev'] == '-'
                                      ? '-'
                                      : set['prev']?.toString() ?? '',
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w800,
                                    color: const Color(0xFFB6B9BF),
                                  ),
                                ),
                                Text(
                                  'prev'.tr(context),
                                  style: TextStyle(
                                    fontSize: 10.sp,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFC7C7CC),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 1.5.w),
                          Expanded(
                            child: fieldBox(
                              set['repsCtrl'] as TextEditingController?,
                            ),
                          ),
                          SizedBox(width: 1.5.w),
                          Expanded(
                            child: fieldBox(
                              set['kgCtrl'] as TextEditingController?,
                            ),
                          ),
                          SizedBox(width: 1.5.w),
                          SizedBox(
                            width: 12.w,
                            child: fieldBox(
                              set['rpeCtrl'] as TextEditingController?,
                              rpe: true,
                            ),
                          ),
                          SizedBox(width: 1.5.w),
                          SizedBox(
                            width: 9.w,
                            child: widget.isViewOnly
                                ? const SizedBox.shrink()
                                : GestureDetector(
                                    onTap: () {
                                      if (isDone) {
                                        setState(() => set['done'] = false);
                                        return;
                                      }
                                      final isPendingTap =
                                          _pendingExerciseIndex ==
                                              _currentExerciseIndex &&
                                          _pendingSetIndex == idx;
                                      if (isPendingTap) return;
                                      _beginSetRest(idx);
                                    },
                                    child: Container(
                                      width: 9.w,
                                      height: 9.w,
                                      decoration: BoxDecoration(
                                        color: isDone
                                            ? const Color(0xFF34C759)
                                            : isSkipped
                                            ? const Color(0xFFFF3B30)
                                            : isPending
                                            ? kBrandOrange
                                            : Colors.white,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isDone
                                              ? const Color(0xFF34C759)
                                              : isSkipped
                                              ? const Color(0xFFFF3B30)
                                              : isPending
                                              ? kBrandOrange
                                              : const Color(0xFFD7DADE),
                                          width: 1.8,
                                        ),
                                      ),
                                      child: Icon(
                                        isSkipped
                                            ? Icons.close_rounded
                                            : isPending
                                            ? Icons.hourglass_bottom_rounded
                                            : Icons.check_rounded,
                                        color:
                                            (isDone || isSkipped || isPending)
                                            ? Colors.white
                                            : const Color(0xFFB6B9BF),
                                        size: 15.sp,
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      );

                      return Dismissible(
                        key: ValueKey(
                          '${ex.name}_set_${idx}_${DateTime.now().millisecondsSinceEpoch}',
                        ),
                        direction:
                            isDone ||
                                isPending ||
                                widget.isViewOnly ||
                                sets.length <= 1
                            ? DismissDirection.none
                            : DismissDirection.endToStart,
                        onDismissed: (_) {
                          setState(() => sets.removeAt(idx));
                        },
                        background: Container(
                          margin: EdgeInsets.only(bottom: 1.h),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF3B30),
                            borderRadius: BorderRadius.circular(3.5.w),
                          ),
                          alignment: AlignmentDirectional.centerEnd,
                          padding: EdgeInsetsDirectional.only(end: 4.w),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: Colors.white,
                            size: 18.sp,
                          ),
                        ),
                        child: Container(
                          margin: EdgeInsets.only(bottom: 1.h),
                          padding: EdgeInsets.symmetric(
                            horizontal: 1.5.w,
                            vertical: 0.7.h,
                          ),
                          decoration: BoxDecoration(
                            color: isDone
                                ? const Color(0xFFE7F8EE)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(3.5.w),
                          ),
                          child: rowChildren,
                        ),
                      );
                    }),
                    if (!widget.isViewOnly)
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            sets.add({
                              'repsCtrl': TextEditingController(
                                text:
                                    (sets.last['repsCtrl']
                                            as TextEditingController)
                                        .text,
                              ),
                              'kgCtrl': TextEditingController(
                                text:
                                    (sets.last['kgCtrl']
                                            as TextEditingController)
                                        .text,
                              ),
                              'rpeCtrl': TextEditingController(
                                text:
                                    (sets.last['rpeCtrl']
                                            as TextEditingController)
                                        .text,
                              ),
                              'done': false,
                              'skipped': false,
                              'prev': sets.last['prev'],
                              'prevLoaded': true,
                            });
                          });
                        },
                        child: Container(
                          width: double.infinity,
                          padding: EdgeInsets.symmetric(vertical: 1.4.h),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3.5.w),
                            border: Border.all(
                              color: const Color(0xFFD7DADE),
                              width: 1.5,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_rounded,
                                color: kBrandOrange,
                                size: 16.sp,
                              ),
                              SizedBox(width: 1.5.w),
                              Text(
                                'add_set'.tr(context),
                                style: TextStyle(
                                  fontSize: 14.sp,
                                  fontWeight: FontWeight.w800,
                                  color: kBrandOrange,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    SizedBox(height: 1.3.h),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: L.t('Completed ', 'المكتمل '),
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF8A8A90),
                            ),
                            children: [
                              TextSpan(
                                text: '$doneCount',
                                style: const TextStyle(
                                  color: Color(0xFF34C759),
                                ),
                              ),
                              TextSpan(
                                text: ' ${L.t('of', 'من')} ${sets.length}',
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${L.t('Volume: ', 'الحجم: ')}$vol ${'kg_upper'.tr(context).toLowerCase()}',
                          style: TextStyle(
                            fontSize: 12.sp,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF8A8A90),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPlateCalc(BuildContext context) {
    return GestureDetector(
      onTap: () => PlateCalculatorSheet.show(context),
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 4.4.w, vertical: 1.h),
        padding: EdgeInsets.all(3.w),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF8E8),
          border: Border.all(color: const Color(0xFFF5D78E)),
          borderRadius: BorderRadius.circular(3.w),
        ),
        child: Row(
          children: [
            Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: kBrandOrange,
                borderRadius: BorderRadius.circular(2.w),
              ),
              child: Icon(
                Icons.fitness_center_rounded,
                color: Colors.white,
                size: 14.sp,
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'plate_calculator'.tr(context),
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF7A4D0A),
                    ),
                  ),
                  Text(
                    'plate_calculator_desc'.tr(context),
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: const Color(0xFFB07D10),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: const Color(0xFFB07D10),
              size: 16.sp,
            ),
          ],
        ),
      ),
    );
  }

  /// The "up next" strip that sits above the action row.
  ///
  /// Reads routine.exercises[current + 1] — no new data — and tapping it calls
  /// the existing _nextExercise(). Hidden on the last exercise, in view-only
  /// mode, and while a rest timer is up, so it never competes with the thing
  /// the player is actually doing.
  Widget _buildNextUpStrip(BuildContext context) {
    final next = _currentExerciseIndex + 1;
    if (widget.isViewOnly ||
        _isResting ||
        next >= widget.routine.exercises.length) {
      return const SizedBox.shrink();
    }

    final ex = widget.routine.exercises[next];
    return Padding(
      padding: EdgeInsets.only(bottom: 1.2.h),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _nextExercise,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.1.h),
          decoration: BoxDecoration(
            color: const Color(0xFF141416),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            children: [
              Container(
                width: 8.w,
                height: 8.w,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${next + 1}',
                  strutStyle: StrutStyle(
                    fontSize: 11.sp,
                    height: 1.0,
                    leading: 0,
                    forceStrutHeight: true,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                    leadingDistribution: TextLeadingDistribution.even,
                    color: Colors.white,
                  ),
                ),
              ),
              SizedBox(width: 2.6.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      L.t('Next', 'التالي'),
                      style: TextStyle(
                        fontSize: 10.5.sp,
                        fontWeight: FontWeight.w700,
                        color: Colors.white.withValues(alpha: 0.55),
                        letterSpacing: 0.4,
                      ),
                    ),
                    Text(
                      ex.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              Text(
                '${ex.sets} × ${ex.reps}',
                style: TextStyle(
                  fontSize: 11.5.sp,
                  fontWeight: FontWeight.w800,
                  color: kBrandOrange,
                ),
              ),
              SizedBox(width: 2.w),
              Icon(
                // Mirrors itself under an RTL Directionality.
                Icons.arrow_forward_rounded,
                size: 14.sp,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFinishBar(BuildContext context) {
    int total = _totalSets;
    int completed = _completedSets;
    double progress = total == 0 ? 0 : completed / total;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE5E5EA))),
      ),
      // SafeArea keeps the bar above the phone's gesture / navigation bar so
      // the "log round" button is never tucked under the system bar.
      child: SafeArea(
        top: false,
        minimum: EdgeInsets.only(bottom: 1.5.h),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: 4.4.w,
            end: 4.4.w,
            top: 1.h,
          ),
          child: Column(
            children: [
              _buildNextUpStrip(context),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE5E5EA),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: progress,
                        child: Container(
                          decoration: BoxDecoration(
                            color: kBrandOrange,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Text(
                    '$completed / $total ${'sets'.tr(context)}',
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF0D0D0F),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 1.5.h),
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      setState(() => _isPaused = !_isPaused);
                      if (_isPaused) {
                        ref.read(activeSessionTimerProvider.notifier).pause();
                      } else {
                        ref.read(activeSessionTimerProvider.notifier).resume();
                      }
                    },
                    child: Container(
                      width: 12.w,
                      height: 12.w,
                      decoration: const BoxDecoration(
                        color: Color(0xFFF5F5F7),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isPaused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        color: const Color(0xFF1C1C1E),
                        size: 16.sp,
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  Expanded(
                    child: GestureDetector(
                      onTap: _logNextSet,
                      child: Container(
                        height: 12.w,
                        decoration: BoxDecoration(
                          color: kBrandOrange,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        alignment: Alignment.center,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 16.sp,
                            ),
                            SizedBox(width: 2.w),
                            Text(
                              'log_set_done'.tr(context),
                              style: TextStyle(
                                fontSize: 17.sp,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 2.w),
                  GestureDetector(
                    onTap: () => _confirmFinish(context),
                    child: Container(
                      height: 12.w,
                      padding: EdgeInsets.symmetric(horizontal: 4.w),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF5F5F7),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'finish'.tr(context),
                        style: TextStyle(
                          fontSize: 14.5.sp,
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF3A3A3C),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // Rest overlay — white bottom sheet over a blurred, dimmed workout, with a
  // countdown ring, next-set card, ±15s / skip controls and a primary CTA.
  // (design: nexus-rest-timer-alt.html)
  Widget _buildRestOverlay(BuildContext context) {
    final duration = (_restDurations[_currentExerciseIndex] ?? 90);
    final total = duration > _restSeconds ? duration : _restSeconds;
    final progress = total > 0 ? (_restSeconds / total).clamp(0.0, 1.0) : 0.0;
    // Red under 10s is a warning, not an accent — it must stay distinct from
    // the brand colour, or "almost out of rest" stops reading as urgent.
    final ringColor = _restSeconds <= 10
        ? const Color(0xFFFF3B30)
        : kBrandOrange;

    // Next set / next exercise (same logic as before).
    final currentSets = _exerciseSets[_currentExerciseIndex]!;
    final nextIdx = currentSets.indexWhere((s) => s['done'] != true);
    String nextTitle;
    String nextBadge;
    if (nextIdx != -1) {
      final ns = currentSets[nextIdx];
      final reps = (ns['repsCtrl'] as TextEditingController).text;
      final kg = (ns['kgCtrl'] as TextEditingController).text;
      nextTitle = widget.routine.exercises[_currentExerciseIndex].name;
      nextBadge =
          '${L.t('Set ', 'جولة ')}${nextIdx + 1} · $reps × $kg${'kg_upper'.tr(context).toLowerCase()}';
    } else if (_currentExerciseIndex < widget.routine.exercises.length - 1) {
      nextTitle = widget.routine.exercises[_currentExerciseIndex + 1].name;
      nextBadge = L.t('Next exercise', 'التمرين التالي');
    } else {
      nextTitle = 'workout_complete_exclamation'.tr(context);
      nextBadge = '';
    }

    return Positioned.fill(
      child: Stack(
        children: [
          // Dim + blur over the workout behind.
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
              child: Container(
                color: const Color(0xFF0A0A0C).withValues(alpha: 0.55),
              ),
            ),
          ),
          // Close (X) — dismisses rest (set counts as done).
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: EdgeInsetsDirectional.only(top: 1.h, end: 5.w),
                child: GestureDetector(
                  onTap: _closeRestTimer,
                  child: Container(
                    width: 10.w,
                    height: 10.w,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                      size: 16.sp,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Bottom sheet.
          Align(
            alignment: Alignment.bottomCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 1, end: 0),
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) =>
                  Transform.translate(offset: Offset(0, 400 * t), child: child),
              child: Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(6.w, 1.2.h, 6.w, 2.5.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 11.w,
                          height: 0.6.h,
                          decoration: BoxDecoration(
                            color: const Color(0xFFDFE1E5),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        // Header
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'rest_time'.tr(context),
                              style: TextStyle(
                                fontSize: 15.sp,
                                fontWeight: FontWeight.w900,
                                color: const Color(0xFF0D0D0F),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => _showRestDurationPicker(context),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 3.w,
                                  vertical: 0.7.h,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEEF0F3),
                                  borderRadius: BorderRadius.circular(2.5.w),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.edit_outlined,
                                      size: 14.sp,
                                      color: const Color(0xFF8A8A90),
                                    ),
                                    SizedBox(width: 1.5.w),
                                    Text(
                                      'edit_text'.tr(context),
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF8A8A90),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 1.6.h),
                        // Ring
                        SizedBox(
                          width: 44.w,
                          height: 44.w,
                          child: CustomPaint(
                            painter: _RestRingPainter(
                              progress: progress,
                              color: ringColor,
                            ),
                            // The numeral alone, optically centred.
                            //
                            // The "Rest remaining" caption under it said what
                            // the header two lines above already says ("REST
                            // TIME") and what a counting-down clock inside a
                            // draining ring could not possibly be mistaken for.
                            // It also pushed the numeral off centre: a Column
                            // centres the PAIR, so the number sat high inside
                            // a ring that is perfectly symmetrical.
                            child: Center(
                              child: Text(
                                _fmtRest(_restSeconds),
                                style: TextStyle(
                                  fontSize: 34.sp,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1,
                                  height: 1,
                                  color: const Color(0xFF0D0D0F),
                                  // Tabular figures so the digits keep their
                                  // own column widths — without it the whole
                                  // number shifts sideways every time a 1
                                  // ticks past.
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                                // Forced strut: Tajawal ships no Latin digits,
                                // so the numeral comes from a fallback face
                                // whose own line metrics would otherwise
                                // decide where it sits.
                                strutStyle: StrutStyle(
                                  fontSize: 34.sp,
                                  height: 1,
                                  forceStrutHeight: true,
                                  leadingDistribution:
                                      TextLeadingDistribution.even,
                                ),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        Text.rich(
                          TextSpan(
                            text: L.t('Great set — ', 'جولة ممتازة — '),
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF0D0D0F),
                            ),
                            children: [
                              TextSpan(
                                text: L.t('rest & get ready', 'استرِح واستعد'),
                                style: const TextStyle(
                                  color: Color(0xFF34C759),
                                ),
                              ),
                              TextSpan(
                                text: L.t(' for the next.', ' للتالية.'),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 1.8.h),
                        // Next-set card
                        Container(
                          padding: EdgeInsets.all(3.w),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF0F3),
                            borderRadius: BorderRadius.circular(4.5.w),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 11.w,
                                height: 11.w,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFFD9DCE1),
                                      Color(0xFFC3C7CD),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(3.w),
                                ),
                                child: Icon(
                                  Icons.fitness_center_rounded,
                                  color: Colors.white,
                                  size: 18.sp,
                                ),
                              ),
                              SizedBox(width: 3.w),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      L.t('Next', 'التالية'),
                                      style: TextStyle(
                                        fontSize: 11.sp,
                                        fontWeight: FontWeight.w800,
                                        color: const Color(0xFF8A8A90),
                                      ),
                                    ),
                                    SizedBox(height: 0.2.h),
                                    Text(
                                      nextTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13.5.sp,
                                        fontWeight: FontWeight.w900,
                                        color: const Color(0xFF0D0D0F),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (nextBadge.isNotEmpty) ...[
                                SizedBox(width: 2.w),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 2.6.w,
                                    vertical: 0.7.h,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(2.5.w),
                                    border: Border.all(
                                      color: const Color(0xFFE7E9ED),
                                    ),
                                  ),
                                  child: Text(
                                    nextBadge,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w900,
                                      color: const Color(0xFF0D0D0F),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        // Adjust row
                        Row(
                          children: [
                            Expanded(
                              child: _restAdjustBtn(
                                L.t('−15s', '−١٥ث'),
                                () => _adjustRestSeconds(-15),
                              ),
                            ),
                            SizedBox(width: 2.5.w),
                            Expanded(
                              child: _restAdjustBtn(
                                L.t('+15s', '+١٥ث'),
                                () => _adjustRestSeconds(15),
                              ),
                            ),
                            SizedBox(width: 2.5.w),
                            Expanded(
                              child: _restAdjustBtn(
                                'skip_rest'.tr(context),
                                _skipCurrentSet,
                                muted: true,
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 1.4.h),
                        // Primary CTA
                        GestureDetector(
                          onTap: _closeRestTimer,
                          child: Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(vertical: 1.9.h),
                            decoration: BoxDecoration(
                              color: kBrandOrange,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 20.sp,
                                ),
                                SizedBox(width: 1.5.w),
                                Text(
                                  L.t('Start next set', 'ابدأ الجولة التالية'),
                                  style: TextStyle(
                                    fontSize: 15.5.sp,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtRest(int s) {
    final m = s ~/ 60;
    final x = s % 60;
    return '$m:${x.toString().padLeft(2, '0')}';
  }

  Widget _restAdjustBtn(String text, VoidCallback onTap, {bool muted = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.4.h),
        decoration: BoxDecoration(
          color: const Color(0xFFEEF0F3),
          borderRadius: BorderRadius.circular(3.5.w),
        ),
        alignment: Alignment.center,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w800,
            color: muted ? const Color(0xFF8A8A90) : const Color(0xFF0D0D0F),
          ),
        ),
      ),
    );
  }
}

// Countdown ring for the rest sheet — grey track + a rounded arc that empties
// as time runs down; the arc color is passed in (green, red under 10s).
class _RestRingPainter extends CustomPainter {
  final double progress; // 1.0 = full time remaining, 0.0 = done
  final Color color;

  _RestRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    const twoPi = 6.283185307179586;
    const startAngle = -1.5707963267948966; // -90° (top)
    final stroke = size.width * 0.075;
    final radius = (size.width - stroke) / 2;
    final center = Offset(size.width / 2, size.height / 2);

    final track = Paint()
      ..color = const Color(0xFFEEF0F3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius, track);

    if (progress <= 0) return;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      progress * twoPi,
      false,
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant _RestRingPainter old) =>
      old.progress != progress || old.color != color;
}
