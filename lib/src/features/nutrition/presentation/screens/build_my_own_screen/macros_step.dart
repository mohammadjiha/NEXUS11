part of '../build_my_own_screen.dart';

extension _MacrosStep on _BuildMyOwnScreenState {
  // --- STEP 2 UI ---
  Widget _buildMacroSlider(
    String title,
    String goalTxt,
    int value,
    int max,
    Color color,
    void Function(double) onChanged, {
    VoidCallback? onInfoTap,
    String? image,
  }) {
    // The translated titles start with an emoji («💪 بروتين»). With a
    // photoreal icon beside the title, drop the emoji so it isn't doubled.
    final space = title.indexOf(' ');
    final shownTitle = image != null && space > 0 && space <= 3
        ? title.substring(space + 1)
        : title;
    double safeMax = max.toDouble();
    if (value.toDouble() > safeMax) safeMax = value.toDouble();

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 3.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (image != null) ...[
                        AppIcon(image, size: 22.sp),
                        SizedBox(width: 1.6.w),
                      ],
                      Text(
                        shownTitle,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w800,
                          color: Hp.ink,
                        ),
                      ),
                      if (onInfoTap != null)
                        GestureDetector(
                          onTap: onInfoTap,
                          child: Padding(
                            padding: EdgeInsetsDirectional.only(start: 2.w),
                            child: AppGlyph(
                              PhosphorIconsDuotone.info,
                              size: 17.sp,
                              color: Hp.orangeText,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    goalTxt,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${value}g',
                    style: TextStyle(
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(
            height: 5.h,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: color,
                inactiveTrackColor: Hp.fill,
                thumbColor: color,
                overlayColor: color.withValues(alpha: 0.1),
                trackHeight: 1.h,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: value.toDouble(),
                max: safeMax,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaterSlider(
    String title,
    String goalTxt,
    double value,
    double max,
    Color color,
    void Function(double) onChanged,
  ) {
    double safeMax = max;
    if (value > safeMax) safeMax = value;

    return Container(
      margin: EdgeInsets.only(bottom: 1.2.h),
      padding: EdgeInsets.symmetric(horizontal: 4.5.w, vertical: 3.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w800,
                      color: Hp.ink,
                    ),
                  ),
                  Text(
                    goalTxt,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: Hp.muted,
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${value.toStringAsFixed(1)}L',
                    style: TextStyle(
                      fontSize: 24.sp,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                ],
              ),
            ],
          ),
          SizedBox(
            height: 5.h,
            child: SliderTheme(
              data: SliderThemeData(
                activeTrackColor: color,
                inactiveTrackColor: Hp.fill,
                thumbColor: color,
                overlayColor: color.withValues(alpha: 0.1),
                trackHeight: 1.h,
                overlayShape: SliderComponentShape.noOverlay,
              ),
              child: Slider(
                value: value,
                min: 1.0,
                max: safeMax,
                divisions: ((safeMax - 1.0) * 10).toInt(),
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// One −50 / +50 kcal tap target on the orange calorie card.
  Widget _kcalStepper(DuoIcon icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      // opaque, so the whole circle responds and not just the glyph.
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 11.w,
        height: 11.w,
        decoration: const BoxDecoration(
          color: Hp.orange,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, color: Hp.onOrange, size: 19.sp),
      ),
    );
  }

  Widget _buildStep2(BuildContext context) {
    return Column(
      children: [
        _buildTopBar('set_macros'.tr(context), context, showSkip: true),
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(bottom: 24.h),
            children: [
              _buildStepHeader(
                'step_2_macro_targets'.tr(context),
                'set_daily_macros'.tr(context),
                'drag_sliders_adjust'.tr(context),
              ),

              // ── Daily calorie total ──
              // Was a black slab. White now, like every other card here — NOT
              // an orange panel, even though it's the hero figure: step 3's
              // equivalent strip carries the blue/orange/red macro bars, which
              // cannot sit on orange. One of the two would have had to be the
              // odd one out, so neither is.
              //
              // The two steppers were also stacked vertically at 8.w each —
              // under Apple's 44pt minimum and easy to hit the wrong one. They
              // are now a horizontal row of larger round taps.
              Container(
                margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 0.5.h),
                padding: EdgeInsets.symmetric(horizontal: 5.w, vertical: 2.h),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(5.w),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'daily_calories_upper'.tr(context),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              fontWeight: FontWeight.w700,
                              color: _kMuted,
                            ),
                          ),
                          SizedBox(height: 0.6.h),
                          Text(
                            '$_targetKcal',
                            style: TextStyle(
                              fontSize: 24.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.orangeText,
                              letterSpacing: -1,
                            ),
                            // The fontSize below is REQUIRED, not decorative.
                            //
                            // A StrutStyle that omits it inherits the ambient
                            // DefaultTextStyle's size — 14 — and with
                            // forceStrutHeight on, the line box is pinned to
                            // 14, not to 26. The digits then painted far
                            // outside their own box and straight over the
                            // label above them.
                            //
                            // At 11-14sp the mismatch is small enough to be
                            // invisible, which is why this went unnoticed
                            // everywhere else it was written the same way.
                            strutStyle: StrutStyle(
                              fontSize: 24.sp,
                              forceStrutHeight: true,
                              height: 1.0,
                              leading: 0,
                              leadingDistribution:
                                  TextLeadingDistribution.even,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _kcalStepper(
                      PhosphorIconsDuotone.minus,
                      () {
                        if (_targetKcal > 500) {
                          _scaleMacrosToNewKcal(_targetKcal - 50);
                        }
                      },
                    ),
                    SizedBox(width: 2.5.w),
                    _kcalStepper(
                      PhosphorIconsDuotone.plus,
                      () => _scaleMacrosToNewKcal(_targetKcal + 50),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: EdgeInsets.symmetric(horizontal: 4.w),
                child: Column(
                  children: [
                    _buildMacroSlider(
                      'protein_slider'.tr(context),
                      'muscle_recovery'.tr(context),
                      _targetProtein,
                      300,
                      NexusPalette.protein,
                      (v) {
                        _rebuild(() {
                          _targetProtein = v.toInt();
                        });
                        _recalcTotalKcal();
                      },
                      image: AppIcons.macroProtein,
                    ),
                    _buildMacroSlider(
                      'carbs_slider'.tr(context),
                      'primary_energy_fuel'.tr(context),
                      _targetCarbs,
                      400,
                      NexusPalette.carbs,
                      (v) {
                        _rebuild(() {
                          _targetCarbs = v.toInt();
                        });
                        _recalcTotalKcal();
                      },
                      image: AppIcons.macroCarbs,
                    ),
                    _buildMacroSlider(
                      'fat_slider'.tr(context),
                      'hormones_brain_health'.tr(context),
                      _targetFat,
                      150,
                      NexusPalette.fat,
                      (v) {
                        _rebuild(() {
                          _targetFat = v.toInt();
                        });
                        _recalcTotalKcal();
                      },
                      image: AppIcons.macroFat,
                    ),

                    SizedBox(height: 2.h),
                    Row(
                      children: [
                        Text(
                          'micro_hydration'.tr(context),
                          style: TextStyle(
                            fontSize: 14.sp,
                            fontWeight: FontWeight.bold,
                            color: Hp.ink,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 1.h),

                    _buildMacroSlider(
                      'fiber_slider'.tr(context),
                      'digestion_satiety'.tr(context),
                      _targetFiber,
                      60,
                      NexusPalette.fiber,
                      (v) {
                        _rebuild(() {
                          _targetFiber = v.toInt();
                        });
                      },
                      onInfoTap: () => _showFiberInfoDialog(context),
                    ),
                    _buildWaterSlider(
                      'water_slider'.tr(context),
                      'daily_hydration_target'.tr(context),
                      _targetWaterLiters,
                      6.0,
                      NexusPalette.water,
                      (v) {
                        _rebuild(() {
                          _targetWaterLiters = v;
                        });
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        _buildCta('continue_build_meals'.tr(context), () => _nextStep(context)),
      ],
    );
  }

  // --- STEP 3 UI ---
  Widget _buildSummaryStrip(BuildContext context) {
    int curKcal = _getLoggedKcal();
    int rem = _targetKcal - curKcal;
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 4.w, vertical: 1.h),
      padding: EdgeInsets.all(4.5.w),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'logged_today_upper'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w700,
                        color: _kMuted,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        // Left-to-right: "1240 / 2755 kcal" is one figure
                        // read as a unit. Laid out RTL it came out as
                        // "kcal 2755 / 1240".
                        textDirection: TextDirection.ltr,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '$curKcal',
                            style: TextStyle(
                              fontSize: 30.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.orangeText,
                              letterSpacing: -1,
                            ),
                          ),
                          Text(
                            ' / $_targetKcal kcal',
                            style: TextStyle(
                              fontSize: 16.sp,
                              fontWeight: FontWeight.w700,
                              color: _kMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 2.w),
              // Green/red stay here on purpose: "remaining" vs "over target"
              // is exactly the good/warning split those two colours mean
              // everywhere else in the app. This is the one place on the
              // screen where they carry information.
              Container(
                padding: EdgeInsets.symmetric(horizontal: 3.w, vertical: 0.8.h),
                decoration: BoxDecoration(
                  color: rem >= 0
                      ? Hp.good.withValues(alpha: 0.12)
                      : NexusPalette.fat.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  rem >= 0
                      ? "$rem${'remaining_text'.tr(context)}"
                      : "${rem.abs()}${'over_text'.tr(context)}",
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w800,
                    color: rem >= 0
                        ? Hp.good
                        : NexusPalette.fat,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 1.5.h),
          Row(
            children: [
              Expanded(
                child: _buildMiniBar(
                  '${'protein_title'.tr(context)} ${_getLoggedProtein()}${L.t('g', 'غ')}',
                  _getLoggedProtein() /
                      (_targetProtein == 0 ? 1 : _targetProtein),
                  NexusPalette.protein,
                ),
              ),
              SizedBox(width: 1.w),
              Expanded(
                child: _buildMiniBar(
                  '${'carbs_title'.tr(context)} ${_getLoggedCarbs()}${L.t('g', 'غ')}',
                  _getLoggedCarbs() / (_targetCarbs == 0 ? 1 : _targetCarbs),
                  NexusPalette.carbs,
                ),
              ),
              SizedBox(width: 1.w),
              Expanded(
                child: _buildMiniBar(
                  '${'fat_title'.tr(context)} ${_getLoggedFat()}${L.t('g', 'غ')}',
                  _getLoggedFat() / (_targetFat == 0 ? 1 : _targetFat),
                  NexusPalette.fat,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMiniBar(String label, double pct, Color color) {
    if (pct > 1.0) pct = 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          height: 0.6.h,
          width: double.infinity,
          decoration: BoxDecoration(
            // The track was white-at-10%, which was invisible the moment the
            // card behind it stopped being black.
            color: Hp.fill,
            borderRadius: BorderRadius.circular(99),
          ),
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: pct,
            child: Container(
              decoration: BoxDecoration(
                // Blue / orange / red here are the MACRO identity colours,
                // the same three the step-2 sliders use. Left alone: they name
                // protein, carbs and fat rather than signalling status.
                color: color,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ),
        SizedBox(height: 0.6.h),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w800,
            color: _kMuted,
          ),
        ),
      ],
    );
  }
}
