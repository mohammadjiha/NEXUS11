import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/services/ad_manager.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../../core/utils/image_decode.dart';
import '../../../../core/widgets/celebration_burst.dart';
import '../../../achievements/models/achievement.dart';
import '../../../achievements/presentation/achievement_card_screen.dart';
import '../../../ai_tracking/data/ai_tracking_repository.dart';
import '../../../app_tour/tour_spotlight.dart';
import '../../../auth/data/auth_repository.dart';
import '../../../gamification/services/trophy_service.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../../machines/data/machines_repository.dart';
import '../../../machines/presentation/machine_exercise_screen.dart';
import '../../../machines/presentation/machine_profile_screen.dart';
import '../../../machines/presentation/machine_scan_screen.dart';
import '../../../machines/services/machine_matching.dart';
import '../../../spotter/spotter_widgets.dart';
import '../../models/exercise_meta.dart' show kJointActions;
import '../../models/routine_model.dart';
import '../../providers/active_session_timer_provider.dart';
import '../../providers/exercise_history_provider.dart';
import '../../providers/exercise_media_provider.dart';
import '../../providers/exercise_meta_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/gym_training_provider.dart';
import '../../providers/intro_week_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/ai_training_text.dart' show whyFallback;
import '../../services/exercise_alternatives.dart';
import '../../services/intro_week.dart';
import '../../services/readiness.dart';
import '../../services/workout_plan_engine.dart';
import '../../utils/workout_labels.dart';
import '../widgets/ai_text_sheet.dart';
import '../widgets/exercise_swap_sheet.dart';
import '../widgets/exercise_video_sheet.dart';
import '../widgets/machine_info_sheet.dart';
import '../widgets/not_for_me_sheet.dart';
import '../widgets/plan_suggestions_panel.dart'
    show muscleLabel, muscleReliefProvider, relievedSets;
import '../widgets/plate_calculator_sheet.dart';
import '../widgets/quick_check_sheets.dart';

class ActiveSessionScreen extends ConsumerStatefulWidget {
  final RoutineModel routine;
  final bool isViewOnly;
  final String? scheduledDay;
  final String source;

  /// NEXUS Scan: the machine a stand-alone workout was started from —
  /// {id, name, exercise}; that exercise is logged on it.
  final Map<String, String>? startMachine;

  /// The tour's hands-on step (tour_practice.dart): the same screen on a
  /// practice exercise, where the player logs one set with a coach mark on
  /// it. Nothing is saved, no one is told, no readiness check and no
  /// session timer. Pops true when they go on, false to end the tour.
  final bool practice;

  /// Set when the workout comes from the AI tracking page's AI plan
  /// ('MON'..'SUN'): the same session as any other, and it is also saved
  /// under aiTracking (what that page shows and its next analysis reads).
  /// Leaving goes back to that page, not to the dashboard.
  final String? aiTrackingDay;
  const ActiveSessionScreen({
    super.key,
    required this.routine,
    this.isViewOnly = false,
    this.scheduledDay,
    this.source = 'self',
    this.startMachine,
    this.practice = false,
    this.aiTrackingDay,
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

  /// This session's exercises. Starts as the routine's, and changes when the
  /// player swaps one mid-session — the log, the history and the post-session
  /// rating all follow what was actually done.
  late List<RoutineExercise> _exercises;

  /// Exercises (by index) whose muscle is on an approved lighter week —
  /// they start with about a third fewer sets (muscleReliefProvider).
  final Set<int> _relieved = {};

  /// «جاهز اليوم؟» said tired and the player took the lighter session:
  /// one set fewer, one more in reserve (already in [_exercises]) and no
  /// weight increase today (_prefillFromHistory).
  bool _lightToday = false;

  /// NEXUS Scan: the machine each exercise (by index) is done on — logged
  /// with it, so the next time on the same machine compares like with like.
  final Map<int, ({String id, String name})> _machineOf = {};

  /// Exercises put in through a machine scan, and the plan's one they
  /// replaced — the coach sees both.
  final Map<int, String> _insteadOf = {};

  bool _isResting = false;
  int _restSeconds = 90;

  /// The rest sheet was pulled down (or the dim area tapped): the timer keeps
  /// counting in a strip above the finish bar, so the player can look at the
  /// workout. Tapping the strip brings the sheet back. Only what is shown
  /// changes — the rest itself ends exactly as before.
  bool _restMinimized = false;

  /// How far the rest sheet is being dragged down right now.
  double _restDrag = 0;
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

  /// The saved session's id — the post-session rating is attached to it.
  Future<String?>? _savedSessionId;
  int? _pendingSetIndex;

  /// A set the player chose «عدّل» on: it takes the big panel instead of
  /// the next set to do, until it is logged or «خلص التعديل».
  ({int ex, int set})? _editing;

  /// [ActiveSessionScreen.practice]: the first set's row (the coach mark
  /// lights it), and whether they logged it.
  final _practiceRow = GlobalKey(debugLabel: 'practiceSet');
  bool _practiceLogged = false;

  @override
  void initState() {
    super.initState();
    _exercises = List.of(widget.routine.exercises);
    final start = widget.startMachine;
    if (start != null && (start['id'] ?? '').isNotEmpty) {
      final i = _exercises.indexWhere((e) => e.name == start['exercise']);
      if (i >= 0) _machineOf[i] = (id: start['id']!, name: start['name'] ?? '');
    }
    _applyMuscleRelief();
    WidgetsBinding.instance.addObserver(this);
    // Never interrupt an active workout with a fullscreen ad.
    if (!widget.isViewOnly) {
      AdManager().adsSuppressed = true;
    }
    // Grab the notifier now, while the element is still mounted, so dispose()
    // can stop the timer without touching `ref`.
    _sessionTimer = ref.read(activeSessionTimerProvider.notifier);
    if (!widget.isViewOnly && !widget.practice) {
      Future.microtask(() => _sessionTimer?.start());
    }

    // Carry LAST week's numbers forward: pre-fill weight + reps from the last
    // session of the same exercise, and if it hit target, suggest a small
    // progressive bump (+2.5kg). Safe in initState.
    Future.microtask(() {
      ref.listenManual(exerciseHistoryProvider, (_, historyAsync) {
        historyAsync.whenData((history) {
          for (int i = 0; i < _exercises.length; i++) {
            _prefillFromHistory(i, history);
          }
          if (mounted) setState(() {});
        });
      }, fireImmediately: true);
    });

    // Initialize per-exercise rest durations to 90 s
    _restDurations = {
      for (int i = 0; i < _exercises.length; i++) i: 90,
    };

    // Initialize sets
    _exerciseSets = {};
    for (int i = 0; i < _exercises.length; i++) {
      _exerciseSets[i] = _newSets(_exercises[i]);
    }

    if (!widget.isViewOnly && !widget.practice) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _askReadiness());
    }
    if (widget.practice) {
      // The coach mark holds every touch but the set's, scrolling too: bring
      // the set into view first.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = _practiceRow.currentContext;
        if (row != null) {
          Scrollable.ensureVisible(row,
              alignment: 0.3, duration: const Duration(milliseconds: 300));
        }
      });
    }
  }

  /// «جاهز اليوم؟» (readiness.dart) — before the first set, once per workout
  /// a day (a session reopened the same day isn't asked again), skippable.
  /// Tired → the lighter session, or rest today. Pain → today's movements
  /// that load the sore area are out, the own plan rests it for two weeks,
  /// and the coach is told.
  Future<void> _askReadiness() async {
    if (!mounted) return;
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
    ref.read(splitSetupDataProvider.notifier).saveReadiness({
      ...r.toJson(),
      'routine': widget.routine.id,
      'choice': out.choice.name,
    });
    if (r.pain) unawaited(_painBeforeSession(r.painRegion));
    if (out.choice == ReadinessChoice.rest) {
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
    setState(() {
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
      _restDurations = {for (int i = 0; i < _exercises.length; i++) i: 90};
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

  /// This session is in the player's intro week (intro_week.dart): their own
  /// plan, and brand new to it. Decided once, when the session starts: the
  /// session is saved before its exercise records, and the last intro
  /// session would otherwise no longer count as one by the time they are.
  late final bool _introSession = !_isCoachSession &&
      widget.routine.id.startsWith('gen_') &&
      ref.read(introWeekProvider).active;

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
      _notifyCoachOfSwap(old.shownName, cleanExerciseName(picked.name),
          reason: choice.reason);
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
      await FirebaseFirestore.instance
          .collection('users')
          .doc(coachUid)
          .collection('notifications')
          .add({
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
    } catch (_) {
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

  /// Pre-fills one exercise's sets from its last session: weight × reps as
  /// "previous", and a +2.5 kg suggestion when last time hit the target.
  /// "8-12" → 12, "10" → 10, "30-45 sec" → null.
  static int? _repsTop(String reps) {
    final m = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(reps);
    if (m == null) return null;
    return int.tryParse(m.group(2) ?? m.group(1)!);
  }

  /// "8-12" → 8, "10" → 10, "30-45 sec" → null.
  static int? _repsBottom(String reps) {
    final m = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(reps);
    if (m == null) return null;
    return int.tryParse(m.group(1)!);
  }

  void _prefillFromHistory(int i, Map<String, PersonalRecord> history) {
    final ex = _exercises[i];
    final rec = history[ex.name];
    final lastWeight = rec?.lastWeight ?? 0.0;
    final lastReps = rec?.lastReps ?? 0;
    // Progressive overload: bump only when last time was fully done.
    // The bump is one usual step in the lifter's unit: 2.5 kg or 5 lb.
    //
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
    final reached = rec?.lastReachedTarget ?? false;
    // The app's own plan: around an injury, back from one or from a break,
    // or in a new rep range (a strength block), the plan's own rules decide
    // the weight — the same ones its screens show (conditionWeight). Before
    // this, the session always went one step up after a full session, and
    // a "no increase" or "70 %" never reached the bar.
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
    // The lighter session (readiness check): never more than last time.
    final light = _lightToday && !firstTime && lastWeight > 0;
    final planned = firstTime
        ? (intro ? introStartWeight(ex.weight, equipment, step) : ex.weight)
        : condition ??
            calibrated ??
            (reached ? lastWeight + step : lastWeight);
    final suggestedWeight =
        light && planned > lastWeight ? lastWeight : planned;
    // Reps to aim for: after a weight change, the bottom of the range; at
    // the same weight, one more than last time (up to the top).
    final bottom = _repsBottom(ex.reps);
    final top = _repsTop(ex.reps);
    final weightMoved = light
        ? suggestedWeight != lastWeight
        : condition != null
        ? condition != lastWeight
        : calibrated != null
            ? calibrated != lastWeight
            : reached;
    final targetReps = lastReps <= 0
        ? 0
        : light && !weightMoved
            ? lastReps
            : weightMoved
            ? (bottom ?? lastReps)
            : (top == null
                ? lastReps
                : (lastReps + 1 > top ? top : lastReps + 1));
    for (var set in _exerciseSets[i]!) {
      if (set['prevLoaded'] != true) {
        set['prevLoaded'] = true;
        // "prev" shows last session's actual weight × reps. Kept as numbers
        // (kg) and drawn in the current unit, so the kg|lb switch redraws it.
        set['prevKg'] = lastWeight;
        set['prevReps'] = lastReps;
        set['prev'] = lastWeight == 0.0 ? '-' : 'kg';
        if ((set['kgCtrl'] as TextEditingController).text == '0' &&
            suggestedWeight > 0) {
          (set['kgCtrl'] as TextEditingController).text =
              _unit.show(suggestedWeight);
        }
        if (targetReps > 0) {
          (set['repsCtrl'] as TextEditingController).text = '$targetReps';
        }
      }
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
      }
    });
    super.dispose();
  }

  void _nextExercise() {
    if (_currentExerciseIndex < _exercises.length - 1) {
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
      _restMinimized = false;
      _restDrag = 0;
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
    setState(() {
      _isResting = false;
      _restMinimized = false;
      _restDrag = 0;
    });
  }

  void _minimizeRest() => setState(() {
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
    setState(() {
      sets[setIdx]['done'] = asDone;
      sets[setIdx]['skipped'] = !asDone;
    });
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
      setState(() {
        _exerciseSets[_currentExerciseIndex]![setIdx]['done'] = true;
        _practiceLogged = true;
        _editing = null;
      });
      return;
    }
    _finalizePendingSet(asDone: true);
    setState(() {
      _editing = null;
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
    setState(() {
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
      if (_currentExerciseIndex < _exercises.length - 1) {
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
    // A set still waiting on its rest decision was physically performed —
    // count it as done rather than dropping it.
    _finalizePendingSet(asDone: true);
    final now = DateTime.now();

    // Build exercises log — always include all exercises & all sets (skipped or done)
    final List<Map<String, dynamic>> exercisesLog = [];
    for (int i = 0; i < _exercises.length; i++) {
      final ex = _exercises[i];
      final sets = _exerciseSets[i]!;
      final logSets = [];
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
    _savedSessionId = ref.read(workoutHistoryProvider.notifier).addSession(session);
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
      final reachedTarget =
          doneCount == sets.length && sets.isNotEmpty && allAtTop;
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
    // functions/index.js); this only plays the animation when it pays.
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

  /// The AI tracking session doc ([ActiveSessionScreen.aiTrackingDay]).
  Future<String?>? _aiSessionId;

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

  /// What the session that just ended achieved («بطاقة إنجاز»).
  List<Achievement> _achievements = const [];

  void _showWorkoutCompletedOverlay(BuildContext context) {
    // Everything the two buttons do, in one place — the close icon and the
    // primary button were running identical five-line bodies.
    // The player's answer to "how was it?" (1 easy … 4 too hard, null = not
    // answered) and any exercise that hurt. Sent when they leave the dialog,
    // whichever way they leave it.
    int? rating;
    final pain = <String>{};
    var painOpen = false;
    // Where it hurt (a PainRegion id), asked only on the player's own plan.
    String? painRegion;

    void leave(BuildContext ctx) {
      final saved = _savedSessionId;
      if (saved != null) {
        final r = rating;
        final p = pain.toList();
        saved.then((id) {
          if (id != null) {
            ref
                .read(workoutHistoryProvider.notifier)
                .saveFeedback(id, rating: r, painExercises: p);
          }
        });
      }
      // The player's own plan: an exercise that hurt leaves it (the next
      // best one takes its place), and the sore area is rested for two
      // weeks. A coach's plan stays the coach's call — they are told.
      final uid = ref.read(authStateProvider).asData?.value?.uid;
      if (!_isCoachSession && uid != null && pain.isNotEmpty) {
        final prefs = ref.read(exercisePrefsRepositoryProvider);
        final region = painRegion ?? '';
        for (final name in pain) {
          unawaited(prefs
              .exclude(uid, name, reason: ExcludeReason.pain, region: region)
              .catchError((Object _) {}));
        }
        if (region.isNotEmpty) {
          unawaited(prefs.avoidRegion(uid, region).catchError((Object _) {}));
        }
      }
      Navigator.pop(ctx);
      if (widget.aiTrackingDay != null) {
        _reviewAiTrackingSession(rating, pain.toList());
        // Back to the AI tracking page it was started from.
        Navigator.of(context).pop();
      } else {
        context.go('/dashboard');
      }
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
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.all(6.w),
        child: SingleChildScrollView(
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
                      color: Hp.fill,
                      shape: BoxShape.circle,
                    ),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      color: Hp.inkSoft,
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
                          ? Hp.good.withValues(alpha: 0.12)
                          : Hp.orange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: 15.w,
                      height: 15.w,
                      decoration: BoxDecoration(
                        color:
                            isComplete ? Hp.good : Hp.orange,
                        shape: BoxShape.circle,
                      ),
                      child: AppGlyph(
                        isComplete
                            ? PhosphorIconsDuotone.check
                            : PhosphorIconsDuotone.bookmarkSimple,
                        color: isComplete ? Colors.white : Hp.onOrange,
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
                  color: Hp.ink,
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
                  color: Hp.muted,
                  height: 1.5,
                ),
              ),
              SizedBox(height: 2.6.h),

              // Sets logged, as a figure rather than only inside a sentence.
              Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.8.h),
                decoration: BoxDecoration(
                  color: Hp.fill,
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
                          color: Hp.ink,
                          letterSpacing: -0.8,
                        ),
                        children: [
                          TextSpan(
                            text: ' / $_totalSets',
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w700,
                              color: Hp.muted,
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
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: 2.4.h),

              // ── How was it? ───────────────────────────────────────────
              // One tap, skippable. It is what lets the plan adapt: easy
              // sessions suggest more, too-hard ones suggest less.
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  L.t('How was this workout?', 'كيف كان التمرين؟'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                  ),
                ),
              ),
              SizedBox(height: 1.h),
              Row(
                children: [
                  for (final o in <(int, String, String)>[
                    (1, L.t('Easy', 'سهل'), '😌'),
                    (2, L.t('Just right', 'مناسب'), '👍'),
                    (3, L.t('Hard', 'صعب'), '😤'),
                    (4, L.t('Too hard', 'صعب كثير'), '🥵'),
                  ]) ...[
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setDialog(
                          () => rating = rating == o.$1 ? null : o.$1,
                        ),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          padding: EdgeInsets.symmetric(vertical: 1.h),
                          decoration: BoxDecoration(
                            color: rating == o.$1 ? Hp.ink : Hp.fill,
                            borderRadius: BorderRadius.circular(3.w),
                          ),
                          child: Column(
                            children: [
                              AppGlyph.emoji(o.$3, size: 18.sp, onDark: rating == o.$1),
                              SizedBox(height: 0.3.h),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  o.$2,
                                  style: TextStyle(
                                    fontSize: 11.5.sp,
                                    fontWeight: FontWeight.w800,
                                    color: rating == o.$1
                                        ? Colors.white
                                        : Hp.inkSoft,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (o.$1 != 4) SizedBox(width: 1.6.w),
                  ],
                ],
              ),
              SizedBox(height: 1.4.h),

              // ── Pain ─────────────────────────────────────────────────────
              // Not a diagnosis. It tells the coach, and keeps the automatic
              // suggestions away from that exercise.
              GestureDetector(
                onTap: () => setDialog(() => painOpen = !painOpen),
                child: Row(
                  children: [
                    AppGlyph(
                      painOpen
                          ? PhosphorIconsDuotone.caretUp
                          : PhosphorIconsDuotone.bandaids,
                      size: 16.sp,
                      color: pain.isEmpty ? Hp.muted : Hp.danger,
                    ),
                    SizedBox(width: 1.6.w),
                    Expanded(
                      child: Text(
                        pain.isEmpty
                            ? L.t('Felt pain in an exercise?',
                                'حسّيت بألم بتمرين؟')
                            : L.t('Pain in ${pain.length} exercise(s)',
                                'ألم بـ ${pain.length} تمرين'),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                          color: pain.isEmpty ? Hp.muted : Hp.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (painOpen) ...[
                SizedBox(height: 1.h),
                Wrap(
                  spacing: 1.6.w,
                  runSpacing: 0.8.h,
                  children: [
                    for (final ex in _exercises)
                      GestureDetector(
                        onTap: () => setDialog(() {
                          if (!pain.remove(ex.name)) pain.add(ex.name);
                        }),
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 2.8.w,
                            vertical: 0.7.h,
                          ),
                          decoration: BoxDecoration(
                            color: pain.contains(ex.name)
                                ? Hp.dangerBg
                                : Hp.fill,
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: pain.contains(ex.name)
                                  ? Hp.danger
                                  : Colors.transparent,
                            ),
                          ),
                          child: Text(
                            ex.shownName,
                            style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: pain.contains(ex.name)
                                  ? Hp.danger
                                  : Hp.inkSoft,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                // Own plan: where did it hurt? Picking an area also rests
                // the movements that load it for two weeks.
                if (!_isCoachSession && pain.isNotEmpty) ...[
                  SizedBox(height: 1.2.h),
                  Text(
                    L.t('Where did it hurt?', 'وين حسّيت الألم؟'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  SizedBox(height: 0.8.h),
                  Wrap(
                    spacing: 1.6.w,
                    runSpacing: 0.8.h,
                    children: [
                      for (final r in [
                        ...kPainRegions.map((x) => (x.id, L.t(x.en, x.ar))),
                        ('', L.t('Not sure', 'مش متأكد')),
                      ])
                        GestureDetector(
                          onTap: () => setDialog(() => painRegion =
                              (painRegion ?? '-') == r.$1 ? null : r.$1),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 2.8.w,
                              vertical: 0.7.h,
                            ),
                            decoration: BoxDecoration(
                              color: painRegion == r.$1 ? Hp.ink : Hp.fill,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              r.$2,
                              style: TextStyle(
                                fontSize: 12.sp,
                                fontWeight: FontWeight.w700,
                                color: painRegion == r.$1
                                    ? Colors.white
                                    : Hp.inkSoft,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                SizedBox(height: 0.8.h),
                Text(
                  _isCoachSession
                      ? L.t(
                          'Your coach will be told. If the pain is sharp or lasts, see a doctor.',
                          'رح يوصل لمدربك. إذا الألم قوي أو مستمر راجع طبيب.',
                        )
                      : L.t(
                          'We\'ll take it out of your plan and put the next best exercise in its place. If you pick the area, we keep its exercises out for 2 weeks. You can bring them back in Settings. If the pain is sharp or lasts, see a doctor.',
                          'رح نشيله من خطتك ونحط بداله أقرب تمرين. وإذا اخترت المنطقة، منبعّد تماريّنها أسبوعين. بترجّعهم من الإعدادات. إذا الألم قوي أو مستمر راجع طبيب.',
                        ),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                    height: 1.4,
                  ),
                ),
              ],
              SizedBox(height: 2.4.h),

              // «بطاقة إنجاز» — a PR or a workout milestone in this session.
              if (_achievements.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(3.5.w),
                  decoration: BoxDecoration(
                    color: Hp.orangeBg,
                    borderRadius: BorderRadius.circular(4.w),
                  ),
                  child: Column(
                    children: [
                      AppGlyph.emoji(_achievements.first.emoji, size: 26),
                      SizedBox(height: 0.6.h),
                      Text(
                        _achievements.first.headline(ar: L.isAr),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                        ),
                      ),
                      SizedBox(height: 1.h),
                      OutlinedButton.icon(
                        onPressed: () =>
                            openAchievementCard(ctx, _achievements.first),
                        icon: const AppGlyph(PhosphorIconsDuotone.export),
                        label: Text(
                          L.t('Make an achievement card',
                              'أنشئ بطاقة إنجاز'),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Hp.orangeText,
                          side: const BorderSide(color: Hp.orangeText),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 1.6.h),
              ],

              SizedBox(
                width: double.infinity,
                height: 6.5.h,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Hp.orange,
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
                      color: Hp.onOrange,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider);
    // exerciseHistoryProvider is now watched via listenManual in initState —
    // mutations happen outside build() to avoid side-effects during rendering.
    final currentEx = _exercises[_currentExerciseIndex];
    final currentSets = _exerciseSets[_currentExerciseIndex]!;

    return Scaffold(
      // The player's ice ground: the white exercise card needs something
      // that is not itself to sit on.
      backgroundColor: Hp.ground,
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
                      color: Hp.orange.withValues(alpha: 0.12),
                      child: Row(
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.info,
                            color: Hp.warn,
                            size: 16.sp,
                          ),
                          SizedBox(width: 2.w),
                          Expanded(
                            child: Text(
                              '${'scheduled_for'.tr(context)}${widget.scheduledDay ?? 'future_text'.tr(context)}${'view_only_mode'.tr(context)}',
                              style: TextStyle(
                                fontSize: 14.sp,
                                fontWeight: FontWeight.w600,
                                color: Hp.warn,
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
                          _buildExerciseStrip(),
                          _buildExerciseSection(currentEx, currentSets),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // The floating "now" pill and the round log button.
          if (!widget.isViewOnly && !widget.practice)
            PositionedDirectional(
              bottom: 0,
              start: 0,
              end: 0,
              child: _buildFinishBar(context),
            ),

          // Rest Overlay (pulled down → the pill in the finish bar instead)
          if (_isResting && !_restMinimized) _buildRestOverlay(context),

          if (widget.practice) Positioned.fill(child: _buildPracticeCoach()),
        ],
      ),
    );
  }

  /// [ActiveSessionScreen.practice]: the coach mark on the first set, then
  /// "that's it" and on with the tour.
  Widget _buildPracticeCoach() {
    if (!_practiceLogged) {
      return TourSpotlight(
        key: const ValueKey('practice-log'),
        target: _practiceRow,
        title: L.t('Log your first set', 'سجّل أول جولة'),
        body: L.t(
          'Set the weight and the reps you did, then tap «Log the set». It is a practice — nothing is saved.',
          'حدّد الوزن والعدّات اللي عملتها، وبعدين اضغط «سجّل الجولة». هاي تجربة — ما رح ينحفظ شي.'),
        onSkip: () => context.pop(false),
      );
    }
    return TourSpotlight(
      key: const ValueKey('practice-done'),
      target: _practiceRow,
      targetTappable: false,
      title: L.t('That\'s how you log a set', 'هيك بتسجّل كل جولة'),
      body: L.t(
        'In a real workout the rest timer starts by itself after each set, and «Not for me» swaps an exercise that doesn\'t suit you.',
        'بالتمرين الحقيقي، بعد كل جولة مؤقت الراحة بيشتغل لحاله، و«ما بناسبني» بيبدّل أي تمرين ما بناسبك.'),
      action: FilledButton(
        onPressed: () => context.pop(true),
        style: FilledButton.styleFrom(backgroundColor: Hp.orange),
        child: Text(L.t('Continue the tour', 'كمّل الجولة'),
            style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w900,
                color: Hp.onOrange)),
      ),
    );
  }

  // ── Presentation helpers ──────────────────────────────────────────────────

  // Names on screen come from RoutineExercise.shownName: the coach's label
  // when there is one, otherwise the library name without its
  // "Video Exercise Guide" suffix. Lookups still use the stored name.

  /// Latin digits come from a fallback face (Tajawal ships none), so every
  /// numeral that has to sit dead-centre in a box forces its own strut.
  StrutStyle _numStrut(double size) => StrutStyle(
    fontSize: size,
    height: 1.0,
    leading: 0,
    forceStrutHeight: true,
    leadingDistribution: TextLeadingDistribution.even,
  );

  Widget _statChip({
    required DuoIcon icon,
    required String text,
    required Color fg,
    required Color bg,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(icon, size: 13.sp, color: fg),
          SizedBox(width: 1.2.w),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  // ── Top bar ───────────────────────────────────────────────────────────────

  /// The live header, after Bevel: the session clock big at the start — the
  /// one number a player glances at all session long — with what we train
  /// under it, and «إنهاء» and ⋯ at the end.
  ///
  /// Pause moved here from the bottom bar: into ⋯, and onto the clock
  /// itself, which goes grey with a pause mark while stopped.
  Widget _buildTopBar(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    final live = !widget.isViewOnly && !widget.practice;
    final category = localizeWorkoutLabel(widget.routine.category, lang);
    final name = localizeWorkoutLabel(widget.routine.routineName, lang);
    return Padding(
      padding: EdgeInsets.fromLTRB(4.4.w, 1.h, 4.4.w, 0.4.h),
      child: Row(
        children: [
          // arrow_back_rounded mirrors itself under RTL.
          _circleButton(
            icon: PhosphorIconsDuotone.arrowLeft,
            label: L.t('Back', 'رجوع'),
            onTap: () => context.pop(),
          ),
          SizedBox(width: 3.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Consumer(
                  builder: (context, ref, _) {
                    final time = ref.watch(formattedTimeProvider);
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: live ? _togglePause : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            time,
                            textDirection: TextDirection.ltr,
                            strutStyle: _numStrut(27.sp),
                            style: TextStyle(
                              fontSize: 27.sp,
                              fontWeight: FontWeight.w900,
                              color: _isPaused ? Hp.muted : Hp.ink,
                              height: 1.0,
                              letterSpacing: -0.8,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          SizedBox(width: 2.w),
                          // Orange dot while running, a pause mark stopped.
                          if (_isPaused)
                            AppGlyph(
                              PhosphorIconsDuotone.pauseCircle,
                              size: 17.sp,
                              color: Hp.muted,
                            )
                          else
                            Container(
                              width: 2.2.w,
                              height: 2.2.w,
                              decoration: BoxDecoration(
                                color: Hp.orange,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Hp.orange.withValues(alpha: 0.6),
                                    blurRadius: 8,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
                SizedBox(height: 0.5.h),
                Text(
                  _isPaused
                      ? L.t('Paused · tap the clock to resume',
                          'متوقف · اضغط الساعة لتكمل')
                      : category == name
                      ? category
                      : '$category · $name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: _isPaused ? Hp.orangeText : Hp.muted,
                  ),
                ),
              ],
            ),
          ),
          if (live) ...[
            SizedBox(width: 2.w),
            // Soft, not solid: ending is not the thing to do next.
            GestureDetector(
              onTap: () => _confirmFinish(context),
              child: Container(
                height: 11.w,
                padding: EdgeInsets.symmetric(horizontal: 4.4.w),
                decoration: BoxDecoration(
                  color: Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: Hp.orange.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  'finish'.tr(context),
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.orangeText,
                  ),
                ),
              ),
            ),
          ],
          SizedBox(width: 2.w),
          _sessionMenu(context),
        ],
      ),
    );
  }

  /// White circle for the top bar's controls.
  Widget _circleButton({
    required DuoIcon icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 11.w,
          height: 11.w,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: Hp.cardShadow,
          ),
          child: AppGlyph(icon, size: 16.sp, color: Hp.ink),
        ),
      ),
    );
  }

  void _togglePause() {
    setState(() => _isPaused = !_isPaused);
    if (_isPaused) {
      ref.read(activeSessionTimerProvider.notifier).pause();
    } else {
      ref.read(activeSessionTimerProvider.notifier).resume();
    }
  }

  /// ⋯ — the session menu: pause, kg | lb, this exercise's rest, the plate
  /// calculator and «why this exercise». Every entry calls what the screen
  /// already had; they used to be spread over the sets card and the panel.
  Widget _sessionMenu(BuildContext context) {
    final live = !widget.isViewOnly && !widget.practice;
    final rest = _restDurations[_currentExerciseIndex] ?? 90;

    PopupMenuItem<String> item(
      String value,
      DuoIcon icon,
      String label, {
      Widget? trailing,
    }) {
      return PopupMenuItem<String>(
        value: value,
        height: 6.h,
        child: Row(
          children: [
            AppGlyph(icon, size: 17.sp, color: Hp.ink),
            SizedBox(width: 3.w),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      );
    }

    // kg | lb with the one in use filled, like the old switch.
    Widget unitBadge() {
      Widget seg(WeightUnit u) => Container(
        padding: EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.4.h),
        decoration: BoxDecoration(
          color: _unit == u ? Hp.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          u.label,
          style: TextStyle(
            fontSize: 12.sp,
            fontWeight: FontWeight.w800,
            color: _unit == u ? Colors.white : Hp.muted,
          ),
        ),
      );
      return Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          children: [seg(WeightUnit.kg), seg(WeightUnit.lb)],
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: L.t('More', 'المزيد'),
      color: Colors.white,
      elevation: 12,
      shadowColor: Hp.ink.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5.w)),
      position: PopupMenuPosition.under,
      onSelected: (v) {
        switch (v) {
          case 'pause':
            _togglePause();
          case 'unit':
            // The same path as the kg | lb switch: convert what is typed,
            // then flip the unit.
            final from = _unit;
            final to = from == WeightUnit.kg ? WeightUnit.lb : WeightUnit.kg;
            _convertAllFields(from, to);
            ref.read(weightUnitProvider.notifier).set(to);
          case 'rest':
            _showRestDurationPicker(context);
          case 'plates':
            PlateCalculatorSheet.show(context);
          case 'why':
            _showWhy();
        }
      },
      itemBuilder: (context) => [
        if (live)
          item(
            'pause',
            _isPaused ? PhosphorIconsDuotone.play : PhosphorIconsDuotone.pause,
            _isPaused
                ? L.t('Resume workout', 'كمّل التمرين')
                : L.t('Pause workout', 'إيقاف مؤقت للتمرين'),
          ),
        item(
          'unit',
          PhosphorIconsDuotone.scales,
          L.t('Unit', 'الوحدة'),
          trailing: unitBadge(),
        ),
        if (live)
          item(
            'rest',
            PhosphorIconsDuotone.timer,
            '${L.t('Rest time', 'وقت الراحة')} · \u2066${_fmtRest(rest)}\u2069',
          ),
        if (!widget.practice)
          item(
            'plates',
            PhosphorIconsDuotone.calculator,
            L.t('Plates', 'حاسبة الأوزان'),
          ),
        item(
          'why',
          PhosphorIconsDuotone.question,
          L.t('Why this exercise?', 'ليش هاد التمرين؟'),
        ),
      ],
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: Hp.cardShadow,
        ),
        child: AppGlyph(PhosphorIconsDuotone.dotsThree, size: 18.sp, color: Hp.ink),
      ),
    );
  }

  // ── Exercise strip ────────────────────────────────────────────────────────

  /// Where this exercise sits in the session: which of how many, one
  /// segment per exercise (done, now, to come) and the arrows between them.
  /// It used to sit at the bottom of the photo card.
  Widget _buildExerciseStrip() {
    final count = _exercises.length;

    Widget arrow(DuoIcon icon, String label, VoidCallback onTap) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: Hp.cardShadow,
          ),
          child: AppGlyph(icon, size: 17.sp, color: Hp.inkSoft),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(4.4.w, 1.4.h, 4.4.w, 1.4.h),
      child: Row(
        children: [
          Text(
            // Isolated, or "1 / 7" reads "7 / 1".
            '\u2066${_currentExerciseIndex + 1} / $count\u2069',
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              color: Hp.muted,
            ),
          ),
          SizedBox(width: 2.6.w),
          Expanded(
            child: Row(
              children: List.generate(count, (index) {
                Color color = Hp.line;
                if (index < _currentExerciseIndex) color = Hp.good;
                if (index == _currentExerciseIndex) color = Hp.orange;
                return Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                );
              }),
            ),
          ),
          SizedBox(width: 2.6.w),
          // chevron_left/right mirror under RTL on their own.
          arrow(
            PhosphorIconsDuotone.caretLeft,
            L.t('Previous exercise', 'التمرين السابق'),
            _prevExercise,
          ),
          SizedBox(width: 1.6.w),
          arrow(
            PhosphorIconsDuotone.caretRight,
            L.t('Next exercise', 'التمرين التالي'),
            _nextExercise,
          ),
        ],
      ),
    );
  }

  // ── Tools ─────────────────────────────────────────────────────────────────

  /// What the player may reach for on this exercise, in one row inside the
  /// card: watch the form, the club's machine info, a spot, NEXUS Scan,
  /// «not for me». Scrolls sideways rather than wrapping.
  Widget _buildToolsRow() {
    final current = _exercises[_currentExerciseIndex];
    final info = visibleMachineInfo(ref, current);
    final machine = _machineOf[_currentExerciseIndex];

    Widget tool(
      DuoIcon icon,
      String label,
      VoidCallback onTap, {
      bool lit = false,
      bool primary = false,
    }) {
      final fg = primary
          ? Hp.onOrange
          : lit
          ? Hp.orangeText
          : Hp.inkSoft;
      return GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.85.h),
          decoration: BoxDecoration(
            color: primary
                ? Hp.orange
                : lit
                ? Hp.orangeBg
                : Colors.white,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: primary
                  ? Hp.orange
                  : lit
                  ? Hp.orange.withValues(alpha: 0.4)
                  : Hp.line,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppGlyph(icon, size: 14.sp, color: fg),
              SizedBox(width: 1.2.w),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 30.w),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // Always offered: the sheet works from the exercise name, not
          // from whichever image happened to render.
          tool(
            PhosphorIconsDuotone.play,
            L.t('Watch form', 'شاهد الأداء'),
            () => _watchForm(current.name),
            primary: true,
          ),
          // «معلومات الجهاز»: only when the coach wrote some for this club.
          // A dialog over the session, so the timer and the logged sets are
          // untouched.
          if (info != null) ...[
            SizedBox(width: 1.8.w),
            MachineInfoChip(info: info, exerciseName: current.shownName),
          ],
          if (!widget.isViewOnly) ...[
            SizedBox(width: 1.8.w),
            // «حدا يسنّدني؟» — ask for a spot on this exercise.
            tool(
              PhosphorIconsDuotone.hand,
              L.t('Spot me', 'سنّدني'),
              _askForSpot,
            ),
            SizedBox(width: 1.8.w),
            // NEXUS Scan: which machine this is done on, named once scanned.
            tool(
              PhosphorIconsDuotone.scan,
              machine?.name ?? 'Scan',
              _scanMachine,
              lit: machine != null,
            ),
            SizedBox(width: 1.8.w),
            tool(
              PhosphorIconsDuotone.arrowsLeftRight,
              L.t('Not for me', 'ما بناسبني'),
              _swapCurrentExercise,
            ),
          ],
        ],
      ),
    );
  }

  // ── Sets ──────────────────────────────────────────────────────────────────

  /// The exercise as one card, after Bevel's: a small picture and the name
  /// up top, the tools, then the sets as a table — set · weight · reps ·
  /// a round button — with the rest on a hairline between the rows. The set
  /// being done opens in its own row instead of a separate panel above, so
  /// it no longer shows twice.
  Widget _buildExerciseSection(
    RoutineExercise ex,
    List<Map<String, dynamic>> sets,
  ) {
    // The set the big button will log next — first one that is neither done,
    // skipped nor resting. The same rule as _logNextSet; read here only to
    // open that row.
    int activeIdx = -1;
    for (var i = 0; i < sets.length; i++) {
      final s = sets[i];
      final resting =
          _pendingExerciseIndex == _currentExerciseIndex &&
          _pendingSetIndex == i;
      if (s['done'] != true && s['skipped'] != true && !resting) {
        activeIdx = i;
        break;
      }
    }

    // The set in the open row: the one tapped, else the next to do.
    int? focusIdx;
    final editing = _editing;
    if (editing != null &&
        editing.ex == _currentExerciseIndex &&
        editing.set < sets.length) {
      focusIdx = editing.set;
    } else if (activeIdx >= 0) {
      focusIdx = activeIdx;
    }

    final doneCount = sets.where((s) => s['done'] == true).length;
    // Volume in kg (decimals count — 82.5 used to read as 0), shown in the
    // chosen unit.
    double volKg = 0;
    for (final s in sets) {
      if (s['done'] == true) {
        final r =
            int.tryParse((s['repsCtrl'] as TextEditingController).text) ?? 0;
        volKg += r * _unit.parseToKg((s['kgCtrl'] as TextEditingController).text);
      }
    }
    final vol = _unit.show(volKg);
    final rest = _restDurations[_currentExerciseIndex] ?? 90;

    final rows = <Widget>[];
    for (var i = 0; i < sets.length; i++) {
      rows.add(
        i == focusIdx && !widget.isViewOnly
            ? _buildFocusPanel(ex, sets, i)
            : _buildSetRow(sets, i),
      );
      rows.add(_restDivider(i, rest));
    }

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6.w),
          boxShadow: Hp.cardShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(3.4.w, 1.8.h, 3.4.w, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildExerciseHeader(ex, sets.length, doneCount, vol, rest),
                  SizedBox(height: 1.4.h),
                  _buildToolsRow(),
                  // A coach-reviewed safety note for this exercise.
                  if (_safetyNote() case final note?) ...[
                    SizedBox(height: 1.2.h),
                    Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: 3.w, vertical: 1.h),
                      decoration: BoxDecoration(
                        color: Hp.warnBg,
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AppGlyph(PhosphorIconsDuotone.shield,
                              size: 15.sp, color: Hp.warn),
                          SizedBox(width: 2.w),
                          Expanded(
                            child: Text(
                              note,
                              style: TextStyle(
                                fontSize: 12.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.inkSoft,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: 1.8.h),
                  _setsHeader(),
                  SizedBox(height: 0.8.h),
                  ...rows,
                  // Every set is in: what is left is the next exercise.
                  if (focusIdx == null && !widget.isViewOnly)
                    _buildFocusPanel(ex, sets, null),
                ],
              ),
            ),
            SizedBox(height: 1.h),
            // «ليش هاد التمرين؟» | «+ إضافة جولة», split by a hairline.
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Hp.line)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _cardFooterButton(
                        PhosphorIconsDuotone.question,
                        L.t('Why this exercise?', 'ليش هاد التمرين؟'),
                        Hp.blueText,
                        _showWhy,
                      ),
                    ),
                    if (!widget.isViewOnly) ...[
                      const VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: Hp.line,
                      ),
                      Expanded(
                        child: _cardFooterButton(
                          PhosphorIconsDuotone.plus,
                          'add_set'.tr(context),
                          Hp.orangeText,
                          () => _addSet(sets),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Picture · name · the target · this exercise's rest.
  ///
  /// The picture was a photo card filling half the screen; now it is a
  /// thumbnail that still opens the form video. It comes from
  /// exerciseHeroProvider: the local muscle-group picture first, YouTube's
  /// thumbnail only if that asset is missing.
  Widget _buildExerciseHeader(
    RoutineExercise ex,
    int setCount,
    int doneCount,
    String vol,
    int rest,
  ) {
    return Consumer(
      builder: (context, ref, _) {
        final hero = ref.watch(exerciseHeroProvider(ex.name));
        return Row(
          children: [
            GestureDetector(
              onTap: () => _watchForm(ex.name),
              child: SizedBox(
                width: 14.w,
                height: 14.w,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3.6.w),
                        child: ColoredBox(
                          color: Hp.fill,
                          child: Image.asset(
                            hero.assetPath,
                            fit: BoxFit.cover,
                            cacheWidth: 300,
                            errorBuilder: (c, e, st) {
                              final url = hero.thumbnailUrl;
                              if (url == null) {
                                return AppGlyph(
                                  PhosphorIconsDuotone.barbell,
                                  color: Hp.faint,
                                  size: 18.sp,
                                );
                              }
                              return Image(
                                image: netImage(url, cacheWidth: 300),
                                fit: BoxFit.cover,
                                errorBuilder: (c, e, st) =>
                                    const SizedBox.shrink(),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      bottom: 0.8.w,
                      end: 0.8.w,
                      child: Container(
                        width: 5.w,
                        height: 5.w,
                        decoration: BoxDecoration(
                          color: Hp.orange,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                        child: AppGlyph(
                          PhosphorIconsDuotone.play,
                          size: 11.sp,
                          color: Hp.onOrange,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: 3.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The gentle rehab exercise an injury puts first
                  // (WorkoutPlanEngine.withRehab): say how to do it.
                  if (ex.note == WorkoutPlanEngine.rehabNote)
                    Text(
                      L.t('Rehab · slow, controlled, no pain',
                          'تأهيل · ببطء وتحكّم وبدون ألم'),
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w800,
                        color: Hp.warn,
                      ),
                    ),
                  Text(
                    ex.shownName,
                    textDirection: _dirOf(ex.shownName),
                    textAlign: _startAlign(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.5.sp,
                      fontWeight: FontWeight.w900,
                      color: Hp.ink,
                      letterSpacing: -0.2,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 0.3.h),
                  // The prescription as a target, the effort to aim for,
                  // and once a set is in, what is banked.
                  Text.rich(
                    TextSpan(
                      text: L.t('Target ', 'الهدف '),
                      children: [
                        TextSpan(
                          // Isolated: "3 × 8-12" is a Latin run inside an
                          // Arabic line, and bidi would reorder it.
                          text: '\u2066${ex.sets} × ${ex.reps}\u2069',
                          style: const TextStyle(
                            color: Hp.ink,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        TextSpan(
                          text: L.t(
                            '  ·  leave ${_targetRir(_currentExerciseIndex)}',
                            '  ·  خلّي ${_targetRir(_currentExerciseIndex)}',
                          ),
                        ),
                        if (doneCount > 0) ...[
                          const TextSpan(text: '  ·  '),
                          TextSpan(
                            // Isolated, or "1 / 3" reads "3 / 1".
                            text: '✓ \u2066$doneCount / $setCount\u2069',
                            style: const TextStyle(color: Hp.goodText),
                          ),
                          TextSpan(
                            text: '  ·  \u2066$vol\u2069 ${_unitWord()}',
                          ),
                        ],
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.muted,
                    ),
                  ),
                  if (_relieved.contains(_currentExerciseIndex)) ...[
                    SizedBox(height: 0.6.h),
                    _statChip(
                      icon: PhosphorIconsDuotone.flowerLotus,
                      text: L.t('Lighter week', 'أسبوع أخف'),
                      fg: Hp.warn,
                      bg: Hp.warnBg,
                    ),
                  ],
                ],
              ),
            ),
            // This exercise's rest — Bevel's stopwatch button.
            if (!widget.isViewOnly && !widget.practice) ...[
              SizedBox(width: 2.w),
              GestureDetector(
                onTap: () => _showRestDurationPicker(context),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: EdgeInsets.symmetric(horizontal: 2.8.w),
                  decoration: BoxDecoration(
                    color: Hp.fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppGlyph(PhosphorIconsDuotone.timer,
                          size: 14.sp, color: Hp.inkSoft),
                      SizedBox(width: 1.2.w),
                      Text(
                        _fmtRest(rest),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// SET · WEIGHT · REPS over the table's columns.
  Widget _setsHeader() {
    final style = TextStyle(
      fontSize: 11.sp,
      fontWeight: FontWeight.w800,
      color: Hp.muted,
      letterSpacing: 0.3,
    );
    return Row(
      children: [
        SizedBox(
          width: 9.w,
          child: Text(L.t('Set', 'جولة'),
              textAlign: TextAlign.center, style: style),
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(
            '${L.t('Weight', 'الوزن')} · ${_unitWord()}',
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
        SizedBox(width: 2.w),
        Expanded(
          child: Text(L.t('Reps', 'العدّات'),
              textAlign: TextAlign.center, style: style),
        ),
        SizedBox(width: 2.w),
        SizedBox(width: 10.w),
      ],
    );
  }

  String _unitWord() =>
      _unit == WeightUnit.kg ? L.t('kg', 'كغ') : 'lb';

  /// The rest after a set, on a hairline between the rows (Bevel): this
  /// exercise's rest time, or — under the set resting now — the live
  /// countdown in navy. Tap it to set the time, or to raise the rest sheet.
  /// Exercise names are often Latin ("Hammer Strength …") on an Arabic
  /// screen. Laid out RTL, a Latin name was cut from the wrong end
  /// ("…Bench Pr"), so a name takes the direction of its first letter.
  static TextDirection? _dirOf(String s) {
    for (final r in s.runes) {
      if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) {
        return TextDirection.rtl;
      }
      if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) {
        return TextDirection.ltr;
      }
    }
    return null;
  }

  /// The screen's start edge as a fixed side, for text whose own direction
  /// may differ from the screen's.
  TextAlign _startAlign() => Directionality.of(context) == TextDirection.rtl
      ? TextAlign.right
      : TextAlign.left;

  Widget _restDivider(int idx, int rest) {
    final live = _isResting &&
        _pendingExerciseIndex == _currentExerciseIndex &&
        _pendingSetIndex == idx;
    final canTap = !widget.isViewOnly && !widget.practice;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 0.2.h),
      child: Row(
        children: [
          const Expanded(child: Divider(height: 1, color: Hp.line)),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: !canTap
                ? null
                : live
                ? () => setState(() => _restMinimized = false)
                : () => _showRestDurationPicker(context),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: EdgeInsets.symmetric(horizontal: 2.w, vertical: 8),
              padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.4.h),
              decoration: BoxDecoration(
                color: live ? Hp.ink : Colors.white,
                borderRadius: BorderRadius.circular(2.6.w),
                border: Border.all(
                  color: live ? Hp.ink : Hp.line,
                  width: 1.5,
                ),
              ),
              child: Text(
                _fmtRest(live ? _restSeconds : rest),
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w900,
                  color: live ? Colors.white : Hp.inkSoft,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const Expanded(child: Divider(height: 1, color: Hp.line)),
        ],
      ),
    );
  }

  Widget _cardFooterButton(
    DuoIcon icon,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 1.7.h, horizontal: 2.w),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(icon, size: 15.sp, color: color),
            SizedBox(width: 1.4.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5.sp,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The bottom, after Bevel: a floating "now" pill. Pause and «إنهاء»
  /// moved up to the top bar.
  Widget _buildFinishBar(BuildContext context) {
    final total = _totalSets;
    final completed = _completedSets;
    final progress = total == 0 ? 0.0 : completed / total;

    return Container(
      // The page fades into the ground behind the pill instead of being cut
      // off by a sheet.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.4, 1.0],
          colors: [
            Hp.ground.withValues(alpha: 0),
            Hp.ground.withValues(alpha: 0.94),
            Hp.ground,
          ],
        ),
      ),
      // SafeArea keeps the bar above the phone's gesture / navigation bar so
      // the log button is never tucked under the system bar.
      child: SafeArea(
        top: false,
        minimum: EdgeInsets.only(bottom: 1.5.h),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: 4.4.w,
            end: 4.4.w,
            top: 3.h,
          ),
          // The pill alone: the open row's orange button is the one way
          // to log a set. A second orange ✓ here made two primaries on one
          // screen and hid the last row behind it.
          child: _buildNowPill(context, completed, total, progress),
        ),
      ),
    );
  }

  /// Bevel's "now playing" pill. Outside a rest: the exercise up next —
  /// routine.exercises[current + 1], tap to go there with _nextExercise —
  /// or, on the last one, this one. With the rest sheet pulled down: navy,
  /// the countdown, tap to raise the sheet again. The session's progress
  /// runs along the bottom either way.
  Widget _buildNowPill(
    BuildContext context,
    int completed,
    int total,
    double progress,
  ) {
    final resting = _isResting && _restMinimized;
    final next = _currentExerciseIndex + 1;
    final showNext = !_isResting && next < _exercises.length;
    final pct = (progress * 100).round();

    final String kicker;
    final String title;
    final String? tag;
    final VoidCallback? onTap;
    if (resting) {
      kicker = 'rest_time'.tr(context);
      title = _fmtRest(_restSeconds);
      tag = L.t('Show', 'افتح');
      onTap = () => setState(() => _restMinimized = false);
    } else if (showNext) {
      final ex = _exercises[next];
      kicker = L.t('Up next', 'التالي');
      title = ex.shownName;
      tag = '${ex.sets} × ${ex.reps}';
      onTap = _nextExercise;
    } else {
      kicker = L.t('Now', 'هلّق');
      title = _exercises[_currentExerciseIndex].shownName;
      tag = null;
      onTap = null;
    }

    final muted = resting ? Hp.onHeroMuted : Hp.muted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: EdgeInsetsDirectional.fromSTEB(4.4.w, 1.2.h, 4.4.w, 1.3.h),
        decoration: BoxDecoration(
          color: resting ? Hp.ink : Colors.white,
          borderRadius: BorderRadius.circular(8.w),
          boxShadow: [
            BoxShadow(
              color: Hp.ink.withValues(alpha: 0.14),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (resting) ...[
                  AppGlyph(PhosphorIconsDuotone.timer, color: Hp.orange, size: 15.sp),
                  SizedBox(width: 1.4.w),
                ],
                Text(
                  kicker,
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w800,
                    color: muted,
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: Text(
                    title,
                    textDirection: resting ? null : _dirOf(title),
                    textAlign: _startAlign(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: resting ? 17.sp : 14.sp,
                      fontWeight: FontWeight.w900,
                      color: resting ? Colors.white : Hp.ink,
                      fontFeatures: resting
                          ? const [FontFeature.tabularFigures()]
                          : null,
                    ),
                  ),
                ),
                if (tag != null) ...[
                  SizedBox(width: 2.w),
                  Text(
                    tag,
                    textDirection: resting ? null : TextDirection.ltr,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w900,
                      color: resting ? Hp.orange : Hp.orangeText,
                    ),
                  ),
                ],
                if (resting)
                  AppGlyph(PhosphorIconsDuotone.caretUp,
                      color: Hp.orange, size: 17.sp)
                else if (showNext) ...[
                  SizedBox(width: 1.4.w),
                  // Mirrors itself under an RTL Directionality.
                  AppGlyph(PhosphorIconsDuotone.arrowRight, matchTextDirection: true, color: muted, size: 14.sp),
                ],
              ],
            ),
            SizedBox(height: 0.9.h),
            Row(
              children: [
                Text(
                  // Isolated, or "1 / 6" reads "6 / 1" in Arabic.
                  '\u2066$completed / $total\u2069',
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w900,
                    color: muted,
                  ),
                ),
                SizedBox(width: 2.4.w),
                Expanded(
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      color: resting
                          ? Colors.white.withValues(alpha: 0.12)
                          : Hp.fill,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    alignment: AlignmentDirectional.centerStart,
                    child: AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 350),
                      curve: Curves.easeOutCubic,
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: progress,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF8B85F0), Hp.orange],
                          ),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 2.4.w),
                Text(
                  '\u2066$pct%\u2069',
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w900,
                    color: resting ? Hp.orange : Hp.orangeText,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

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
    setState(() {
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
      if (mounted) setState(() {});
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

  /// The heaviest set done in a logged exercise entry: (kg, reps).
  static (double, int)? _bestSet(Map<String, dynamic>? entry) {
    (double, int)? best;
    for (final st in entry?['sets'] is List ? entry!['sets'] as List : const []) {
      if (st is! Map || st['skipped'] == true) continue;
      final kg = double.tryParse('${st['kg']}') ?? 0;
      final reps = int.tryParse('${st['reps']}') ?? 0;
      if (kg <= 0 || reps <= 0) continue;
      if (best == null || kg > best.$1) best = (kg, reps);
    }
    return best;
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
    } catch (_) {}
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
    setState(() => _machineOf[i] =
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
      setState(() {});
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

  /// What goes in the log: 0–4, or null for "not answered" / "not sure".
  static int? _rirOf(Map<String, dynamic> set) {
    final v = set['rir'];
    return v is int && v >= 0 ? v : null;
  }

  static String _rirLabel(Object? v) {
    if (v is! int) return '—';
    if (v < 0) return '?';
    return v >= 4 ? '4+' : '$v';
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
                  onTap: () => setState(() => set['rir'] = -1),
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
        onTap: () => setState(() => set['rir'] = v),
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
    setState(() {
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
              setState(() {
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
    setState(() {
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


  /// The open row: the set being done (or edited) where it sits in the
  /// table — big weight and reps with − and +, the button that logs it and
  /// starts the rest, and the plate calculator and «احذف» under it. With
  /// every set in, the same row offers the next exercise.
  Widget _buildFocusPanel(
    RoutineExercise ex,
    List<Map<String, dynamic>> sets,
    int? focusIdx,
  ) {
    final equipment =
        ref.read(exerciseByNameProvider(ex.name))?.equipmentRequired ?? '';

    final set = focusIdx == null ? null : sets[focusIdx];
    final isDone = set?['done'] == true;
    final canDelete = set != null &&
        !isDone &&
        sets.length > 1 &&
        !widget.practice;

    final title = set == null
        ? L.t('All sets logged', 'خلصت جولات هالتمرين')
        : '${L.t('Set', 'جولة')} ${focusIdx! + 1} ${L.t('of', 'من')} ${sets.length}';
    final state = set == null
        ? null
        : isDone
        ? L.t('editing', 'بتعدّلها')
        : set['skipped'] == true
        ? L.t('again', 'من جديد')
        : L.t('now', 'هلّق');

    final prevKg = (set?['prevKg'] as num?)?.toDouble() ?? 0;
    final prevReps = (set?['prevReps'] as num?)?.toInt() ?? 0;

    final hasNext = _currentExerciseIndex < _exercises.length - 1;
    final buttonText = set == null
        ? (hasNext
              ? L.t('Next exercise', 'التمرين التالي')
              : L.t('Finish workout', 'إنهاء التمرين'))
        : isDone
        ? L.t('Done editing', 'خلص التعديل')
        : widget.practice
        ? L.t('Log the set', 'سجّل الجولة')
        : L.t(
            'Log set ${focusIdx! + 1} & rest',
            'سجّل جولة ${focusIdx + 1} وابدأ الراحة',
          );
    final accent = isDone ? Hp.good : Hp.orange;

    return AnimatedContainer(
      key: widget.practice ? _practiceRow : null,
      duration: const Duration(milliseconds: 220),
      margin: EdgeInsets.only(top: set == null ? 0.4.h : 0),
      padding: EdgeInsets.all(2.8.w),
      decoration: BoxDecoration(
        color: isDone ? Hp.goodBg : Colors.white,
        borderRadius: BorderRadius.circular(5.w),
        border: Border.all(color: accent, width: 1.5),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 8.w,
                height: 8.w,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: set == null
                    ? AppGlyph(PhosphorIconsDuotone.check,
                        size: 15.sp, color: Hp.onOrange)
                    : Text(
                        '${focusIdx! + 1}',
                        strutStyle: _numStrut(13.sp),
                        style: TextStyle(
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w900,
                          height: 1.0,
                          leadingDistribution: TextLeadingDistribution.even,
                          color: isDone ? Colors.white : Hp.onOrange,
                        ),
                      ),
              ),
              SizedBox(width: 2.4.w),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: title,
                        style: TextStyle(
                          fontSize: 15.sp,
                          fontWeight: FontWeight.w900,
                          color: Hp.ink,
                        ),
                      ),
                      if (state != null)
                        TextSpan(
                          text: '  ·  $state',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: isDone ? Hp.goodText : Hp.orangeText,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (set != null) ...[
            SizedBox(height: 1.2.h),
            // Weight, then reps — the table's own order.
            Row(
              children: [
                Expanded(
                  child: _panelStepper(
                    label: '${L.t('Weight', 'الوزن')} · ${_unitWord()}',
                    ctrl: set['kgCtrl'] as TextEditingController,
                    prev: prevKg > 0 ? _unit.show(prevKg) : null,
                    decimal: true,
                    onStep: (dir) {
                      final c = set['kgCtrl'] as TextEditingController;
                      final kg = _unit.parseToKg(c.text) +
                          dir * _unit.stepKgFor(equipment);
                      c.text = _unit.show(kg < 0 ? 0 : kg);
                    },
                  ),
                ),
                SizedBox(width: 2.w),
                Expanded(
                  child: _panelStepper(
                    label: L.t('Reps', 'العدّات'),
                    ctrl: set['repsCtrl'] as TextEditingController,
                    prev: prevReps > 0 ? '$prevReps' : null,
                    onStep: (dir) {
                      final c = set['repsCtrl'] as TextEditingController;
                      final v = (int.tryParse(c.text.trim()) ?? 0) + dir;
                      c.text = '${v < 0 ? 0 : v}';
                    },
                  ),
                ),
              ],
            ),
          ],
          SizedBox(height: 1.2.h),
          GestureDetector(
            onTap: () {
              if (set == null) {
                _logNextSet();
              } else if (isDone) {
                setState(() => _editing = null);
              } else {
                _beginSetRest(focusIdx!);
              }
            },
            child: Container(
              height: 6.2.h,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(4.w),
                boxShadow: isDone ? null : Hp.orangeShadow,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppGlyph(
                    set == null
                        ? PhosphorIconsDuotone.arrowLeft
                        : PhosphorIconsDuotone.check,
                    matchTextDirection: set == null,
                    color: isDone ? Colors.white : Hp.onOrange,
                    size: 18.sp,
                  ),
                  SizedBox(width: 2.w),
                  Flexible(
                    child: Text(
                      buttonText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: isDone ? Colors.white : Hp.onOrange,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (set != null && !widget.practice) ...[
            SizedBox(height: 1.h),
            Row(
              children: [
                Expanded(
                  child: _panelTool(
                    PhosphorIconsDuotone.calculator,
                    L.t('Plates', 'حاسبة الأوزان'),
                    () => PlateCalculatorSheet.show(context),
                  ),
                ),
                if (canDelete) ...[
                  SizedBox(width: 2.w),
                  Expanded(
                    child: _panelTool(
                      PhosphorIconsDuotone.trash,
                      L.t('Delete set', 'احذف الجولة'),
                      () => _deleteSet(sets, focusIdx!),
                      color: Hp.danger,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A big number with − and + either side; it can still be typed. Last
  /// time's value under it.
  Widget _panelStepper({
    required String label,
    required TextEditingController ctrl,
    required String? prev,
    required void Function(int dir) onStep,
    bool decimal = false,
  }) {
    Widget btn(DuoIcon icon, int dir) => GestureDetector(
      onTap: () => setState(() => onStep(dir)),
      child: Container(
        width: 8.4.w,
        height: 8.4.w,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3.w),
          boxShadow: Hp.cardShadow,
        ),
        child: AppGlyph(icon, size: 17.sp, color: Hp.ink),
      ),
    );
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 1.6.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.ground,
        borderRadius: BorderRadius.circular(4.w),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5.sp,
              fontWeight: FontWeight.w800,
              color: Hp.muted,
            ),
          ),
          SizedBox(height: 0.4.h),
          Row(
            children: [
              btn(PhosphorIconsDuotone.minus, -1),
              SizedBox(width: 1.w),
              Expanded(
                child: TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: decimal,
                  ),
                  textAlign: TextAlign.center,
                  cursorColor: Hp.orange,
                  style: TextStyle(
                    fontSize: 22.sp,
                    fontWeight: FontWeight.w900,
                    color: Hp.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  // Every border and the fill spelled out: the app theme's
                  // inputDecorationTheme is a filled outlined box, which
                  // would draw a second box inside this one.
                  decoration: const InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 6),
                  ),
                ),
              ),
              SizedBox(width: 1.w),
              btn(PhosphorIconsDuotone.plus, 1),
            ],
          ),
          SizedBox(height: 0.3.h),
          Text(
            prev == null
                ? L.t('first time', 'أول مرة')
                : '${L.t('last', 'الماضي')} \u2066$prev\u2069',
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: FontWeight.w700,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  /// Plates · delete, under the open row's button.
  Widget _panelTool(
    DuoIcon icon,
    String label,
    VoidCallback onTap, {
    Color color = Hp.inkSoft,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 44),
        padding: EdgeInsets.symmetric(horizontal: 1.w),
        decoration: BoxDecoration(
          color: Hp.ground,
          borderRadius: BorderRadius.circular(3.4.w),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(icon, size: 15.sp, color: color),
            SizedBox(width: 1.4.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One set in the table (Bevel): its number, the weight and the reps, and
  /// a round button at the end — ▶ to open it, ✓ once done. Done turns the
  /// row green, a skipped set red, the set resting now orange. Tap a row to
  /// open it (what «عدّل» did); «احذف» lives in the open row.
  Widget _buildSetRow(List<Map<String, dynamic>> sets, int idx) {
    final set = sets[idx];
    final isDone = set['done'] == true;
    final isSkipped = set['skipped'] == true;
    final isPending =
        _pendingExerciseIndex == _currentExerciseIndex &&
        _pendingSetIndex == idx;
    final canAct = !widget.isViewOnly && !widget.practice;
    final kg = (set['kgCtrl'] as TextEditingController).text.trim();
    final reps = (set['repsCtrl'] as TextEditingController).text.trim();

    final Color? tint = isDone
        ? Hp.goodBg
        : isSkipped
        ? Hp.dangerBg
        : isPending
        ? Hp.orangeBg
        : null;
    final fg = isDone
        ? Hp.goodText
        : isSkipped
        ? Hp.danger
        : isPending
        ? Hp.orangeText
        : Hp.ink;

    Widget cell(String value, String unit) => Expanded(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        height: 5.2.h,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: tint ?? Colors.white,
          borderRadius: BorderRadius.circular(3.6.w),
          border: Border.all(color: tint ?? Hp.line, width: 1.5),
        ),
        child: Text.rich(
          TextSpan(
            text: '\u2066${value.isEmpty ? '0' : value}\u2069',
            style: TextStyle(
              fontSize: 16.sp,
              fontWeight: FontWeight.w900,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            children: [
              TextSpan(
                text: ' $unit',
                style: TextStyle(
                  fontSize: 11.sp,
                  fontWeight: FontWeight.w700,
                  color: tint == null ? Hp.muted : fg,
                ),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );

    final solid = isDone || isSkipped;
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canAct && !isPending
              ? () => setState(
                  () => _editing = (ex: _currentExerciseIndex, set: idx),
                )
              : null,
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 9.w,
                height: 9.w,
                decoration: BoxDecoration(
                  color: tint ?? Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: tint ?? Hp.line, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Text(
                  '${idx + 1}',
                  strutStyle: _numStrut(13.sp),
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w900,
                    height: 1.0,
                    leadingDistribution: TextLeadingDistribution.even,
                    color: fg,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              cell(kg, _unitWord()),
              SizedBox(width: 2.w),
              cell(reps, L.t('reps', 'عدّة')),
              SizedBox(width: 2.w),
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 10.w,
                height: 10.w,
                decoration: BoxDecoration(
                  color: isDone
                      ? Hp.good
                      : isSkipped
                      ? Hp.danger
                      : Colors.white,
                  shape: BoxShape.circle,
                  border: solid
                      ? null
                      : Border.all(
                          color: isPending ? Hp.orange : Hp.line,
                          width: 1.5,
                        ),
                ),
                child: AppGlyph(
                  isDone
                      ? PhosphorIconsDuotone.check
                      : isSkipped
                      ? PhosphorIconsDuotone.x
                      : isPending
                      ? PhosphorIconsDuotone.timer
                      : PhosphorIconsDuotone.play,
                  size: 17.sp,
                  color: solid
                      ? Colors.white
                      : isPending
                      ? Hp.orangeText
                      : Hp.ink,
                ),
              ),
            ],
          ),
        ),
        // How many more clean reps were left: asked on the rest screen,
        // and right here for as long as the player wants to change it.
        if ((isDone || isPending) && !widget.isViewOnly) ...[
          SizedBox(height: 0.9.h),
          _rirInline(
            set,
            target: _targetRir(_currentExerciseIndex),
            onUndo: canAct && isDone
                ? () => setState(() => set['done'] = false)
                : null,
          ),
        ],
      ],
    );
  }

  /// «خلّيت كم عدّة؟» under a done set: the question, «تراجع» when the set
  /// can be taken back, and the answers on their own full-width line so each
  /// is a real tap size. The coach's target is a soft orange fill; only the
  /// chosen answer is solid orange, so the hint never reads as a choice.
  Widget _rirInline(
    Map<String, dynamic> set, {
    required int target,
    VoidCallback? onUndo,
  }) {
    const values = [0, 1, 2, 3, 4, -1];
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                L.t('Reps left?', 'خلّيت كم عدّة؟'),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.muted,
                ),
              ),
            ),
            // In words: the mirrored undo arrow read as "redo" in Arabic.
            if (onUndo != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onUndo,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: EdgeInsets.symmetric(horizontal: 2.w),
                  alignment: Alignment.center,
                  child: Text(
                    L.t('Undo', 'تراجع'),
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.blueText,
                    ),
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: 0.5.h),
        Row(
          children: [
            for (final v in values) ...[
              Expanded(
                child: Semantics(
                  button: true,
                  selected: set['rir'] == v,
                  child: GestureDetector(
                    onTap: () => setState(() => set['rir'] = v),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: set['rir'] == v
                            ? Hp.orange
                            : v == target
                            ? Hp.orangeBg
                            : Colors.white,
                        borderRadius: BorderRadius.circular(3.w),
                        border: Border.all(
                          color: set['rir'] == v
                              ? Hp.orange
                              : v == target
                              ? Hp.orangeBg
                              : Hp.line,
                        ),
                      ),
                      child: Text(
                        v == -1 ? '؟' : _rirLabel(v),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w900,
                          color: set['rir'] == v
                              ? Hp.onOrange
                              : v == target
                              ? Hp.orangeText
                              : Hp.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (v != values.last) SizedBox(width: 1.4.w),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildRestOverlay(BuildContext context) {
    final duration = (_restDurations[_currentExerciseIndex] ?? 90);
    final total = duration > _restSeconds ? duration : _restSeconds;
    final progress = total > 0 ? (_restSeconds / total).clamp(0.0, 1.0) : 0.0;
    // Red under 10s is a warning, not an accent — it must stay distinct from
    // the brand colour, or "almost out of rest" stops reading as urgent.
    final ringColor = _restSeconds <= 10
        ? Hp.danger
        : Hp.orange;

    // Next set / next exercise (same logic as before).
    final currentSets = _exerciseSets[_currentExerciseIndex]!;
    final nextIdx = currentSets.indexWhere((s) => s['done'] != true);
    String nextTitle;
    String nextBadge;
    if (nextIdx != -1) {
      final ns = currentSets[nextIdx];
      final reps = (ns['repsCtrl'] as TextEditingController).text;
      final kg = (ns['kgCtrl'] as TextEditingController).text;
      nextTitle = _exercises[_currentExerciseIndex].shownName;
      // The "reps × kg" run is isolated: Latin digits and "×" inside an
      // Arabic line are otherwise reordered by bidi.
      nextBadge =
          '${L.t('Set ', 'جولة ')}${nextIdx + 1} · \u2066$reps × $kg\u2069 ${_unit.label}';
    } else if (_currentExerciseIndex < _exercises.length - 1) {
      nextTitle = _exercises[_currentExerciseIndex + 1].shownName;
      nextBadge = L.t('Next exercise', 'التمرين التالي');
    } else {
      nextTitle = 'workout_complete_exclamation'.tr(context);
      nextBadge = '';
    }

    // "Set 2 of 4 done · Bench Press" — which set this rest belongs to.
    String restSubtitle = '';
    final pExIdx = _pendingExerciseIndex;
    final pSetIdx = _pendingSetIndex;
    if (_pendingSet != null && pExIdx != null && pSetIdx != null) {
      final n = _exerciseSets[pExIdx]?.length ?? 0;
      restSubtitle = '${L.t('Set ${pSetIdx + 1} of $n done', 'جولة ${pSetIdx + 1} من $n خلصت')}'
          ' · ${_exercises[pExIdx].shownName}';
    }

    return Positioned.fill(
      child: Stack(
        children: [
          // Dim + blur over the workout behind. Tapping it lowers the sheet,
          // like any bottom sheet.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _minimizeRest,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  color: Hp.ink.withValues(alpha: 0.5),
                ),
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
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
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
              builder: (context, t, child) => Transform.translate(
                offset: Offset(0, 400 * t + _restDrag),
                child: child,
              ),
              // Pull it down to lower it (the timer keeps running in the
              // strip above the finish bar); let go early and it springs back.
              child: GestureDetector(
                onVerticalDragUpdate: (d) => setState(() {
                  _restDrag = (_restDrag + d.delta.dy).clamp(0.0, 600.0);
                }),
                onVerticalDragEnd: (d) {
                  if (_restDrag > 90 || (d.primaryVelocity ?? 0) > 700) {
                    _minimizeRest();
                  } else {
                    setState(() => _restDrag = 0);
                  }
                },
                child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: Hp.ink,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(32),
                  ),
                  border: Border(
                    top: BorderSide(
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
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
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        // Header: what this rest is for, and the duration
                        // picker as one round icon button.
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'rest_time'.tr(context),
                                    style: TextStyle(
                                      fontSize: 17.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (restSubtitle.isNotEmpty) ...[
                                    SizedBox(height: 0.2.h),
                                    Text(
                                      restSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.sp,
                                        fontWeight: FontWeight.w700,
                                        color: Hp.onHeroMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            SizedBox(width: 3.w),
                            Semantics(
                              button: true,
                              label: 'rest_duration_for_exercise'.tr(context),
                              child: GestureDetector(
                                onTap: () => _showRestDurationPicker(context),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.10),
                                    shape: BoxShape.circle,
                                  ),
                                  child: AppGlyph(
                                    PhosphorIconsDuotone.timer,
                                    size: 17.sp,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 2.h),
                        // Ring, with −15 / +15 on either side of it. The row
                        // is always laid out left-to-right so minus sits on
                        // the left and plus on the right, like a number line.
                        Row(
                          textDirection: TextDirection.ltr,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _restRoundBtn(
                              L.t('−15', '−١٥'),
                              L.t('Remove 15 seconds', 'نقّص ١٥ ثانية'),
                              () => _adjustRestSeconds(-15),
                            ),
                            SizedBox(
                              width: 48.w,
                              height: 48.w,
                              child: CustomPaint(
                                painter: _RestRingPainter(
                                  progress: progress,
                                  color: ringColor,
                                  track: Colors.white.withValues(alpha: 0.10),
                                ),
                                // The numeral stays dead centre in the ring;
                                // the "of 2:00" caption hangs below it on its
                                // own, so it never pushes the number up.
                                child: Stack(
                                  children: [
                                    Center(
                                      child: Text(
                                        _fmtRest(_restSeconds),
                                        style: TextStyle(
                                          fontSize: 38.sp,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -1,
                                          height: 1,
                                          color: Colors.white,
                                          // Tabular figures: the number does
                                          // not shift sideways as it ticks.
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                        // Forced strut: Tajawal ships no
                                        // Latin digits, so the fallback face's
                                        // own metrics must not place it.
                                        strutStyle: StrutStyle(
                                          fontSize: 38.sp,
                                          height: 1,
                                          forceStrutHeight: true,
                                          leadingDistribution:
                                              TextLeadingDistribution.even,
                                        ),
                                      ),
                                    ),
                                    Align(
                                      alignment: const Alignment(0, 0.5),
                                      child: Text(
                                        L.t('of ${_fmtRest(total)}',
                                            'من ${_fmtRest(total)}'),
                                        style: TextStyle(
                                          fontSize: 11.5.sp,
                                          fontWeight: FontWeight.w700,
                                          color: Hp.onHeroMuted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _restRoundBtn(
                              L.t('+15', '+١٥'),
                              L.t('Add 15 seconds', 'زيد ١٥ ثانية'),
                              () => _adjustRestSeconds(15),
                            ),
                          ],
                        ),
                        SizedBox(height: 2.h),
                        if (_pendingSet != null)
                          _restRirQuestion(_pendingSet!)
                        else
                        Text.rich(
                          TextSpan(
                            text: L.t('Great set — ', 'جولة ممتازة — '),
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                            children: [
                              TextSpan(
                                text: L.t('rest & get ready', 'استرِح واستعد'),
                                style: const TextStyle(
                                  color: Hp.goodOnHero,
                                ),
                              ),
                              TextSpan(
                                text: L.t(' for the next.', ' للتالية.'),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 1.6.h),
                        // Next-set card — outlined, so the answer card above
                        // stays the one filled block on the sheet.
                        Container(
                          padding: EdgeInsets.all(3.w),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(5.w),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.10),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 11.w,
                                height: 11.w,
                                decoration: BoxDecoration(
                                  color: Hp.orange.withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(3.5.w),
                                ),
                                child: AppGlyph(
                                  PhosphorIconsDuotone.barbell,
                                  color: const Color(0xFFC7C9FF),
                                  size: 17.sp,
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
                                        color: Hp.onHeroMuted,
                                      ),
                                    ),
                                    SizedBox(height: 0.2.h),
                                    Text(
                                      nextTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 14.sp,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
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
                                    color: Colors.white.withValues(alpha: 0.10),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    nextBadge,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(height: 2.h),
                        // Primary CTA
                        GestureDetector(
                          onTap: _closeRestTimer,
                          child: Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(vertical: 2.h),
                            decoration: BoxDecoration(
                              color: Hp.orange,
                              borderRadius: BorderRadius.circular(99),
                              boxShadow: Hp.orangeShadow,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppGlyph(
                                  PhosphorIconsDuotone.play,
                                  color: Hp.onOrange,
                                  size: 20.sp,
                                ),
                                SizedBox(width: 1.5.w),
                                Text(
                                  L.t('Start next set', 'ابدأ الجولة التالية'),
                                  style: TextStyle(
                                    fontSize: 16.5.sp,
                                    fontWeight: FontWeight.w900,
                                    color: Hp.onOrange,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Skip — a quiet text button: it marks the set red,
                        // so it should not look as inviting as the CTA.
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _skipCurrentSet,
                          child: Container(
                            height: 44,
                            alignment: Alignment.center,
                            child: Text(
                              L.t('Skip this set', 'تخطّي هالجولة'),
                              style: TextStyle(
                                fontSize: 13.5.sp,
                                fontWeight: FontWeight.w800,
                                color: Hp.onHeroMuted,
                              ),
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

  /// A round ±15 s button beside the rest ring.
  Widget _restRoundBtn(String text, String label, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 16.w,
          height: 16.w,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          alignment: Alignment.center,
          child: Text(
            text,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

// Countdown ring for the rest sheet — a faint track + a rounded arc that
// empties as time runs down, with a soft glow of its own colour under it; the
// arc colour is passed in (orange, red under 10s).
class _RestRingPainter extends CustomPainter {
  final double progress; // 1.0 = full time remaining, 0.0 = done
  final Color color;
  final Color track;

  _RestRingPainter({
    required this.progress,
    required this.color,
    this.track = Hp.fill,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const twoPi = 6.283185307179586;
    const startAngle = -1.5707963267948966; // -90° (top)
    final stroke = size.width * 0.075;
    final radius = (size.width - stroke) / 2;
    final center = Offset(size.width / 2, size.height / 2);

    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) return;
    final glow = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      progress * twoPi,
      false,
      glow,
    );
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
      old.progress != progress || old.color != color || old.track != track;
}
