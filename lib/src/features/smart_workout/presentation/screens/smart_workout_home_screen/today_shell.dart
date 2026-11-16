part of '../smart_workout_home_screen.dart';

extension _TodayShell on SmartWorkoutHomeScreen {
  Widget _buildRestDayCard(BuildContext context, WidgetRef ref) {
    // Same anatomy as a timeline row below — icon square, title, sub-line — so
    // today reads as part of the same schedule rather than a separate banner.
    // It is bigger and carries a "TODAY" tag; that is the only difference.
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return _todayShell(
      context: context,
      tag: 'today_ai_coach_plan'.tr(context),
      icon: PhosphorIconsDuotone.moon,
      image: AppIcons.restDay,
      iconColor: Hp.good,
      title: 'rest_day'.tr(context),
      subtitle: 'rest_day_desc'.tr(context),
      // No reschedule button any more. A rest day is now simply a day the
      // player has not trained on — there is no workout pinned to it to move
      // somewhere else, and every remaining workout is already offered on
      // every day. This card only appears once the week's pool is empty.
      extra: Padding(
        padding: EdgeInsets.only(top: 2.h),
        child: Pressable(
          onTap: () => context.push('/quick-log'),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(vertical: 1.6.h),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppGlyph(
                  PhosphorIconsDuotone.arrowsLeftRight,
                  size: 17.sp,
                  color: Hp.orangeText,
                ),
                SizedBox(width: 2.w),
                Text(
                  isArabic ? 'تبديل اليوم' : 'Swap the day',
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Hp.orangeText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The shared frame for whatever today happens to be.
  ///
  /// Light surface, indigo TODAY tag, rounded icon tile — matching the schedule
  /// cards underneath. [extra] is where a training day hangs its stats row and
  /// start button; a rest day passes nothing.
  Widget _todayShell({
    required BuildContext context,
    required String tag,
    required DuoIcon icon,
    required Color iconColor,
    required String title,
    // A photoreal icon from assets/icons. When given it replaces [icon]; the
    // glyph stays as the fallback for callers that have no image.
    String? image,
    required String subtitle,
    Widget? extra,
    // Orange for a day still ahead of you; green once it's done. The pill is
    // the only thing that changes colour — the card itself stays identical so
    // today keeps reading as one card whatever state it's in.
    Color tagColor = Hp.orange,
    String? tagLabel,
    // Where this session came from, shown only when it is NOT the plan the
    // player is currently following — see _buildTodayCompletedCard.
    String? note,
  }) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.4.w),
      padding: EdgeInsets.all(4.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.5.w),
        border: Border.all(color: Hp.line),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 2.6.w,
                  vertical: 0.4.h,
                ),
                decoration: BoxDecoration(
                  color: tagColor,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  tagLabel ?? L.t('TODAY', 'اليوم'),
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    fontWeight: FontWeight.w900,
                    // White on the indigo pill (6.3:1) and on the green one.
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              Expanded(
                child: Text(
                  tag,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: Hp.muted,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.8.h),
          Row(
            children: [
              Container(
                width: 14.w,
                height: 14.w,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(4.w),
                ),
                child: image != null
                    ? AppIcon(image, size: 11.w)
                    : AppGlyph(
                        icon,
                        // The accent for a glyph on a pale tile.
                        color: iconColor == Hp.orange
                            ? Hp.orangeText
                            : iconColor,
                        size: 24.sp,
                      ),
              ),
              SizedBox(width: 3.4.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Two lines, not one. Routine names run long ("Shoulders
                    // & Arms", "Full Body Strength") and a single clipped line
                    // hid the half that identified the session.
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 23.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.ink,
                        letterSpacing: -0.5,
                        height: 1.15,
                      ),
                    ),
                    if (note != null) ...[
                      SizedBox(height: 0.7.h),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppGlyph(PhosphorIconsDuotone.arrowsLeftRight,
                              size: 13.sp, color: Hp.muted),
                          SizedBox(width: 1.4.w),
                          Flexible(
                            child: Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5.sp,
                                fontWeight: FontWeight.w700,
                                color: Hp.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    SizedBox(height: 0.6.h),
                    Text(
                      subtitle,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: Hp.muted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?extra,
        ],
      ),
    );
  }
}
