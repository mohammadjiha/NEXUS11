part of '../ai_coach_dashboard_screen.dart';

extension _AiCoachDashboardScreenStateMuscleChip on _AiCoachDashboardScreenState {
  Widget _buildMuscleChip(String label) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.6.h),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.sp,
          fontWeight: FontWeight.w800,
          color: Colors.white.withValues(alpha: 0.8),
        ),
      ),
    );
  }

  Widget _buildStatBlock(String val, String lbl, {bool noBorder = false}) {
    return Expanded(
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 1.5.h),
        decoration: BoxDecoration(
          border: noBorder
              ? null
              : Border(
                  right: BorderSide(
                    color: Colors.white.withValues(alpha: 0.07),
                  ),
                ),
        ),
        child: Column(
          children: [
            Text(
              val,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 0.4.h),
            Text(
              lbl,
              style: TextStyle(
                fontSize: 9.sp,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: 0.35),
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewEx(bool isDone, String name, String sets) {
    return Padding(
      padding: EdgeInsets.only(bottom: 1.h),
      child: Row(
        children: [
          Container(
            width: 2.w,
            height: 2.w,
            decoration: BoxDecoration(
              color: isDone ? Hp.good : Hp.muted,
              shape: BoxShape.circle,
            ),
          ),
          SizedBox(width: 2.w),
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: 12.sp,
                fontWeight: FontWeight.w700,
                color: Hp.ink,
              ),
            ),
          ),
          Text(
            sets,
            style: TextStyle(fontSize: 11.sp, color: Hp.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildRestCard(BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.5.w),
        border: Border.all(color: Hp.line, width: 0.5),
      ),
      child: Row(
        children: [
          Container(
            width: 14.w,
            height: 14.w,
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(4.w),
            ),
            alignment: Alignment.center,
            child: AppGlyph(PhosphorIconsDuotone.flowerLotus, size: 22.sp, color: AppGlyphs.brand),
          ),
          SizedBox(width: 3.5.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'tomorrow_rest_day'.tr(context),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.ink,
                    letterSpacing: -0.3,
                  ),
                ),
                SizedBox(height: 0.5.h),
                Text(
                  'active_recovery_light_walk'.tr(context),
                  style: TextStyle(
                    fontSize: 11.sp,
                    color: Hp.muted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeekView(BuildContext context) {
    final now = DateTime.now();
    final offsetFromSaturday = (now.weekday + 1) % 7;
    final startOfWeek = now.subtract(Duration(days: offsetFromSaturday));

    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.8.w, vertical: 1.h),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(4.5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'this_week'.tr(context),
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.ink,
                ),
              ),
              Text(
                'full_plan'.tr(context),
                style: TextStyle(
                  fontSize: 12.sp,
                  fontWeight: FontWeight.w700,
                  color: Hp.blue,
                ),
              ),
            ],
          ),
          SizedBox(height: 2.h),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(7, (i) {
              final d = startOfWeek.add(Duration(days: i));
              final dayStr = d.day.toString();
              const daysShort = [
                'MON',
                'TUE',
                'WED',
                'THU',
                'FRI',
                'SAT',
                'SUN',
              ];
              final label = daysShort[d.weekday - 1];
              final type = _getCategoryForDay(d.weekday);
              final isToday =
                  d.day == now.day &&
                  d.month == now.month &&
                  d.year == now.year;
              final isDone = d.isBefore(now) && !isToday && type != 'Rest';

              return _buildWvDay(
                label,
                dayStr,
                type == 'Shoulders' ? 'Shouldr' : type,
                isDone,
                isToday,
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildWvDay(
    String l,
    String n,
    String type,
    bool isDone,
    bool isToday,
  ) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 1.5.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: isToday ? Hp.ink : Colors.transparent,
        borderRadius: BorderRadius.circular(3.w),
      ),
      child: Column(
        children: [
          Text(
            l,
            style: TextStyle(
              fontSize: 8.sp,
              fontWeight: FontWeight.w800,
              color: isToday
                  ? Colors.white.withValues(alpha: 0.4)
                  : Hp.muted,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            n,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w900,
              color: isToday ? Colors.white : Hp.inkSoft,
            ),
          ),
          SizedBox(height: 0.5.h),
          Text(
            type,
            style: TextStyle(
              fontSize: 7.5.sp,
              fontWeight: FontWeight.w800,
              color: isToday
                  ? Colors.white.withValues(alpha: 0.5)
                  : Hp.muted,
            ),
          ),
          SizedBox(height: 0.5.h),
          Container(
            width: 1.w,
            height: 1.w,
            decoration: BoxDecoration(
              color: isToday || isDone
                  ? Hp.good
                  : Hp.faint,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentSessions(BuildContext context, List<CompletedSession> history) {
    // Show the 5 most recent sessions (newest first — history is already sorted)
    final recent = history.take(5).toList();

    return Padding(
      padding: EdgeInsets.only(top: 2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4.8.w),
            child: Text(
              'recent_sessions'.tr(context),
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w800,
                color: Hp.ink,
              ),
            ),
          ),
          SizedBox(height: 1.5.h),
          if (recent.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 4.8.w),
              child: Text(
                'no_sessions_yet'.tr(context),
                style: TextStyle(fontSize: 12.sp, color: Hp.muted),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: 4.8.w),
              child: Row(
                children: recent.map((session) {
                  // Format duration: "58m" or "1h 5m"
                  final mins = session.durationMinutes;
                  final durationLabel = mins >= 60
                      ? '${mins ~/ 60}h ${mins % 60}m'
                      : '${mins}m';
                  final meta = '$durationLabel · ${session.completedSets}/${session.totalSets} sets';
                  return _buildRecentCard(
                    // Viewer-locale day label — the stored dayName string is
                    // frozen in whatever language logged the session.
                    session.localDayLabel(
                        Localizations.localeOf(context).languageCode),
                    session.routineName,
                    meta,
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRecentCard(String day, String title, String meta) {
    return Container(
      width: 35.w,
      margin: EdgeInsetsDirectional.only(end: 3.w),
      padding: EdgeInsets.all(3.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Hp.line, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            day,
            style: TextStyle(
              fontSize: 10.sp,
              fontWeight: FontWeight.w600,
              color: Hp.muted,
              letterSpacing: 0.4,
            ),
          ),
          SizedBox(height: 0.6.h),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: Hp.ink,
            ),
          ),
          SizedBox(height: 0.4.h),
          Text(
            meta,
            style: TextStyle(
              fontSize: 11.sp,
              color: Hp.muted,
            ),
          ),
        ],
      ),
    );
  }
}
