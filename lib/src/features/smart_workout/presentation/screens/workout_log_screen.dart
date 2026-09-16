import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/nexus_palette.dart';
import '../../../gym/models/exercise_model.dart' show cleanExerciseName;
import '../../providers/workout_history_provider.dart';

/// "My Log" — the player's full workout history for the last 30 days, grouped
/// newest-first. Each session expands to show every exercise with its logged
/// sets (reps × weight). Read-only view over workoutHistoryProvider.
class WorkoutLogScreen extends ConsumerWidget {
  const WorkoutLogScreen({super.key});

  // ── Type scale ──────────────────────────────────────────────────────────────
  static const double _kTitle = 23.0; // "My Log"
  static const double _kStatValue = 22.0; // the three summary numbers
  static const double _kStatLabel = 11.5; // their captions
  static const double _kSection = 14.0; // "Last 30 days"
  static const double _kCardTitle = 15.0; // routine name
  static const double _kCardSub = 12.0; // date · minutes · sets
  static const double _kExercise = 13.5; // exercise name
  static const double _kSetChip = 12.0; // "10 × 40kg"

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(workoutHistoryProvider);
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(days: 30));

    // Last 30 days, newest first.
    final sessions = history.where((s) {
      final t = s.timestamp;
      return t != null && t.isAfter(cutoff);
    }).toList()
      ..sort((a, b) => (b.timestampIso ?? '').compareTo(a.timestampIso ?? ''));

    final totalSessions = sessions.length;
    final totalSets = sessions.fold<int>(0, (sum, s) => sum + s.completedSets);
    final totalMinutes =
        sessions.fold<int>(0, (sum, s) => sum + s.durationMinutes);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The header is a dark panel running behind the status bar.
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Column(
          children: [
            _header(context, totalSessions, totalSets, totalMinutes),
            Expanded(
              child: sessions.isEmpty
                  ? _emptyState(context)
                  : ListView(
                      padding: EdgeInsetsDirectional.only(
                        start: 5.w,
                        end: 5.w,
                        top: 2.4.h,
                        bottom: 5.h,
                      ),
                      children: [
                        Padding(
                          padding: EdgeInsetsDirectional.only(bottom: 1.4.h),
                          child: Text(
                            L.t('Last 30 days', 'آخر 30 يوماً'),
                            style: TextStyle(
                              fontSize: _kSection.sp,
                              fontWeight: FontWeight.w800,
                              color: NexusPalette.ink,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        ...sessions.map((s) => _sessionCard(context, s)),
                      ],
                    ),
            ),
          ],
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
      decoration: BoxDecoration(
        color: NexusPalette.ink,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(8.w)),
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
                color: Color(0xFF26262C),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              // arrow_back_rounded carries matchTextDirection, so it points
              // the right way in Arabic without being flipped by hand.
              child: Icon(Icons.arrow_back_rounded,
                  color: Colors.white, size: 18.sp),
            ),
          ),
          SizedBox(height: 2.h),
          Text(
            L.t('My Log', 'سجلّي'),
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
        SizedBox(height: 0.4.h),
        Text(
          label,
          style: TextStyle(
            fontSize: _kStatLabel.sp,
            fontWeight: FontWeight.w600,
            color: Colors.white.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }

  Widget _statDivider() => Container(
        width: 1,
        height: 4.h,
        margin: EdgeInsets.symmetric(horizontal: 3.w),
        color: Colors.white.withValues(alpha: 0.12),
      );

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.history_rounded,
            size: 40.sp,
            color: NexusPalette.faint,
          ),
          SizedBox(height: 1.5.h),
          Text(
            L.t('No workouts in the last 30 days.',
                'لا توجد تمارين خلال آخر 30 يوماً.'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w600,
              color: NexusPalette.muted,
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
        color: NexusPalette.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        // Strip the ExpansionTile's default dividers.
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.6.h),
          childrenPadding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.8.h),
          iconColor: NexusPalette.muted,
          collapsedIconColor: NexusPalette.muted,
          leading: Container(
            width: 11.w,
            height: 11.w,
            decoration: BoxDecoration(
              // Orange marks the app's own doing; a coach-assigned session is
              // somebody else's, so it stays neutral white. The old teal was a
              // colour used nowhere else in the app.
              color: s.isFromCoach ? Colors.white : NexusPalette.brand,
              borderRadius: BorderRadius.circular(3.4.w),
            ),
            alignment: Alignment.center,
            child: Icon(
              s.isFromCoach
                  ? Icons.support_agent_rounded
                  : Icons.fitness_center_rounded,
              color: s.isFromCoach ? NexusPalette.ink : Colors.white,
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
              color: NexusPalette.ink,
              letterSpacing: -0.2,
            ),
          ),
          subtitle: Padding(
            padding: EdgeInsets.only(top: 0.4.h),
            child: Text(
              '$dateStr · ${s.durationMinutes} ${L.t('min', 'د')} · '
              '${s.completedSets}/${s.totalSets} ${L.t('sets', 'جولة')}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _kCardSub.sp,
                fontWeight: FontWeight.w500,
                color: NexusPalette.muted,
              ),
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
                          color: NexusPalette.muted,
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
    );
  }

  /// One exercise inside an expanded session: its name, then its sets.
  Widget _exerciseRow(BuildContext context, Map ex, {required bool isFirst}) {
    // The stored name is the raw library name, suffix and all, because that is
    // what the session wrote at the time. Cleaned here rather than at write
    // time so old logs read as well as new ones.
    final name = cleanExerciseName(ex['name']?.toString() ?? '');
    final sets = (ex['sets'] as List?) ?? const [];
    final done = sets.where((raw) => (raw as Map)['skipped'] != true).length;

    return Container(
      padding: EdgeInsets.only(top: isFirst ? 0.6.h : 1.6.h),
      decoration: BoxDecoration(
        // A hairline between exercises. Without it seven names and twenty-one
        // chips ran together as one block and there was no telling where one
        // exercise ended and the next began.
        border: isFirst
            ? null
            : const Border(top: BorderSide(color: NexusPalette.line, width: 0.5)),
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
                    color: NexusPalette.ink,
                    height: 1.35,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              // How many of its sets actually happened, so a glance answers
              // the question the chips below only answer by counting.
              Padding(
                padding: EdgeInsets.only(top: 0.3.h),
                child: Text(
                  '$done/${sets.length}',
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w700,
                    color: done == 0 ? NexusPalette.faint : NexusPalette.muted,
                  ),
                ),
              ),
            ],
          ),
          if (sets.isNotEmpty) ...[
            SizedBox(height: 0.9.h),
            Wrap(
              spacing: 1.8.w,
              runSpacing: 0.9.h,
              children: sets.map<Widget>((raw) {
                final st = raw as Map;
                final reps = st['reps']?.toString() ?? '-';
                final kg = st['kg']?.toString() ?? '-';
                final skipped = st['skipped'] == true;
                return Container(
                  padding:
                      EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.7.h),
                  decoration: BoxDecoration(
                    // Skipped is an ABSENCE, not a failure.
                    //
                    // These were red-tinted, and an exercise where nothing was
                    // logged came out as a row of red alerts — the page looked
                    // like a list of errors rather than a record of a workout.
                    // Grey says "nothing here" without accusing anyone.
                    color: skipped ? Colors.white : NexusPalette.brand,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    skipped
                        ? L.t('skipped', 'متخطّاة')
                        : '$reps × $kg${L.t('kg', 'كغم')}',
                    style: TextStyle(
                      fontSize: _kSetChip.sp,
                      fontWeight: FontWeight.w700,
                      color: skipped ? NexusPalette.faint : Colors.white,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}
