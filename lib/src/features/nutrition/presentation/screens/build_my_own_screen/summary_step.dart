part of '../build_my_own_screen.dart';

extension _SummaryStep on _BuildMyOwnScreenState {
  // --- STEP 4 UI ---
  Widget _buildStep4(BuildContext context) {
    return Container(
      color: Colors.white,
      width: double.infinity,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // One flat disc with a plain tick.
          //
          // It used to be a tinted circle, plus a 2px ring, plus a 20px green
          // glow, around a `verified` icon that is ITSELF a starburst with a
          // tick in it — four concentric decorations for one piece of news, on
          // a page where nothing else has a border or a shadow.
          Container(
            width: 26.w,
            height: 26.w,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Hp.good.withValues(alpha: 0.12),
            ),
            alignment: Alignment.center,
            child: AppGlyph(
              PhosphorIconsDuotone.check,
              color: Hp.good,
              size: 34.sp,
            ),
          ),
          SizedBox(height: 3.h),
          Text(
            'plan_saved'.tr(context),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
              color: _kInk,
              letterSpacing: -1,
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(9.w, 1.2.h, 9.w, 3.h),
            child: Text(
              'custom_nutrition_ready'.tr(context),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
                color: Hp.muted,
                height: 1.6,
              ),
            ),
          ),
          // One card holding all four, not a 2x2 grid of separate boxes.
          // These are four readings of the same plan; four bordered tiles read
          // as four unrelated facts, and the 2x2 arrangement invented a
          // relationship between kcal/protein and carbs/fat that isn't there.
          Container(
            margin: EdgeInsets.symmetric(horizontal: 5.w),
            padding: EdgeInsets.symmetric(vertical: 2.2.h, horizontal: 2.w),
            decoration: BoxDecoration(
              color: Hp.fill,
              borderRadius: BorderRadius.circular(5.w),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStatBox(
                  'daily_kcal_upper'.tr(context),
                  '$_targetKcal',
                  Hp.orange,
                ),
                _buildStatBox(
                  'protein_upper'.tr(context),
                  '${_targetProtein}g',
                  NexusPalette.protein,
                ),
                _buildStatBox(
                  'carbs_upper'.tr(context),
                  '${_targetCarbs}g',
                  NexusPalette.carbs,
                ),
                _buildStatBox(
                  'fat_upper'.tr(context),
                  '${_targetFat}g',
                  NexusPalette.fat,
                ),
              ],
            ),
          ),
          SizedBox(height: 4.h),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 5.w),
            child: ElevatedButton(
              onPressed: () => _finishAndSave(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: Hp.orange,
                elevation: 0,
                minimumSize: Size(double.infinity, 6.5.h),
                // Pill, matching every other primary action in the redesign.
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              child: Text(
                'start_logging_today'.tr(context),
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w900,
                  color: Hp.onOrange,
                ),
              ),
            ),
          ),
          SizedBox(height: 1.2.h),
          TextButton(
            onPressed: _prevStep,
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 1.2.h),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            child: Text(
              'edit_plan'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: Hp.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatBox(String lbl, String val, Color color) {
    return Column(
      children: [
        Text(
          val,
          style: TextStyle(
            fontSize: 19.sp,
            fontWeight: FontWeight.w900,
            color: color,
            letterSpacing: -0.5,
          ),
          // Tajawal ships no Latin digits, and the strut MUST carry its own
          // fontSize — without it the line box is pinned to the ambient
          // default (14) and the glyphs paint outside it.
          strutStyle: StrutStyle(
            fontSize: 19.sp,
            forceStrutHeight: true,
            height: 1.0,
            leading: 0,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          lbl,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w700,
            color: Hp.muted,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}
