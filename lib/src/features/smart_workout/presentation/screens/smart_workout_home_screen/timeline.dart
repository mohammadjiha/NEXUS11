part of '../smart_workout_home_screen.dart';

extension _Timeline on SmartWorkoutHomeScreen {
  Widget _sectionHeader(BuildContext context, String title) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.4.w),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 18.sp,
          fontWeight: FontWeight.w900,
          color: Hp.ink,
          letterSpacing: -0.3,
        ),
      ),
    );
  }

  /// One row of the schedule timeline: clock gutter, dashed connector, card.
  Widget _timelineRow({
    required BuildContext context,
    required String time,
    required String subLabel,
    required DuoIcon icon,
    required String title,
    required List<String> chips,
    required bool isLast,
    Color accent = Hp.orange,
    VoidCallback? onTap,
    /// Non-null makes the clock editable. Null leaves it a plain label — which
    /// is what a completed or missed session needs, since its time already
    /// happened and cannot be scheduled.
    VoidCallback? onTimeTap,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Gutter ────────────────────────────────────────────────────────
          SizedBox(
            width: 15.w,
            child: Column(
              children: [
                Pressable(
                  onTap: onTimeTap,
                  child: Column(
                    children: [
                      Container(
                        width: 8.w,
                        height: 8.w,
                        decoration: BoxDecoration(
                          // Tappable rows get the brand tint so the clock reads
                          // as a control, not a label. Past sessions keep the
                          // grey disc — their time is history, not a setting.
                          color: onTimeTap == null
                              ? Hp.fill
                              : Hp.orange.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: AppGlyph(
                          onTimeTap == null
                              ? PhosphorIconsDuotone.clock
                              : PhosphorIconsDuotone.calendarPlus,
                          size: 13.sp,
                          color: onTimeTap == null
                              ? Hp.muted
                              : Hp.orangeText,
                        ),
                      ),
                      SizedBox(height: 0.5.h),
                      Text(
                        time,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          height: 1.25,
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w800,
                          color: onTimeTap == null
                              ? Hp.inkSoft
                              : Hp.orangeText,
                        ),
                      ),
                    ],
                  ),
                ),
                // The connector runs from under the clock to the next row.
                // Expanded inside an IntrinsicHeight Row makes it exactly as
                // tall as the card beside it, whatever that card's height.
                if (!isLast)
                  Expanded(
                    child: CustomPaint(
                      painter: _DashedLinePainter(),
                      child: const SizedBox(width: 1),
                    ),
                  ),
              ],
            ),
          ),

          // ── Card ──────────────────────────────────────────────────────────
          Expanded(
            child: Pressable(
              onTap: onTap,
              child: Container(
                margin: EdgeInsets.only(bottom: 1.6.h),
                padding: EdgeInsets.all(3.4.w),
                decoration: BoxDecoration(
                  color: Hp.fill,
                  borderRadius: BorderRadius.circular(4.5.w),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 11.w,
                      height: 11.w,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(3.w),
                      ),
                      alignment: Alignment.center,
                      // Every row is a workout, so it shows the dumbbell
                      // render; [icon] stays for the API.
                      child: AppIcon(AppIcons.workoutToday, size: 8.5.w),
                    ),
                    SizedBox(width: 3.w),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5.sp,
                              fontWeight: FontWeight.w800,
                              color: Hp.ink,
                              letterSpacing: -0.2,
                              height: 1.2,
                            ),
                          ),
                          SizedBox(height: 0.6.h),
                          Row(
                            children: [
                              for (var i = 0; i < chips.length; i++) ...[
                                if (i > 0) ...[
                                  SizedBox(width: 1.6.w),
                                  Text(
                                    '·',
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      color: Hp.faint,
                                    ),
                                  ),
                                  SizedBox(width: 1.6.w),
                                ],
                                Flexible(
                                  child: Text(
                                    chips[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5.sp,
                                      fontWeight: FontWeight.w700,
                                      color: Hp.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: 2.w),
                    Text(
                      subLabel,
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        fontWeight: FontWeight.w700,
                        color: Hp.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
