part of '../ai_coach_live_screen.dart';

extension _AicoachLiveScreenStateAngleBox on _AICoachLiveScreenState {
  Widget _buildAngleBox(String label, double angle, Color color) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 1.h),
      decoration: BoxDecoration(
        color: Hp.surface.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(4.w),
        boxShadow: Hp.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: Hp.muted, fontSize: 11.sp, fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 0.2.h),
          Text(
            '${angle.toInt()}°',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: color,
              fontSize: 17.sp,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
