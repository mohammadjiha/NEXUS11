part of '../exercise_details_screen.dart';

extension _ExerciseDetailsScreenStateSteps on _ExerciseDetailsScreenState {
  Widget _steps(List<String> steps) {
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: 1.2.h),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.8.h),
              decoration: BoxDecoration(
                color: Hp.fill,
                borderRadius: BorderRadius.circular(4.w),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Bigger step number: at 11sp the Latin digit (drawn from a
                  // fallback face) came out as a speck inside the disc.
                  Container(
                    width: 9.w,
                    height: 9.w,
                    decoration: BoxDecoration(
                      color: Hp.orange,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Hp.orange.withValues(alpha: 0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      '${i + 1}',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.onOrange,
                        height: 1.0,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                      strutStyle: StrutStyle(
                        fontSize: 15.sp,
                        height: 1.0,
                        forceStrutHeight: true,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                  SizedBox(width: 3.5.w),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: TextStyle(
                        fontSize: _ExerciseDetailsScreenState._kBody.sp,
                        color: Hp.ink,
                        height: 1.65,
                        // Was FontWeight.bold on every step — a whole
                        // paragraph in bold has no emphasis left to give.
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _warningPanel(BuildContext context, String warnings) {
    return Container(
      decoration: BoxDecoration(
        color: _ExerciseDetailsScreenState._kWarnTint,
        borderRadius: BorderRadius.circular(5.w),
      ),
      padding: EdgeInsets.all(4.5.w),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppGlyph(
                PhosphorIconsDuotone.warning,
                color: Hp.warn,
                size: 17.sp,
              ),
              SizedBox(width: 2.w),
              Text(
                'tips_warnings'.tr(context),
                style: TextStyle(
                  fontSize: _ExerciseDetailsScreenState._kSection.sp,
                  fontWeight: FontWeight.w800,
                  color: Hp.warn,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          SizedBox(height: 1.2.h),
          Text(
            warnings,
            style: TextStyle(
              fontSize: _ExerciseDetailsScreenState._kBody.sp,
              color: const Color(0xFF7A5410),
              height: 1.7,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _addToPlanButton(
    BuildContext context,
    ExerciseModel exercise,
    bool isSaved,
  ) {
    return Pressable(
      onTap: () {
        ref.read(myPlanProvider.notifier).toggleFavorite(exercise);
        _rebuild(() {});
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: 2.h),
        decoration: BoxDecoration(
          // Green once it's done, brand while it's still an invitation. The
          // old screen kept the same red in both states, so the button looked
          // identical whether or not you'd already pressed it.
          color: isSaved ? Hp.goodText : Hp.orange,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppGlyph(
              isSaved ? PhosphorIconsDuotone.check : PhosphorIconsDuotone.plus,
              size: 19.sp,
              color: isSaved ? Colors.white : Hp.onOrange,
            ),
            SizedBox(width: 2.5.w),
            Text(
              isSaved
                  ? 'added_to_plan'.tr(context)
                  : 'add_to_my_plan'.tr(context),
              style: TextStyle(
                fontSize: _ExerciseDetailsScreenState._kButton.sp,
                fontWeight: FontWeight.w800,
                color: isSaved ? Colors.white : Hp.onOrange,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
