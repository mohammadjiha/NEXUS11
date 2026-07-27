import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:sizer/sizer.dart';

import '../../../../../core/localization/app_localizations.dart';
import '../../providers/workout_history_provider.dart';

/// "My Log" — the player's full workout history for the last 30 days, grouped
/// newest-first. Each session expands to show every exercise with its logged
/// sets (reps × weight). Read-only view over workoutHistoryProvider.
class WorkoutLogScreen extends ConsumerWidget {
  const WorkoutLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(workoutHistoryProvider);
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(days: 30));

    // Last 30 days, newest first.
    final sessions = history.where((s) {
      final iso = s.timestampIso;
      final t = iso != null ? DateTime.tryParse(iso) : null;
      return t != null && t.isAfter(cutoff);
    }).toList()
      ..sort((a, b) => (b.timestampIso ?? '').compareTo(a.timestampIso ?? ''));

    final totalSessions = sessions.length;
    final totalSets =
        sessions.fold<int>(0, (sum, s) => sum + s.completedSets);
    final totalMinutes =
        sessions.fold<int>(0, (sum, s) => sum + s.durationMinutes);

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 7.h,
        leadingWidth: 11.w,
        leading: Center(
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 8.w,
              height: 8.w,
              decoration: BoxDecoration(
                color: const Color(0xFFEEF0F3),
                borderRadius: BorderRadius.circular(2.6.w),
              ),
              alignment: Alignment.center,
              child: Icon(Icons.arrow_back_ios_new_rounded,
                  color: const Color(0xFF0D0D0F), size: 13.sp),
            ),
          ),
        ),
        titleSpacing: 0,
        title: Text(
          L.t('My Log', 'سجلّي'),
          style: TextStyle(
            fontSize: 17.sp,
            fontWeight: FontWeight.w900,
            color: const Color(0xFF0D0D0F),
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.5),
          child: Container(color: const Color(0xFFE7E9ED), height: 0.5),
        ),
      ),
      body: sessions.isEmpty
          ? Center(
              child: Text(
                L.t('No workouts in the last 30 days.',
                    'لا توجد تمارين خلال آخر 30 يوماً.'),
                style: TextStyle(
                    fontSize: 14.sp, color: const Color(0xFF8A8A90)),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 4.h),
              children: [
                // Month summary
                Row(
                  children: [
                    Expanded(
                      child: _summaryTile(
                        L.t('Workouts', 'تمارين'),
                        '$totalSessions',
                        const Color(0xFFFA4D5E),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _summaryTile(
                        L.t('Sets', 'جولات'),
                        '$totalSets',
                        const Color(0xFF34C759),
                      ),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: _summaryTile(
                        L.t('Minutes', 'دقائق'),
                        '$totalMinutes',
                        const Color(0xFF0D0D0F),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 2.h),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 1.w, bottom: 1.h),
                  child: Text(
                    L.t('Last 30 days', 'آخر 30 يوماً'),
                    style: TextStyle(
                      fontSize: 13.5.sp,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF8A8A90),
                    ),
                  ),
                ),
                ...sessions.map((s) => _sessionCard(context, s)),
              ],
            ),
    );
  }

  Widget _summaryTile(String label, String value, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: 1.8.h, horizontal: 2.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: const Color(0xFFE7E9ED)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF8A8A90),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sessionCard(BuildContext context, CompletedSession s) {
    final iso = s.timestampIso;
    final t = iso != null ? DateTime.tryParse(iso) : null;
    final dateStr = t != null
        ? DateFormat('EEE, MMM d', Localizations.localeOf(context).languageCode)
            .format(t)
        : s.date;
    final exercises = s.exercisesLog ?? const [];

    return Container(
      margin: EdgeInsets.only(bottom: 1.5.h),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
        border: Border.all(color: const Color(0xFFE7E9ED)),
      ),
      child: Theme(
        // Strip the ExpansionTile's default dividers.
        data: Theme.of(context)
            .copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
          childrenPadding: EdgeInsets.fromLTRB(4.w, 0, 4.w, 1.5.h),
          leading: Container(
            width: 10.w,
            height: 10.w,
            decoration: BoxDecoration(
              color: s.isFromCoach
                  ? const Color(0xFFE2F6F4)
                  : const Color(0xFFFDE9EB),
              borderRadius: BorderRadius.circular(3.w),
            ),
            alignment: Alignment.center,
            child: Icon(
              s.isFromCoach
                  ? Icons.support_agent_rounded
                  : Icons.fitness_center_rounded,
              color: s.isFromCoach
                  ? const Color(0xFF159B8F)
                  : const Color(0xFFFA4D5E),
              size: 18.sp,
            ),
          ),
          title: Text(
            s.routineName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0D0D0F),
            ),
          ),
          subtitle: Padding(
            padding: EdgeInsets.only(top: 0.4.h),
            child: Text(
              '$dateStr · ${s.durationMinutes} ${L.t('min', 'د')} · ${s.completedSets}/${s.totalSets} ${L.t('sets', 'جولة')}',
              style: TextStyle(
                fontSize: 12.5.sp,
                color: const Color(0xFF8A8A90),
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
                            fontSize: 12.5.sp,
                            color: const Color(0xFF8A8A90)),
                      ),
                    ),
                  ),
                ]
              : exercises
                  .map((e) => _exerciseRow(context, e as Map))
                  .toList(),
        ),
      ),
    );
  }

  Widget _exerciseRow(BuildContext context, Map ex) {
    final name = ex['name']?.toString() ?? '';
    final sets = (ex['sets'] as List?) ?? const [];
    return Padding(
      padding: EdgeInsets.only(top: 1.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 13.5.sp,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0D0D0F),
            ),
          ),
          SizedBox(height: 0.6.h),
          Wrap(
            spacing: 2.w,
            runSpacing: 1.h,
            children: sets.map<Widget>((raw) {
              final st = raw as Map;
              final reps = st['reps']?.toString() ?? '-';
              final kg = st['kg']?.toString() ?? '-';
              final skipped = st['skipped'] == true;
              return Container(
                padding:
                    EdgeInsets.symmetric(horizontal: 2.6.w, vertical: 0.6.h),
                decoration: BoxDecoration(
                  color: skipped
                      ? const Color(0xFFFFE5E3)
                      : const Color(0xFFEEF0F3),
                  borderRadius: BorderRadius.circular(2.5.w),
                ),
                child: Text(
                  skipped
                      ? L.t('skipped', 'متخطّاة')
                      : '$reps × ${kg}${L.t('kg', 'كغم')}',
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                    color: skipped
                        ? const Color(0xFFC01A12)
                        : const Color(0xFF0D0D0F),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
