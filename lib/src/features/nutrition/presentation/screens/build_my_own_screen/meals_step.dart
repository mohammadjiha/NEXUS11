part of '../build_my_own_screen.dart';

extension _MealsStep on _BuildMyOwnScreenState {
  // Converts an entered weight (grams) into the servings multiplier the food
  // stores, so every macro scales by the exact grams the player logs.
  void _setGrams(String mealName, int idx, double grams) {
    final f = _meals[mealName]![idx];
    final base = f.baseGrams;
    final clamped = grams.clamp(1.0, 5000.0);
    final servings = base > 0 ? clamped / base : 1.0;
    _rebuild(() {
      _meals[mealName]![idx] = f.copyWith(servings: servings);
    });
    _savePlanToPrefs();
  }

  // Tap the weight to type an exact value on the numeric keypad.
  void _editWeightDialog(String mealName, int idx, FoodModel f) {
    final ctrl = TextEditingController(text: f.grams.round().toString());
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4.w),
        ),
        title: Text(
          L.t('Weight (g)', 'الوزن (غرام)'),
          style: TextStyle(
            fontSize: 16.sp,
            fontWeight: FontWeight.w800,
            color: _kInk,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(fontSize: 19.sp, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            suffixText: L.t('g', 'غ'),
            hintText: '${f.baseGrams.round()}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'cancel'.tr(context),
              style: TextStyle(fontSize: 14.sp, color: Hp.muted),
            ),
          ),
          TextButton(
            onPressed: () {
              final g = double.tryParse(ctrl.text.trim());
              Navigator.pop(ctx);
              if (g != null && g > 0) _setGrams(mealName, idx, g);
            },
            child: Text(
              'save'.tr(context),
              style: TextStyle(
                fontSize: 14.sp,
                color: _kInk,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Weight-in-grams control: − / editable grams / +. The player types the
  // weight; kcal + protein/carbs/fat are computed from it automatically.
  Widget _buildWeightRow(String mealName, int idx, FoodModel f) {
    Widget btn(DuoIcon icon, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        width: 8.w,
        height: 8.w,
        decoration: BoxDecoration(
          color: Hp.fill,
          borderRadius: BorderRadius.circular(2.w),
        ),
        alignment: Alignment.center,
        child: AppGlyph(icon, size: 16.sp, color: _kInk),
      ),
    );

    final grams = f.grams;
    return Row(
      children: [
        Text(
          L.t('Weight', 'الوزن'),
          style: TextStyle(
            fontSize: 12.5.sp,
            fontWeight: FontWeight.w600,
            color: Hp.muted,
          ),
        ),
        const Spacer(),
        btn(PhosphorIconsDuotone.minus, () => _setGrams(mealName, idx, grams - 5)),
        GestureDetector(
          onTap: () => _editWeightDialog(mealName, idx, f),
          child: Container(
            constraints: BoxConstraints(minWidth: 16.w),
            margin: EdgeInsets.symmetric(horizontal: 1.w),
            padding: EdgeInsets.symmetric(vertical: 0.6.h),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(2.w),
              border: Border.all(color: Hp.line),
            ),
            alignment: Alignment.center,
            child: Text(
              '${grams.round()} ${L.t('g', 'غ')}',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w800,
                color: _kInk,
              ),
            ),
          ),
        ),
        btn(PhosphorIconsDuotone.plus, () => _setGrams(mealName, idx, grams + 5)),
      ],
    );
  }

  Widget _buildMealCard(String mealName, BuildContext context) {
    final foods = _meals[mealName]!;
    final time = _mealTimes[mealName];
    String timeStr = time != null ? time.format(context) : 'Set Time';
    int mKcal = foods.fold(0, (total, f) => total + f.totalCalories.round());
    int mP = foods.fold(0, (total, f) => total + f.totalProtein.round());
    int mC = foods.fold(0, (total, f) => total + f.totalCarbs.round());
    int mF = foods.fold(0, (total, f) => total + f.totalFat.round());

    final hasFood = foods.isNotEmpty;

    return Container(
      margin: EdgeInsetsDirectional.only(bottom: 1.4.h, start: 5.w, end: 5.w),
      decoration: BoxDecoration(
        color: Hp.fill,
        borderRadius: BorderRadius.circular(5.w),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 2.h, 3.w, 1.6.h),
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
                  child: AppGlyph(
                    _getMealIcon(mealName),
                    size: 18.sp,
                    // Orange once the meal has food in it, grey while empty —
                    // so a filled-in plan is readable at a glance down the
                    // column of icons.
                    color: hasFood ? Hp.orange : Hp.line,
                  ),
                ),
                SizedBox(width: 3.5.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizeMealName(
                          mealName,
                          Localizations.localeOf(context).languageCode,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w900,
                          color: _kInk,
                          letterSpacing: -0.3,
                        ),
                      ),
                      SizedBox(height: 0.3.h),
                      Text(
                        hasFood
                            ? '\u2066$mKcal kcal · P:${mP}g · C:${mC}g · F:${mF}g\u2069'
                            : 'empty_tap_add'.tr(context),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5.sp,
                          fontWeight: FontWeight.w600,
                          color: Hp.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 2.w),
                // ── Time ──
                // Was plain grey text, with a full-width "Edit Time" button at
                // the bottom of the card doing the actual work. The time is
                // now the button: same _pickTime call, no second control.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _pickTime(mealName),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 2.6.w,
                      vertical: 0.6.h,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppGlyph(
                          PhosphorIconsDuotone.clock,
                          size: 12.sp,
                          color: Hp.muted,
                        ),
                        SizedBox(width: 1.2.w),
                        Text(
                          timeStr,
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            fontWeight: FontWeight.w800,
                            color: _kInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // ── Remove meal ──
                // Was a full-width red "Remove Meal" button, half the card's
                // bottom edge. Deleting a whole meal is a rare action and it
                // was drawn with the same weight as adding food to it.
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _rebuild(() {
                      _meals.remove(mealName);
                      _mealTimes.remove(mealName);
                    });
                    _savePlanToPrefs();
                  },
                  child: Padding(
                    padding: EdgeInsets.all(2.w),
                    child: AppGlyph(
                      PhosphorIconsDuotone.x,
                      size: 15.sp,
                      color: Hp.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasFood)
            Column(
              children: foods.asMap().entries.map((entry) {
                int idx = entry.key;
                FoodModel f = entry.value;
                return Container(
                  margin: EdgeInsets.fromLTRB(3.w, 0, 3.w, 1.2.h),
                  padding: EdgeInsets.fromLTRB(3.w, 1.4.h, 2.w, 1.4.h),
                  decoration: BoxDecoration(
                    // White on the card fill, so each food reads as its own
                    // item. They used to be separated only by a hairline.
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(3.5.w),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          // The same render the search list and detail page
                          // show, falling back to f.emoji.
                          FoodImage(emoji: f.emoji, size: 9.w, inset: 0.02),
                          SizedBox(width: 2.5.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  f.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.sp,
                                    fontWeight: FontWeight.w800,
                                    color: _kInk,
                                  ),
                                ),
                                SizedBox(height: 0.2.h),
                                Text(
                                  '${f.grams.round()}${L.t('g', 'غ')} · P:${f.totalProtein.round()}g · C:${f.totalCarbs.round()}g · F:${f.totalFat.round()}g',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5.sp,
                                    fontWeight: FontWeight.w600,
                                    color: Hp.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 2.w),
                          Text(
                            '${f.totalCalories.round()}',
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w900,
                              color: Hp.orangeText,
                            ),
                            strutStyle: StrutStyle(
                              fontSize: 14.sp,
                              forceStrutHeight: true,
                              height: 1.0,
                              leading: 0,
                              leadingDistribution:
                                  TextLeadingDistribution.even,
                            ),
                          ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              _rebuild(() {
                                _meals[mealName]!.removeAt(idx);
                              });
                              _savePlanToPrefs();
                            },
                            child: Padding(
                              padding: EdgeInsets.all(2.w),
                              child: AppGlyph(
                                PhosphorIconsDuotone.x,
                                color: Hp.line,
                                size: 14.sp,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: 1.h),
                      // Weight (grams) input — every macro above (kcal / P /
                      // C / F) is computed from the entered weight.
                      _buildWeightRow(mealName, idx, f),
                    ],
                  ),
                );
              }).toList(),
            ),
          // ── Add food ──
          // A dashed outline rather than a filled bar: it's an empty slot
          // waiting to be filled, which is what a dashed edge means.
          Padding(
            padding: EdgeInsets.fromLTRB(3.w, hasFood ? 0 : 0.4.h, 3.w, 1.6.h),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _rebuild(() => _pickerTarget = mealName),
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: 1.4.h),
                decoration: BoxDecoration(
                  color: Hp.orange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(3.5.w),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppGlyph(PhosphorIconsDuotone.plus, color: Hp.orange, size: 16.sp),
                    SizedBox(width: 1.8.w),
                    Text(
                      'add_food'.tr(context),
                      style: TextStyle(
                        fontSize: 12.5.sp,
                        fontWeight: FontWeight.w900,
                        color: Hp.orangeText,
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

  Widget _buildStep3(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            _buildTopBar('build_meals'.tr(context), context, isDone: true),
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(bottom: 2.h),
                children: [
                  _buildSummaryStrip(context),
                  _buildStepHeader(
                    'step_3_build_meals'.tr(context),
                    'add_your_meals'.tr(context),
                    'tap_plus_add_food'.tr(context),
                  ),
                  ..._meals.keys.map((name) => _buildMealCard(name, context)),
                  GestureDetector(
                    onTap: () => _showAddCustomMealDialog(context),
                    child: Container(
                      margin: EdgeInsets.symmetric(
                        horizontal: 4.w,
                        vertical: 1.h,
                      ),
                      padding: EdgeInsets.all(3.w),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(3.5.w),
                        border: Border.all(
                          color: Hp.line,
                          style: BorderStyle.none,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AppGlyph(
                            PhosphorIconsDuotone.plus,
                            color: Hp.orangeText,
                            size: 18.sp,
                          ),
                          SizedBox(width: 2.5.w),
                          Text(
                            'add_custom_meal'.tr(context),
                            style: TextStyle(
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                              color: Hp.orangeText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _buildCta(
              'save_my_plan'.tr(context),
              () => _nextStep(context),
              isDisabled: (_getLoggedKcal() - _targetKcal).abs() > 100,
            ),
          ],
        ),
        if (_pickerTarget != null)
          _FoodPickerOverlay(
            targetMeal: _pickerTarget!,
            onClose: () => _rebuild(() => _pickerTarget = null),
            onAdd: (food) {
              _rebuild(() {
                _meals[_pickerTarget!]!.add(food);
              });
              _savePlanToPrefs();
            },
          ),
      ],
    );
  }
}
