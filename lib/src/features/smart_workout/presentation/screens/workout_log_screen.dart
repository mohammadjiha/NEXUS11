import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/design/app_glyph.dart';
import '../../../../core/design/home_palette.dart';
import '../../../../core/units/weight_unit.dart';
import '../../../coach/providers/coach_monitoring_provider.dart'
    show playerWorkoutHistoryProvider;
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../providers/workout_history_provider.dart';

/// "My Log" — the player's full workout history for the last 30 days, grouped
/// newest-first. Each session expands to show every exercise with its logged
/// sets (reps × weight). Read-only view over workoutHistoryProvider.
/// Which sessions the log is showing.
enum _LogFilter { all, coach, self }

class WorkoutLogScreen extends ConsumerStatefulWidget {
  /// Null: the signed-in player's own log. Set: that player's log, opened by
  /// their coach — every session ever logged (not only 30 days), from either
  /// plan, with how each felt, where it hurt, and what the plan asked for.
  final String? playerId;
  final String? playerName;

  const WorkoutLogScreen({super.key, this.playerId, this.playerName});

  @override
  ConsumerState<WorkoutLogScreen> createState() => _WorkoutLogScreenState();
}

class _WorkoutLogScreenState extends ConsumerState<WorkoutLogScreen> {
  /// Filtered, not split, and starting on "all".
  ///
  /// The week's pool list hides the other plan's sessions outright, because
  /// that list is about one plan's progress. This is the opposite: it is the
  /// record of what the player has actually done, and a record that quietly
  /// omits half the training is worse than no filter at all. So both are
  /// here by default and the player narrows it when they want to.
  ///
  /// The totals in the header follow the filter for the same reason the list
  /// does — four workouts above a list of two would be the header describing
  /// a different question than the one the player just asked.
  _LogFilter _filter = _LogFilter.all;

  /// How many cards are on screen. Grows as the player reaches the bottom.
  ///
  /// The list used to be a ListView with a children: list, which builds every
  /// card before the first one is painted — and each card is an ExpansionTile
  /// holding every exercise and every set of a session. Thirty of those built
  /// at once is a visible stall on opening the screen, for cards nobody has
  /// scrolled to yet.
  ///
  /// ListView.builder alone would fix the stall, since it only builds what is
  /// visible. The counter on top of it caps the work a second time: even the
  /// filtering and card construction stop at [_page] until asked for more.
  int _shown = _page;
  static const int _page = 7;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  /// Grows the list before the player reaches the very end, so the next cards
  /// are already there rather than appearing under the thumb.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.pixels >= p.maxScrollExtent - 300) {
      if (mounted) setState(() => _shown += _page);
    }
  }

  /// Changing the filter is a new list, so it starts from the top again.
  /// Keeping the old count would drop the player into the middle of a list
  /// they have not seen.
  void _setFilter(_LogFilter f) {
    setState(() {
      _filter = f;
      _shown = _page;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ── Type scale ──────────────────────────────────────────────────────────────
  static const double _kTitle = 23.0; // "My Log"
  static const double _kStatValue = 22.0; // the three summary numbers
  // The captions under the three numbers. They were small AND at 55% white
  // on a black panel — two ways of being faint at once, so the numbers had
  // no labels anyone could read at a glance. Bigger and brighter; the size
  // difference against the value is still what makes it a caption.
  static const double _kStatLabel = 13.0; // their captions
  static const double _kSection = 14.0; // "Last 30 days"
  static const double _kCardTitle = 15.0; // routine name
  static const double _kCardSub = 12.0; // date · minutes · sets
  // The expanded detail was set two steps smaller than the card that opens
  // it, so the part you deliberately tapped to read was the hardest thing on
  // the screen to read. These are the numbers the player is actually here
  // for — what they lifted and how many times.
  static const double _kExercise = 15.0; // exercise name
  static const double _kSetChip = 13.5; // "متخطّاة" / "وزن الجسم"
  static const double _kSetWeight = 16.0; // the weight on a set tile
  static const double _kSetCount = 12.5; // "1/3"

  @override
  Widget build(BuildContext context) {
    ref.watch(weightUnitProvider); // redraw when kg|lb flips
    final playerId = widget.playerId;
    final AsyncValue<List<CompletedSession>>? coachAsync = playerId == null
        ? null
        : ref.watch(playerWorkoutHistoryProvider(playerId));
    final history = coachAsync == null
        ? ref.watch(workoutHistoryProvider)
        : coachAsync.value ?? const <CompletedSession>[];
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(days: 30));

    // The player's own log: last 30 days, newest first. Their coach:
    // everything — a coach following a player needs the whole record.
    final inWindow = history.where((s) {
      if (_coachView) return true;
      final t = s.timestamp;
      return t != null && t.isAfter(cutoff);
    }).toList()
      ..sort((a, b) => (b.timestampIso ?? '').compareTo(a.timestampIso ?? ''));

    // Counted before filtering, so the chips can show how many each holds —
    // a chip that leads to an empty list is worth knowing about before it is
    // tapped.
    final coachCount = inWindow.where((s) => s.isFromCoach).length;
    final selfCount = inWindow.length - coachCount;

    final sessions = switch (_filter) {
      _LogFilter.all => inWindow,
      _LogFilter.coach => inWindow.where((s) => s.isFromCoach).toList(),
      _LogFilter.self => inWindow.where((s) => !s.isFromCoach).toList(),
    };

    final totalSessions = sessions.length;
    final totalSets = sessions.fold<int>(0, (sum, s) => sum + s.completedSets);
    final totalMinutes =
        sessions.fold<int>(0, (sum, s) => sum + s.durationMinutes);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header is a dark panel running behind the status bar.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Hp.ground,
        body: Column(
          children: [
            _header(context, totalSessions, totalSets, totalMinutes),
            // Only when there is something to separate. A player who has
            // only ever trained one plan is shown a control that filters
            // nothing, which is just a row asking them to think about a
            // distinction that does not apply to them.
            if (coachCount > 0 && selfCount > 0)
              _filterBar(context, coachCount, selfCount),
            Expanded(
              child: coachAsync != null &&
                      coachAsync.isLoading &&
                      !coachAsync.hasValue
                  ? const Center(
                      child: CircularProgressIndicator(color: Hp.orange))
                  : coachAsync != null &&
                          coachAsync.hasError &&
                          !coachAsync.hasValue
                  ? _errorState(context, coachAsync.error)
                  : sessions.isEmpty
                  ? _emptyState(context)
                  : Builder(
                      builder: (context) {
                        final visible =
                            _shown < sessions.length ? _shown : sessions.length;
                        return ListView.builder(
                          controller: _scroll,
                          padding: EdgeInsetsDirectional.only(
                            start: 5.w,
                            end: 5.w,
                            top: 2.4.h,
                            bottom: 5.h,
                          ),
                          // +1 for the section heading, which rides in the
                          // list rather than above it so it scrolls away.
                          itemCount: visible + 1,
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              return Padding(
                                padding:
                                    EdgeInsetsDirectional.only(bottom: 1.4.h),
                                child: Text(
                                  _coachView
                                      ? L.t('Every logged workout',
                                          'كل التمارين المسجّلة')
                                      : L.t('Last 30 days', 'آخر 30 يوماً'),
                                  style: TextStyle(
                                    fontSize: _kSection.sp,
                                    fontWeight: FontWeight.w800,
                                    color: Hp.ink,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              );
                            }
                            return _sessionCard(context, sessions[i - 1]);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Filter ──────────────────────────────────────────────────────────────────

  Widget _filterBar(BuildContext context, int coachCount, int selfCount) {
    return Container(
      padding: EdgeInsetsDirectional.only(
          start: 5.w, end: 5.w, top: 1.8.h, bottom: 0.4.h),
      child: Row(
        children: [
          _chip(context, _LogFilter.all,
              L.t('All', 'الكل'), coachCount + selfCount),
          SizedBox(width: 2.w),
          _chip(
              context,
              _LogFilter.coach,
              _coachView
                  ? L.t('Your plan', 'خطتك إلو')
                  : L.t("Coach's", 'المدرّب'),
              coachCount),
          SizedBox(width: 2.w),
          _chip(
              context,
              _LogFilter.self,
              _coachView
                  ? L.t('Their own', 'خطته الخاصة')
                  : L.t('Mine', 'خطتي'),
              selfCount),
        ],
      ),
    );
  }

  Widget _chip(
      BuildContext context, _LogFilter value, String label, int count) {
    final on = _filter == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => _setFilter(value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(vertical: 1.1.h),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? Hp.orange : Colors.white,
            border: Border.all(color: on ? Hp.orange : Hp.line),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            '$label · $count',
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w700,
              color: on ? Colors.white : Hp.inkSoft,
            ),
          ),
        ),
      ),
    );
  }

  // ── Header ──────────────────────────────────────────────────────────────────

  /// Title and the three totals, together on one dark panel.
  ///
  /// The totals used to be three white cards floating on a grey page below a
  /// white app bar — three surfaces stacked to say one thing. On the panel
  /// they read as the header's own content, which is what they are: a summary
  /// of the list underneath.
  Widget _header(
    BuildContext context,
    int workouts,
    int sets,
    int minutes,
  ) {
    final topInset = MediaQuery.of(context).padding.top;

    return Container(
      width: double.infinity,
      padding: EdgeInsetsDirectional.only(
        top: topInset + 1.2.h,
        start: 5.w,
        end: 5.w,
        bottom: 3.h,
      ),
      // Navy: the player's hero panel, like the other tabs.
      decoration: BoxDecoration(
        color: Hp.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(8.w)),
        boxShadow: Hp.heroShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 11.w,
              height: 11.w,
              decoration: const BoxDecoration(
                color: Hp.heroRaised,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              // arrow_back_rounded carries matchTextDirection, so it points
              // the right way in Arabic without being flipped by hand.
              child: AppGlyph(PhosphorIconsDuotone.arrowLeft, matchTextDirection: true,
                  color: Colors.white, size: 18.sp),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            _coachView
                ? L.t('${_name}workout log',
                    'سجل تمارين ${widget.playerName ?? ''}'.trim())
                : L.t('My Log', 'سجلّي'),
            style: TextStyle(
              fontSize: _kTitle.sp,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
              height: 1.2,
            ),
            strutStyle: StrutStyle(
              fontSize: _kTitle.sp,
              height: 1.2,
              forceStrutHeight: true,
            ),
          ),
          SizedBox(height: 2.4.h),
          Row(
            children: [
              Expanded(
                child: _stat(L.t('Workouts', 'تمارين'), '$workouts'),
              ),
              _statDivider(),
              Expanded(child: _stat(L.t('Sets', 'جولات'), '$sets')),
              _statDivider(),
              Expanded(child: _stat(L.t('Minutes', 'دقائق'), '$minutes')),
            ],
          ),
        ],
      ),
    );
  }

  /// One total.
  ///
  /// All three are white. They used to be red, green and near-black — three
  /// colours for three counts of the same thing, which made "workouts" look
  /// like a warning and "sets" like a success. Nothing here is good or bad; it
  /// is just how much you did.
  Widget _stat(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: _kStatValue.sp,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            height: 1.1,
          ),
          strutStyle: StrutStyle(
            // MUST carry its own fontSize. Without it, forceStrutHeight pins
            // the line box to the ambient DefaultTextStyle instead.
            fontSize: _kStatValue.sp,
            height: 1.1,
            forceStrutHeight: true,
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          label,
          style: TextStyle(
            fontSize: _kStatLabel.sp,
            fontWeight: FontWeight.w600,
            color: Hp.onHeroMuted,
          ),
        ),
      ],
    );
  }

  Widget _statDivider() => Container(
        width: 1,
        height: 4.h,
        margin: EdgeInsets.symmetric(horizontal: 3.w),
        color: Colors.white.withValues(alpha: 0.14),
      );

  bool get _coachView => widget.playerId != null;

  String get _name {
    final n = widget.playerName?.trim() ?? '';
    return n.isEmpty ? '' : "$n's ";
  }

  /// The coach could not read the log. firestore.rules lets only the
  /// player's assigned staff member read it (it holds pain answers) — say
  /// so, rather than an empty list that reads as "never trained".
  Widget _errorState(BuildContext context, Object? error) {
    final denied = '$error'.contains('permission-denied');
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8.w),
        child: Text(
          denied
              ? L.t(
                  "This player isn't assigned to you. Their workout log is visible to their own coach only.",
                  'هذا اللاعب مش مسند إلك. سجل تمارينه بيشوفه كوتشه المسؤول بس.')
              : L.t("Couldn't load the workout log.",
                  'ما قدرنا نحمّل سجل التمارين.'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13.5.sp,
            fontWeight: FontWeight.w600,
            color: Hp.muted,
            height: 1.4,
          ),
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppGlyph(
            PhosphorIconsDuotone.clockCounterClockwise,
            size: 40.sp,
            color: Hp.faint,
          ),
          SizedBox(height: 1.5.h),
          Text(
            _coachView
                ? L.t('No workouts logged yet.', 'ما سجّل ولا تمرين لسا.')
                : L.t('No workouts in the last 30 days.',
                    'لا توجد تمارين خلال آخر 30 يوماً.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w600,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }

  // ── Session ─────────────────────────────────────────────────────────────────

  Widget _sessionCard(BuildContext context, CompletedSession s) {
    final t = s.timestamp;
    final dateStr = t != null
        ? DateFormat('EEE, MMM d', Localizations.localeOf(context).languageCode)
            .format(t)
        : s.date;
    final exercises = s.exercisesLog ?? const [];

    return Container(
      margin: EdgeInsets.only(bottom: 1.4.h),
      decoration: BoxDecoration(
        color: Hp.surface,
        borderRadius: BorderRadius.circular(5.w),
        boxShadow: Hp.cardShadow,
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        // Strip the ExpansionTile's default dividers.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        // Its own Material: the tile paints its ink on the nearest one, and
        // the card's colour sat in between (a debug assertion as soon as the
        // list had a session in it).
        child: Material(
          type: MaterialType.transparency,
          child: ExpansionTile(
          tilePadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.6.h),
          childrenPadding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 0.6.h),
          iconColor: Hp.muted,
          collapsedIconColor: Hp.muted,
          leading: Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              // Indigo marks the player's own plan; a coach-assigned session
              // is somebody else's, so it sits on a quiet tint instead.
              color: s.isFromCoach ? Hp.orangeBg : Hp.orange,
              borderRadius: BorderRadius.circular(3.4.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(
              s.isFromCoach
                  ? PhosphorIconsDuotone.headset
                  : PhosphorIconsDuotone.barbell,
              color: s.isFromCoach ? Hp.orangeText : Hp.onOrange,
              size: 17.sp,
            ),
          ),
          title: Text(
            s.routineName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _kCardTitle.sp,
              fontWeight: FontWeight.w800,
              color: Hp.ink,
              letterSpacing: -0.2,
            ),
          ),
          subtitle: Padding(
            padding: EdgeInsets.only(top: 0.4.h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$dateStr · ${s.durationMinutes} ${L.t('min', 'د')} · '
                  '${s.completedSets}/${s.totalSets} ${L.t('sets', 'جولة')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: _kCardSub.sp,
                    fontWeight: FontWeight.w500,
                    color: Hp.muted,
                  ),
                ),
                if (_coachView) ..._coachSessionNotes(s),
              ],
            ),
          ),
          children: exercises.isEmpty
              ? [
                  Padding(
                    padding: EdgeInsets.only(bottom: 1.h),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        L.t('No exercise details.', 'لا توجد تفاصيل تمارين.'),
                        style: TextStyle(
                          fontSize: _kCardSub.sp,
                          fontWeight: FontWeight.w500,
                          color: Hp.muted,
                        ),
                      ),
                    ),
                  ),
                ]
              : [
                  for (var i = 0; i < exercises.length; i++)
                    _exerciseRow(context, exercises[i] as Map, isFirst: i == 0),
                ],
          ),
        ),
      ),
    );
  }

  /// For the coach: whose plan the session came from, how it felt, and
  /// where it hurt — the player's answer after the workout.
  List<Widget> _coachSessionNotes(CompletedSession s) {
    final parts = [
      s.isFromCoach
          ? L.t('Your plan', 'من خطتك إلو')
          : L.t('Their own plan', 'من خطته الخاصة'),
      ?sessionFeelLabel(s.feedbackRating),
    ];
    return [
      SizedBox(height: 0.3.h),
      Text(
        parts.join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: _kCardSub.sp,
          fontWeight: FontWeight.w700,
          color: Hp.inkSoft,
        ),
      ),
      if (s.painExercises.isNotEmpty)
        Text(
          '${L.t('Pain in', 'ألم في')}: '
          '${s.painExercises.map(cleanExerciseName).join('، ')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: _kCardSub.sp,
            fontWeight: FontWeight.w800,
            color: Hp.danger,
          ),
        ),
    ];
  }

  /// What the plan asked for, from the log itself (the plan may have
  /// changed since): "3 × 10 · 40 kg".
  String? _target(Map<dynamic, dynamic> ex) {
    final sets = (ex['targetSets'] as num?)?.toInt();
    final reps = ex['targetReps']?.toString().trim() ?? '';
    final kg = (ex['targetWeight'] as num?)?.toDouble() ?? 0;
    if (sets == null && reps.isEmpty) return null;
    final unit = ref.read(weightUnitProvider);
    return [
      '${sets ?? '-'} × ${reps.isEmpty ? '-' : reps}',
      if (kg > 0) '${unit.show(kg)} ${unit.word}',
    ].join(' · ');
  }

  /// One exercise inside an expanded session: its name, then its sets.
  Widget _exerciseRow(BuildContext context, Map<dynamic, dynamic> ex, {required bool isFirst}) {
    // The stored name is the raw library name, suffix and all, because that is
    // what the session wrote at the time. Cleaned here rather than at write
    // time so old logs read as well as new ones.
    final name = cleanExerciseName(ex['name']?.toString() ?? '');
    final sets = (ex['sets'] as List?) ?? const [];
    final done = sets.where((raw) => (raw as Map)['skipped'] != true).length;

    return Container(
      // More air than the type grew by. Bigger text in the same gaps reads
      // tighter, not clearer — the spacing has to move with it.
      padding: EdgeInsets.only(top: isFirst ? 0.8.h : 1.8.h, bottom: 1.8.h),
      decoration: BoxDecoration(
        // A hairline between exercises. Without it seven names and twenty-one
        // chips ran together as one block and there was no telling where one
        // exercise ended and the next began.
        border: isFirst
            ? null
            : const Border(top: BorderSide(color: Hp.line, width: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: _kExercise.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                    height: 1.35,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              // How many of its sets actually happened, so a glance answers
              // the question the chips below only answer by counting.
              Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.4.w, vertical: 0.3.h),
                decoration: BoxDecoration(
                  color: done == 0 ? Hp.fill : Hp.orangeBg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$done/${sets.length}',
                  style: TextStyle(
                    fontSize: _kSetCount.sp,
                    fontWeight: FontWeight.w800,
                    color: done == 0 ? Hp.muted : Hp.orangeText,
                  ),
                ),
              ),
            ],
          ),
          if (_coachView)
            if (_target(ex) case final target?)
              Padding(
                padding: EdgeInsets.only(top: 0.4.h),
                child: Text(
                  '${L.t('Plan', 'المطلوب')}: $target',
                  style: TextStyle(
                    fontSize: _kCardSub.sp,
                    fontWeight: FontWeight.w600,
                    color: Hp.muted,
                  ),
                ),
              ),
          if (sets.isNotEmpty) ...[
            SizedBox(height: 1.1.h),
            Wrap(
              spacing: 2.w,
              runSpacing: 1.h,
              children: [
                for (var k = 0; k < sets.length; k++)
                  _setTile(k + 1, sets[k] as Map),
              ],
            ),
          ],
        ],
      ),
    );
  }
  /// One set: its number, the weight lifted, and the reps.
  ///
  /// The weight is the headline. It used to be folded into a single orange
  /// pill that only showed it when it was above zero, so most of the log read
  /// as rep counts and the player couldn't see what they had lifted. Now
  /// every done set says it outright — "وزن الجسم" when nothing was loaded,
  /// rather than "0 kg", which would claim they lifted nothing.
  ///
  /// Skipped sets keep the same shape in grey, so a row of them still lines
  /// up with the done ones and reads as "not done" rather than as an error.
  Widget _setTile(int number, Map<dynamic, dynamic> st) {
    final skipped = st['skipped'] == true;
    final reps = st['reps']?.toString().trim() ?? '';
    final weight = double.tryParse(st['kg']?.toString() ?? '') ?? 0;
    final unit = ref.read(weightUnitProvider);

    final String main;
    final String? unitLabel;
    if (skipped) {
      main = L.t('Skipped', 'متخطّاة');
      unitLabel = null;
    } else if (weight > 0) {
      main = unit.show(weight);
      unitLabel = unit.word;
    } else {
      main = L.t('Bodyweight', 'وزن الجسم');
      unitLabel = null;
    }

    return Container(
      constraints: BoxConstraints(minWidth: 20.w),
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.9.h),
      decoration: BoxDecoration(
        color: skipped ? Hp.fill : Hp.orangeBg,
        borderRadius: BorderRadius.circular(3.w),
        border: Border.all(
          color: skipped ? Hp.line : Hp.orange.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${L.t('Set', 'جولة')} $number',
            style: TextStyle(
              fontSize: 10.5.sp,
              fontWeight: FontWeight.w700,
              color: skipped ? Hp.faint : Hp.muted,
            ),
          ),
          SizedBox(height: 0.3.h),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: main,
                  style: TextStyle(
                    fontSize: (skipped || unitLabel == null
                            ? _kSetChip
                            : _kSetWeight)
                        .sp,
                    fontWeight: FontWeight.w800,
                    color: skipped ? Hp.muted : Hp.orangeText,
                  ),
                ),
                if (unitLabel != null)
                  TextSpan(
                    text: ' $unitLabel',
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w700,
                      color: Hp.orangeText,
                    ),
                  ),
              ],
            ),
          ),
          if (!skipped && reps.isNotEmpty) ...[
            SizedBox(height: 0.2.h),
            Text(
              '× $reps ${L.t('reps', 'عدّة')}',
              style: TextStyle(
                fontSize: 11.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.inkSoft,
              ),
            ),
          ],
          // For the coach: reps left in the tank, and the set checks.
          if (_coachView && !skipped && st['rir'] is num) ...[
            SizedBox(height: 0.2.h),
            Text(
              'RIR ${(st['rir'] as num).toInt()}',
              style: TextStyle(
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w700,
                color: Hp.muted,
              ),
            ),
          ],
          if (_coachView &&
              (st['pain'] == true || st['formBreak'] == true)) ...[
            SizedBox(height: 0.2.h),
            Text(
              [
                if (st['pain'] == true) L.t('Pain', 'ألم'),
                if (st['formBreak'] == true) L.t('Form broke', 'الأداء خرب'),
              ].join(' · '),
              style: TextStyle(
                fontSize: 10.5.sp,
                fontWeight: FontWeight.w800,
                color: Hp.danger,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
