part of '../build_my_own_screen.dart';

extension _GoalStep on _BuildMyOwnScreenState {
  Widget _buildTopBar(
    String title,
    BuildContext context, {
    bool showSkip = false,
    bool isDone = false,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4.w, 2.h, 4.w, 1.h),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (widget.initialStep == 3)
            SizedBox(width: 12.w, height: 12.w)
          else
            GestureDetector(
              onTap: _prevStep,
              child: Container(
                width: 12.w,
                height: 12.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(
                    end: 1.w,
                  ), // Adjust to perfectly center the iOS back arrow
                  child: AppGlyph(
                    PhosphorIconsDuotone.caretLeft, matchTextDirection: true,
                    size: 20.sp,
                    color: _kInk,
                  ),
                ),
              ),
            ),
          Row(
            children: List.generate(3, (index) {
              int stepNum = index + 1;
              bool isActive = stepNum == _currentStep;
              bool isPast = stepNum < _currentStep;
              return AnimatedContainer(
                duration: AppDurations.fast,
                margin: EdgeInsets.symmetric(horizontal: 1.w),
                width: isActive ? 6.w : 2.w,
                height: 2.w,
                decoration: BoxDecoration(
                  // One colour for progress, not two. The old bar used green
                  // for finished steps and black for the current one, which
                  // read as three unrelated states instead of one bar filling
                  // up. Green stays reserved for "completed" elsewhere in the
                  // app — a step you can still walk back to isn't that.
                  color: isPast
                      ? Hp.orange.withValues(alpha: 0.45)
                      : (isActive ? Hp.orange : Hp.line),
                  borderRadius: BorderRadius.circular(2.w),
                ),
              );
            }),
          ),
          // Skip + Done(check) actions removed — the sticky bottom button
          // ("متابعة" / "حفظ خطتي") already handles proceeding, so these were
          // redundant. Keep an equal-width spacer so the step dots stay
          // centered.
          if (showSkip || isDone)
            SizedBox(width: 12.w, height: 12.w)
          else
            GestureDetector(
              onTap: () {
                NutritionSettingsSheet.show(
                  context,
                  widget.navigatorKey.currentState!,
                );
              },
              child: Container(
                width: 12.w,
                height: 12.w,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: AppGlyph(
                  PhosphorIconsDuotone.slidersHorizontal,
                  size: 20.sp,
                  color: _kInk,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStepHeader(String step, String title, String sub) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 2.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            step,
            style: TextStyle(
              fontSize: 12.5.sp,
              fontWeight: FontWeight.w900,
              // Was iOS system blue, the one colour on this screen that
              // belonged to no part of the design.
              color: Hp.orangeText,
              letterSpacing: 0.5,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            title,
            style: TextStyle(
              fontSize: 24.sp,
              fontWeight: FontWeight.w900,
              color: _kInk,
              letterSpacing: -0.8,
              height: 1.15,
            ),
          ),
          SizedBox(height: 0.8.h),
          Text(
            sub,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: _kMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCta(String text, VoidCallback onTap, {bool isDisabled = false}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        5.w,
        2.w,
        5.w,
        // Clears the app's persistent bottom nav bar, which overlays this
        // screen. At 8.h the button's rounded bottom edge landed on the bar's
        // rounded top edge and the two curves read as one stacked shape.
        10.5.h,
      ),
      color: Colors.transparent, // Completely transparent background
      child: ElevatedButton(
        onPressed: isDisabled ? null : onTap,
        style: ElevatedButton.styleFrom(
          // Orange pill, matching every other primary action in the redesign.
          // The disabled tint is the SAME orange at low opacity rather than a
          // grey, so a blocked button still reads as the button it will be.
          backgroundColor: isDisabled
              ? Hp.orange.withValues(alpha: 0.35)
              : Hp.orange,
          disabledBackgroundColor: Hp.orange.withValues(alpha: 0.35),
          padding: EdgeInsets.symmetric(
            vertical: 2.1.h,
          ), // Made the button slightly bigger
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(99),
          ),
          elevation: 0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              text,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w900,
                color: Hp.onOrange,
              ),
            ),
            SizedBox(width: 2.w),
            AppGlyph(PhosphorIconsDuotone.arrowRight, matchTextDirection: true, color: Hp.onOrange, size: 19.sp),
          ],
        ),
      ),
    );
  }

  // --- STEP 1 UI ---
  // kcalColor was dropped from the signature: the calorie figure is now ink
  // (orange when selected) rather than a per-goal colour, so the four callers
  // no longer have a colour to pass.
  Widget _buildGoalCard(
    String id,
    Widget icon,
    Color iconBg,
    String title,
    String sub,
    int kcalValue,
  ) {
    bool isSel = _selectedGoal == id;
    return GestureDetector(
      onTap: () {
        _selectGoal(id, kcalValue);
      },
      child: AnimatedContainer(
        duration: AppDurations.veryFast,
        margin: EdgeInsets.only(bottom: 1.2.h),
        padding: EdgeInsets.all(4.5.w),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5.w),
          // Only the selected card carries an outline. Before, every card had
          // one, so picking a goal changed a hairline from grey to black and
          // was easy to miss on a bright screen.
          border: isSel
              ? Border.all(color: Hp.orange, width: 1.8)
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 15.w,
              height: 15.w,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(4.w),
              ),
              alignment: Alignment.center,
              child: icon,
            ),
            SizedBox(width: 3.5.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w900,
                      color: _kInk,
                      letterSpacing: -0.4,
                      height: 1.2,
                    ),
                  ),
                  SizedBox(height: 0.4.h),
                  Text(
                    sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: _kMuted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(width: 2.w),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$kcalValue',
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w900,
                    // The four goals used to print their calories in orange,
                    // red, green and purple. Red and green mean "warning" and
                    // "done" everywhere else in the app, so a fat-loss target
                    // in red read as an error. The number is now ink, and
                    // turns orange only on the card you picked.
                    color: isSel ? Hp.orangeText : _kInk,
                  ),
                  // Tajawal ships no Latin digits; without a forced strut the
                  // fallback face sits high and misaligns with the label.
                  strutStyle: StrutStyle(
                    fontSize: 16.sp,
                    forceStrutHeight: true,
                    height: 1.0,
                    leading: 0,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
                Text(
                  'kcal',
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w700,
                    color: _kMuted,
                  ),
                ),
              ],
            ),
            SizedBox(width: 3.w),
            Container(
              width: 6.5.w,
              height: 6.5.w,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSel ? Hp.orange : Hp.line,
                  width: 2.0,
                ),
                color: isSel ? Hp.orange : Colors.transparent,
              ),
              alignment: Alignment.center,
              child: isSel
                  ? AppGlyph(PhosphorIconsDuotone.check, size: 4.8.w, color: Hp.onOrange)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep1(BuildContext context) {
    final metrics = ref.watch(bodyMetricsProvider).value;
    double weight = metrics?.weight ?? 0.0;
    double bmr = metrics?.bmr ?? 0.0;

    int tdee = 2500;
    if (bmr > 0) {
      tdee = (bmr * 1.45).round();
    } else if (weight > 0) {
      tdee = (weight * 2.2 * 15).round();
    }

    return Stack(
      children: [
        Column(
          children: [
            _buildTopBar('set_goal'.tr(context), context),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.only(
                  bottom: 24.h,
                ), // Padding so you can scroll past the CTA
                children: [
                  _buildStepHeader(
                    'step_1_build_my_own'.tr(context),
                    'whats_your_main_goal'.tr(context),
                    'calc_calorie_targets'.tr(context),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4.w),
                    child: Column(
                      children: [
                        _buildGoalCard(
                          'bulk',
                          Padding(
                            padding: EdgeInsets.all(3.2.w),
                            child: Image.asset(
                              'assets/images/gym.png',
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, 8.6.w),
                            ),
                          ),
                          // The tile tints stay: four different goals, four
                          // pieces of full-colour artwork. They identify the
                          // goals rather than acting as a brand accent, which
                          // is the same reason the hub keeps its nine.
                          Hp.orangeBg,
                          'lean_bulk'.tr(context),
                          'build_muscle_minimal_fat'.tr(context),
                          tdee + 300,
                        ),
                        _buildGoalCard(
                          'fat',
                          Padding(
                            padding: EdgeInsets.all(3.2.w),
                            child: Image.asset(
                              'assets/images/burn.png',
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, 8.6.w),
                            ),
                          ),
                          NexusPalette.scoreLowBg,
                          'fat_loss'.tr(context),
                          'aggressive_cut'.tr(context),
                          tdee - 500,
                        ),
                        _buildGoalCard(
                          'maint',
                          AppGlyph(
                            PhosphorIconsDuotone.scales,
                            size: 24.sp,
                            color: NexusPalette.scoreHigh,
                          ),
                          NexusPalette.scoreHighBg,
                          'maintenance_goal'.tr(context),
                          'keep_current_weight'.tr(context),
                          tdee,
                        ),
                        _buildGoalCard(
                          'custom',
                          Padding(
                            padding: EdgeInsets.all(3.2.w),
                            child: Image.asset(
                              'assets/images/customization.png',
                              fit: BoxFit.contain,
                              cacheWidth: decodePx(context, 8.6.w),
                            ),
                          ),
                          Hp.blueBg,
                          'custom_goal'.tr(context),
                          'set_own_targets'.tr(context),
                          tdee,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          child: _buildCta(
            'continue_button'.tr(context),
            () => _nextStep(context),
          ),
        ),
      ],
    );
  }
}
