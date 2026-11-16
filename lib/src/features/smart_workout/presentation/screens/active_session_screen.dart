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
import '../../../../core/widgets/app_icon.dart';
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
import '../../../user/data/user_repository.dart';
import '../../models/exercise_meta.dart' show kJointActions;
import '../../models/routine_model.dart';
import '../../providers/active_session_timer_provider.dart';
import '../../providers/exercise_history_provider.dart';
import '../../providers/exercise_media_provider.dart';
import '../../providers/exercise_meta_provider.dart';
import '../../providers/exercise_prefs_provider.dart';
import '../../providers/gym_training_provider.dart';
import '../../providers/health_screen_provider.dart';
import '../../providers/intro_week_provider.dart';
import '../../providers/routines_provider.dart';
import '../../providers/split_setup_provider.dart';
import '../../providers/workout_history_provider.dart';
import '../../services/ai_training_text.dart' show whyFallback;
import '../../services/exercise_alternatives.dart';
import '../../services/intro_week.dart';
import '../../services/progression_engine.dart';
import '../../services/readiness.dart';
import '../../services/return_guide.dart';
import '../../services/session_draft.dart';
import '../../services/warm_up.dart';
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

part 'active_session_screen/session_actions.dart';
part 'active_session_screen/sets_rest_and_finish.dart';
part 'active_session_screen/completed_overlay.dart';
part 'active_session_screen/top_bar_and_tools.dart';
part 'active_session_screen/exercise_section.dart';
part 'active_session_screen/exercise_tools.dart';
part 'active_session_screen/focus_panel.dart';
part 'active_session_screen/rest_overlay.dart';
part 'active_session_screen/coach_decision.dart';
part 'active_session_screen/session_draft_io.dart';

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
  /// [setState] for the extensions in active_session_screen/: it is
  /// @protected, so only this class may call it directly.
  void _rebuild(VoidCallback fn) => setState(fn);

  /// The rest each exercise's plan prescribes; 90 s when it has none.
  static Map<int, int> _planRests(List<RoutineExercise> exercises) => {
        for (int i = 0; i < exercises.length; i++)
          i: exercises[i].restTime > 0 ? exercises[i].restTime : 90,
      };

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

  /// The session's identity and timing (session_draft.dart): the id it is
  /// saved under, kept through a restore so it is never saved twice; when it
  /// first started; and the times it was away (background or closed).
  late String _sessionId = SessionDraft.newSessionId(_startedAt);
  DateTime _startedAt = DateTime.now();
  List<Map<String, String>> _pauses = const [];
  DateTime? _awaySince;
  String? _draftOwner;

  // Exercise indices for which the coach has already been pinged about a skip
  // this session — so skipping several sets of the same exercise sends the
  // coach only ONE notification (no flooding).
  final Set<int> _coachSkipNotified = {};

  // Per-exercise rest duration in seconds: the plan's own rest for the
  // exercise (heavy lifts longer, isolation shorter), 90 s when it has none.
  late Map<int, int> _restDurations;

  /// «قرار الكوتش» per exercise (progression_engine.dart): what the starting
  /// weight does and why — shown under the exercise, saved with the log.
  final Map<int, ProgressionDecision> _decisions = {};

  /// In-session advice already given or turned down: an exercise index
  /// (weight advice, once per exercise) or "exercise:set" (more rest).
  final Set<String> _advised = {};

  /// Exercises stopped or eased for pain in the set check — ticked in the
  /// after-workout pain question.
  final Set<String> _painStopped = {};

  /// The pain follow-up answer per exercise index, after a session with pain
  /// on it: 'none' | 'mild' | 'worse' (saved as the log's painCheck).
  final Map<int, String> _painCheck = {};

  /// The warm-up card per exercise index: 'done' | 'skipped' once answered
  /// (saved as the log's warmUp — never counted as work sets).
  final Map<int, String> _warmUp = {};

  /// Today's readiness answer, summarised for the session log:
  /// {verdict, choice}. Null when not asked (or skipped).
  Map<String, dynamic>? _readinessLog;

  /// When the last set was logged, and of which exercise — the real rest.
  DateTime? _lastSetAt;
  int? _lastSetEx;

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
    // session of the same exercise, and let «قرار الكوتش» decide whether it
    // moves (_prefillFromHistory). Safe in initState. The session log loads
    // on its own stream: when it lands, the weights are worked out again
    // (never over a number the player typed).
    Future.microtask(() {
      void prefillAll() {
        final history = ref.read(exerciseHistoryProvider).asData?.value;
        if (history == null || !mounted) return;
        for (int i = 0; i < _exercises.length; i++) {
          _prefillFromHistory(i, history);
        }
        setState(() {});
      }

      ref.listenManual(exerciseHistoryProvider, (_, _) => prefillAll(),
          fireImmediately: true);
      ref.listenManual(workoutHistoryProvider, (before, now) {
        // Only the first load matters here; later changes are this
        // session's own save.
        if ((before == null || before.isEmpty) && now.isNotEmpty) {
          prefillAll();
        }
      });
    });

    // Each exercise's rest is the plan's (it was always 90 s here, whatever
    // the plan said: a heavy squat and a curl rested the same).
    _restDurations = _planRests(_exercises);

    // Initialize sets
    _exerciseSets = {};
    for (int i = 0; i < _exercises.length; i++) {
      _exerciseSets[i] = _newSets(_exercises[i]);
    }

    if (!widget.isViewOnly && !widget.practice) {
      // The sets already logged in this routine, if the app was closed
      // mid-session (session_draft.dart), then today's readiness — asked
      // once a day per routine, so a restored session isn't asked again.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _restoreDraft();
        if (mounted) unawaited(_askReadiness());
      });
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

  /// This session is in the player's intro week (intro_week.dart): their own
  /// plan, and brand new to it. Decided once, when the session starts: the
  /// session is saved before its exercise records, and the last intro
  /// session would otherwise no longer count as one by the time they are.
  late final bool _introSession = !_isCoachSession &&
      widget.routine.id.startsWith('gen_') &&
      ref.read(introWeekProvider).active;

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

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      // The app may not come back (killed in the background): keep the sets.
      _awaySince ??= DateTime.now();
      _saveDraft();
      ref.read(activeSessionTimerProvider.notifier).pause();
    } else if (state == AppLifecycleState.resumed) {
      // The time away is a pause, kept apart from the session's own time.
      if (_awaySince case final from?) {
        _awaySince = null;
        _pauses = SessionDraft.withPause(_pauses, from, DateTime.now());
      }
      ref.read(activeSessionTimerProvider.notifier).resume();
    }
  }

  /// The AI tracking session doc ([ActiveSessionScreen.aiTrackingDay]).
  Future<String?>? _aiSessionId;

  /// What the session that just ended achieved («بطاقة إنجاز»).
  List<Achievement> _achievements = const [];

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
}

/// Pre-fills one exercise's sets from its last session: weight × reps as
/// "previous", and a +2.5 kg suggestion when last time hit the target.
/// "8-12" → 12, "10" → 10, "30-45 sec" → null.
int? _repsTop(String reps) {
  final m = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(reps);
  if (m == null) return null;
  return int.tryParse(m.group(2) ?? m.group(1)!);
}

/// "8-12" → 8, "10" → 10, "30-45 sec" → null.
int? _repsBottom(String reps) {
  final m = RegExp(r'^\s*(\d+)\s*(?:-\s*(\d+))?\s*$').firstMatch(reps);
  if (m == null) return null;
  return int.tryParse(m.group(1)!);
}

/// The rest after a set, on a hairline between the rows (Bevel): this
/// exercise's rest time, or — under the set resting now — the live
/// countdown in navy. Tap it to set the time, or to raise the rest sheet.
/// Exercise names are often Latin ("Hammer Strength …") on an Arabic
/// screen. Laid out RTL, a Latin name was cut from the wrong end
/// ("…Bench Pr"), so a name takes the direction of its first letter.
TextDirection? _dirOf(String s) {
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

/// The heaviest set done in a logged exercise entry: (kg, reps).
(double, int)? _bestSet(Map<String, dynamic>? entry) {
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

/// What goes in the log: 0–4, or null for "not answered" / "not sure".
int? _rirOf(Map<String, dynamic> set) {
  final v = set['rir'];
  return v is int && v >= 0 ? v : null;
}

String _rirLabel(Object? v) {
  if (v is! int) return '—';
  if (v < 0) return '?';
  return v >= 4 ? '4+' : '$v';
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
